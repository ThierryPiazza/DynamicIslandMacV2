import AppKit
import ApplicationServices
import Combine

enum MouseWheel {
    private static let fields: [CGEventField] = [
        .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
        .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
        .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
        .scrollWheelEventAcceleratedDeltaAxis1, .scrollWheelEventAcceleratedDeltaAxis2,
        .scrollWheelEventRawDeltaAxis1, .scrollWheelEventRawDeltaAxis2
    ]

    @discardableResult
    static func invert(_ event: CGEvent) -> Bool {
        // Leave continuous devices, gesture boundaries and inertia untouched.
        guard event.type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumOptionPhase) == 0 else { return false }

        // Writing a line delta recalculates point and fixed-point deltas.
        // Capture all original values before changing any of them.
        let deltas = fields.map { event.getIntegerValueField($0) }
        guard deltas.contains(where: { $0 != 0 }) else { return false }
        for (field, delta) in zip(fields, deltas) {
            event.setIntegerValueField(field, value: 0 &- delta)
        }
        return true
    }
}

@MainActor
final class MouseScrollController: ObservableObject {
    static let shared = MouseScrollController()

    enum Status {
        case off, needsAccess, unavailable, waitingForWheel, gestureOnly, inverted
    }

    @Published private(set) var status: Status = .off
    private var tap: CFMachPort?
    private var observation: AnyCancellable?
    private var permissionCheck: AnyCancellable?
    private var enabled = false

    func start(settings: ModuleSettings) {
        let active = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        let refresh = active.merge(with: wake).map { _ in () }.prepend(())
        observation = settings.$invertMouseScroll.removeDuplicates().combineLatest(refresh)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, _ in
                guard let self else { return }
                self.enabled = enabled
                self.refresh()
            }
    }

    func requestAccess() {
        guard enabled else { return }
        // Only request the system prompt in direct response to the user's button.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if AXIsProcessTrustedWithOptions(options as CFDictionary) {
            retry()
        } else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            waitForAccess()
        }
    }

    func retry() {
        disable()
        refresh()
    }

    private func refresh() {
        guard enabled else {
            disable()
            status = .off
            return
        }
        if let tap, CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) { return }
        disable()
        if installTap() {
            status = .waitingForWheel
        } else if AXIsProcessTrusted() {
            status = .unavailable
        } else {
            status = .needsAccess
            waitForAccess()
        }
    }

    private func waitForAccess() {
        // A menu bar app may never become frontmost after System Settings closes.
        permissionCheck = Timer.publish(every: 1, tolerance: 0.2, on: .main, in: .common)
            .autoconnect().prefix(120)
            .sink { [weak self] _ in
                guard let self, self.enabled, AXIsProcessTrusted() else { return }
                self.refresh()
            }
    }

    private func installTap() -> Bool {
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                // The tap runs on the main run loop. Never record user input.
                MainActor.assumeIsolated {
                    let controller = Unmanaged<MouseScrollController>.fromOpaque(context).takeUnretainedValue()
                    controller.handle(type, event: event)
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
        guard CGEvent.tapIsEnabled(tap: port) else {
            disable()
            return false
        }
        return true
    }

    private func handle(_ type: CGEventType, event: CGEvent) {
        guard enabled else { return }
        switch type {
        case .scrollWheel:
            if MouseWheel.invert(event) {
                if status != .inverted { status = .inverted }
            } else if status == .waitingForWheel {
                status = .gestureOnly
            }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            guard let tap else { return }
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) {
                status = .waitingForWheel
            } else {
                DispatchQueue.main.async { [weak self] in self?.refresh() }
            }
        default: break
        }
    }

    private func disable() {
        permissionCheck = nil
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
    }

    deinit {
        if let tap { CFMachPortInvalidate(tap) }
    }
}
