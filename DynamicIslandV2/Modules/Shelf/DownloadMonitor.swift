import Foundation
import Combine

struct DownloadState: Equatable {
    let received: Int64
    let total: Int64?

    var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(total)))
    }

    var label: String {
        if let fraction { return "\(min(99, Int(fraction * 100)))%" }
        if received == 0 { return "…" }
        return ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
    }

    static func combine(_ items: [Self]) -> Self? {
        guard !items.isEmpty else { return nil }
        var bytes: Int64 = 0
        var sum: Int64? = 0
        for item in items {
            bytes += min(max(0, item.received), Int64.max - bytes)
            if let total = item.total, total > 0, let current = sum, total <= Int64.max - current {
                sum = current + total
            } else { sum = nil }
        }
        return Self(received: bytes, total: sum)
    }
}

/// Only progress explicitly published as a download is authoritative. The
/// directory watcher covers browsers which only create a growing partial file.
@MainActor
final class DownloadMonitor: ObservableObject {
    static let shared = DownloadMonitor()
    @Published var enabled: Bool {
        didSet {
            guard oldValue != enabled else { return }
            defaults.set(enabled, forKey: "downloads.enabled")
            restart()
        }
    }
    @Published private(set) var state: DownloadState?
    @Published private(set) var errorMessage: String?
    private let defaults: UserDefaults
    private let directory: URL
    private var subscriber: Any?
    private var transfers: [UUID: Progress] = [:]
    private var timer: Timer?
    private var partials: [URL: DownloadState] = [:]
    private var watcher: PartialDownloadWatcher?
    private var generation = UUID()

    init(directory: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0],
         defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        enabled = defaults.object(forKey: "downloads.enabled") as? Bool ?? true
    }

    func restart() {
        stop()
        guard enabled else { return }
        let token = generation
        subscriber = Progress.addSubscriber(forFileURL: directory) { [weak self] progress in
            // Cross-process NSProgress proxies can expose the keys only via userInfo.
            let kind = progress.fileOperationKind?.rawValue ?? progress.userInfo[.fileOperationKindKey] as? String
            guard kind == Progress.FileOperationKind.downloading.rawValue else { return nil }
            let id = UUID()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.transfers[id] = progress
                self.refresh()
            }
            return { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == token else { return }
                    self.transfers[id] = nil
                    self.refresh()
                }
            }
        }
        let watcher = PartialDownloadWatcher(directory: directory) { [weak self] values in
            guard let self, self.generation == token else { return }
            let warning = values == nil ? "Per rilevare anche i file parziali, consenti l’accesso a Download in Privacy e sicurezza → File e cartelle." : nil
            if self.errorMessage != warning { self.errorMessage = warning }
            self.partials = values ?? [:]
            self.refresh()
        }
        self.watcher = watcher
        watcher.start()
    }

    func stop() {
        generation = UUID()
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        watcher?.stop()
        watcher = nil
        timer?.invalidate()
        timer = nil
        transfers.removeAll()
        partials.removeAll()
        state = nil
        errorMessage = nil
    }

    private func refresh() {
        var fallback = partials
        var items: [DownloadState] = []
        for progress in transfers.values {
            if let url = progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL {
                let name = PartialDownloadWatcher.baseName(url)
                fallback = fallback.filter { PartialDownloadWatcher.baseName($0.key) != name }
            }
            guard !progress.isCancelled, !progress.isPaused, !progress.isFinished else { continue }
            let total = progress.totalUnitCount
            items.append(DownloadState(received: max(0, progress.completedUnitCount),
                                       total: total > 0 ? total : nil))
        }
        let result = DownloadState.combine(items + fallback.values)
        if state != result { state = result }
        if transfers.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let tick = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            tick.tolerance = 0.1
            RunLoop.main.add(tick, forMode: .common)
            timer = tick
        }
    }
}
