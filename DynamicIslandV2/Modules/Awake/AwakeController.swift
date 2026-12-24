import AppKit
import Combine
import IOKit.pwr_mgt

@MainActor
final class AwakeController: ObservableObject {
    static let shared = AwakeController()

    struct Session {
        let started: Date
        let deadline: Date?
        let displayOn: Bool
    }

    @Published private(set) var session: Session?
    @Published private(set) var error: String?
    private var assertion: IOPMAssertionID?
    private var expiry: Timer?
    private var wake: AnyCancellable?

    init() {
        wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.checkDeadline() }
    }

    deinit {
        expiry?.invalidate()
        if let assertion { IOPMAssertionRelease(assertion) }
    }

    func start(seconds: TimeInterval?, displayOn: Bool) {
        guard session == nil else { return }
        if let seconds, !seconds.isFinite || seconds <= 0 { return }
        var id = IOPMAssertionID(0)
        let type = displayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        // Let macOS enforce the timeout too, even if the main run loop stalls.
        let result = IOPMAssertionCreateWithDescription(type as CFString, "Dynamic Island · Mac sveglio" as CFString,
            nil, nil, nil, seconds ?? 0, nil, &id)
        guard result == kIOReturnSuccess else {
            error = "Impossibile tenere sveglio il Mac. Riprova."
            return
        }
        error = nil
        assertion = id
        let started = Date()
        let deadline = seconds.map { started.addingTimeInterval($0) }
        session = Session(started: started, deadline: deadline, displayOn: displayOn)
        if let deadline {
            let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }
            expiry = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func checkDeadline() {
        if let end = session?.deadline, end <= Date() { stop() }
    }

    func stop() {
        expiry?.invalidate()
        expiry = nil
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
        session = nil
        error = nil
    }

    func sleepDisplay() {
        guard session?.displayOn == false else { return }
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        command.arguments = ["displaysleepnow"]
        command.terminationHandler = { [weak self] process in
            if process.terminationStatus != 0 {
                Task { @MainActor in self?.error = "Impossibile spegnere lo schermo." }
            }
        }
        do { try command.run() }
        catch { self.error = "Impossibile spegnere lo schermo." }
    }
}
