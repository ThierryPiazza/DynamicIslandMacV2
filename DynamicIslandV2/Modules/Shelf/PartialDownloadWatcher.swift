import Foundation
import Darwin

/// Directory events discover file names. While a partial exists, sample just
/// its metadata. Never open the downloaded content or import it into the Shelf.
final class PartialDownloadWatcher {
    private let directory: URL
    private let report: @MainActor ([URL: DownloadState]?) -> Void
    private let queue = DispatchQueue(label: "dynamicisland.downloads", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var tick: DispatchSourceTimer?
    private var candidates: [URL] = []
    private var stopped = false

    init(directory: URL, report: @escaping @MainActor ([URL: DownloadState]?) -> Void) {
        self.directory = directory
        self.report = report
    }

    static func baseName(_ url: URL) -> String {
        isPartial(url) ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
    }

    private static let extensions: Set<String> = ["part", "crdownload", "download"]

    private static func isPartial(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    func start() {
        queue.async { [self] in
            let fd = open(directory.path, O_EVTONLY | O_DIRECTORY | O_CLOEXEC)
            guard fd >= 0 else { publish(nil); return }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .revoke], queue: queue)
            source.setCancelHandler { close(fd) }
            source.setEventHandler { [weak self] in
                guard let self, let events = self.source?.data else { return }
                if !events.intersection([.delete, .rename, .revoke]).isEmpty {
                    self.publish(nil)
                    self.stop()
                } else { self.rescan() }
            }
            self.source = source
            source.resume()
            rescan()
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            source?.cancel()
            source = nil
            tick?.cancel()
            tick = nil
        }
    }

    private func publish(_ values: [URL: DownloadState]?) {
        DispatchQueue.main.async { [report] in report(values) }
    }

    private func rescan() {
        guard !stopped else { return }
        tick?.cancel()
        tick = nil
        guard let paths = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            publish(nil)
            return
        }
        candidates = paths.compactMap { name in
            guard Self.extensions.contains((name as NSString).pathExtension.lowercased()) else { return nil }
            return directory.appendingPathComponent(name, isDirectory: false)
        }
        sample()
    }

    private func sample() {
        guard !stopped else { return }
        let now = Date()
        var active: [URL: DownloadState] = [:]
        for url in candidates {
            if let bytes = Self.partialBytes(url, now: now) {
                active[url.standardizedFileURL] = DownloadState(received: bytes, total: nil)
            }
        }
        publish(active)
        guard !candidates.isEmpty else { return }
        // A paused partial can start growing again without a directory event.
        if tick == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.sample() }
            timer.resume()
            tick = timer
        }
        tick?.schedule(deadline: .now() + (active.isEmpty ? 4 : 1), leeway: .milliseconds(150))
    }

    static func partialBytes(_ url: URL, now: Date) -> Int64? {
        guard isPartial(url) else { return nil }
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0 else { return nil }
        if statBuffer.st_mode & S_IFMT == S_IFDIR && url.pathExtension.lowercased() == "download" {
            // Safari wraps the payload in a .download package.
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return nil }
            return names.filter { !$0.hasPrefix(".") && $0 != "Info.plist" }.compactMap {
                recentBytes(url.appendingPathComponent($0, isDirectory: false), now: now)
            }.max()
        }
        return recentBytes(url, now: now)
    }

    private static func recentBytes(_ url: URL, now: Date) -> Int64? {
        var status = stat()
        guard lstat(url.path, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }
        let age = now.timeIntervalSince1970 - Double(status.st_mtimespec.tv_sec)
        return (-1...12).contains(age) ? status.st_size : nil
    }
}
