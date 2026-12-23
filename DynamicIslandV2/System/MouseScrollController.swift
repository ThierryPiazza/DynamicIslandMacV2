import AppKit
import Combine

enum MouseWheel {
    private static let fields: [CGEventField] = [
        .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
        .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
        .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
        .scrollWheelEventAcceleratedDeltaAxis1, .scrollWheelEventAcceleratedDeltaAxis2,
        .scrollWheelEventRawDeltaAxis1, .scrollWheelEventRawDeltaAxis2
    ]

    static func invert(_ event: CGEvent) {
        // Leave continuous devices, gesture boundaries and inertia untouched.
        guard event.type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumOptionPhase) == 0 else { return }

        // Writing a line delta recalculates point and fixed-point deltas.
        // Capture all original values before changing any of them.
        let deltas = fields.map { event.getIntegerValueField($0) }
        for (field, delta) in zip(fields, deltas) {
            event.setIntegerValueField(field, value: 0 &- delta)
        }
    }
}

@MainActor
final class MouseScrollController {
    private var tap: CFMachPort?
    private var observation: AnyCancellable?

    func start(settings: ModuleSettings) {
        // Retry when returning from System Settings after granting access.
        let activated = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .map { _ in () }.prepend(())
        observation = settings.$invertMouseScroll.removeDuplicates().combineLatest(activated)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, _ in
                guard let self else { return }
                if enabled {
                    settings.mouseScrollUnavailable = !self.enable()
                } else {
                    self.disable()
                    settings.mouseScrollUnavailable = false
                }
            }
    }

    private func enable() -> Bool {
        if let tap, CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) { return true }
        disable()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
            callback: { _, type, event, context in
                if type == .scrollWheel {
                    MouseWheel.invert(event)
                } else if type == .tapDisabledByTimeout, let context {
                    // The tap is installed on the main run loop.
                    MainActor.assumeIsolated {
                        let controller = Unmanaged<MouseScrollController>.fromOpaque(context).takeUnretainedValue()
                        if let tap = controller.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEvent.tapIsEnabled(tap: port)
    }

    private func disable() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
    }

    deinit {
        if let tap { CFMachPortInvalidate(tap) }
    }
}
