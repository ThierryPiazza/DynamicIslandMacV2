import Foundation
import Darwin

/// The native host atomically replaces snapshot.json, so watch its directory
/// rather than an individual inode. A slow retry also covers late installation.
@MainActor
final class ZenMediaProvider {
    var onChange: ((ZenMediaSnapshot.Track?) -> Void)?
    private var watcher: DispatchSourceFileSystemObject?
    private var retry: Timer?
    private var expiry: Timer?
    private var lastData: Data?
    private var snapshot: ZenMediaSnapshot?
    private var hadTrack = false
    private let file: URL
    private var stamp: FileStamp?

    private struct FileStamp: Equatable {
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanos: Int

        init?(_ file: URL) {
            var status = stat()
            guard lstat(file.path, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
                  status.st_size > 0, status.st_size <= 768_000 else { return nil }
            inode = status.st_ino
            size = status.st_size
            seconds = status.st_mtimespec.tv_sec
            nanos = status.st_mtimespec.tv_nsec
        }
    }

    init(directory: URL = ZenMediaSnapshot.directory) {
        file = directory.appendingPathComponent("snapshot.json")
    }

    deinit {
        watcher?.cancel()
        retry?.invalidate()
        expiry?.invalidate()
    }

    func start() {
        guard retry == nil else { return }
        retry = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        retry?.tolerance = 0.5
        refresh()
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        expiry?.invalidate()
        expiry = nil
        watcher?.cancel()
        watcher = nil
        stamp = nil
        lastData = nil
        snapshot = nil
        hadTrack = false
        onChange?(nil)
    }

    private func refresh() {
        guard retry != nil else { return }
        if watcher == nil { watchDirectory() }
        poll()
    }

    private func watchDirectory() {
        let fd = open(file.deletingLastPathComponent().path, O_EVTONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self, let current = self.watcher, current.handle == fd else { return }
            if !current.data.intersection([.delete, .rename, .revoke]).isEmpty {
                current.cancel()
                self.watcher = nil
                self.stamp = nil
            }
            self.refresh()
        }
        watcher = source
        source.resume()
    }

    func poll(at now: Date = Date()) {
        let current = FileStamp(file)
        let changed: Bool
        if current != stamp {
            let data = current == nil ? nil : try? Data(contentsOf: file)
            stamp = data == nil ? nil : current
            changed = data != lastData
            if changed {
                lastData = data
                snapshot = data.flatMap { try? JSONDecoder().decode(ZenMediaSnapshot.self, from: $0) }
            }
        } else {
            changed = false
        }
        let track = snapshot?.freshTrack(at: now)
        guard changed || (track != nil) != hadTrack else { return }
        hadTrack = track != nil
        expiry?.invalidate()
        expiry = nil
        if retry != nil, let track, let received = snapshot?.receivedAt {
            let deadline = min(received, track.sampledAt) + ZenMediaSnapshot.maxAge
            expiry = Timer.scheduledTimer(withTimeInterval: max(0.05, deadline - now.timeIntervalSince1970 + 0.01),
                                          repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        onChange?(track)
    }
}
