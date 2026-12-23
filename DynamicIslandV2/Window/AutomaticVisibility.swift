import AppKit
import Combine

/// Inspect window geometry only while an eligible app is in the foreground.
@MainActor
final class AutomaticVisibility {
    private var observers = Set<AnyCancellable>()
    private var polling: AnyCancellable?
    private var generation = 0
    private let queue = DispatchQueue(label: "DynamicIsland.fullScreen", qos: .utility)

    func start(state: NotchState, settings: ModuleSettings, onChange: @escaping (Bool) -> Void) {
        let notifications = NSWorkspace.shared.notificationCenter
        let events = notifications.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .merge(with: notifications.publisher(for: NSWorkspace.activeSpaceDidChangeNotification))
            .map { _ in () }
        events.merge(with: settings.$autoHide.map { _ in () }, state.$geometry.map { _ in () })
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .sink { [weak self, weak state] in
                self?.watchForeground(screen: state?.geometry?.screen, rules: settings.autoHide, onChange: onChange)
            }.store(in: &observers)
    }

    private func watchForeground(screen: NSScreen?, rules: AutoHideRules, onChange: @escaping (Bool) -> Void) {
        generation += 1
        polling = nil
        guard rules.enabled, let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier,
              let display = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { onChange(false); return }

        let category = app.bundleURL.flatMap { Bundle(url: $0) }?
            .object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        guard rules.matches(bundleID: id, category: category) else { onChange(false); return }

        let pid = app.processIdentifier
        let target = CGDisplayBounds(display)
        let token = generation
        polling = Timer.publish(every: 1.5, tolerance: 0.3, on: .main, in: .common)
            .autoconnect().prepend(Date())
            .receive(on: queue)
            .map { _ in Self.hasFullScreenWindow(pid: pid, screen: target) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] hidden in
                guard self?.generation == token else { return }
                onChange(hidden)
            }
    }

    nonisolated private static func hasFullScreenWindow(pid: pid_t, screen: CGRect) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return coversDisplay(windows: windows, pid: pid, screen: screen)
    }

    nonisolated static func coversDisplay(windows: [[String: Any]], pid: pid_t, screen: CGRect) -> Bool {
        windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return rect.contains(screen.insetBy(dx: 2, dy: 2))
        }
    }
}
