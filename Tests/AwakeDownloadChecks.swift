import AppKit

@main
struct AwakeDownloadChecks {
    @MainActor static func main() async throws {
        if CommandLine.arguments.count == 2 {
            let progress = Progress(totalUnitCount: 1000)
            progress.kind = .file
            progress.fileURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
                .appendingPathComponent("video.crdownload")
            progress.fileOperationKind = .downloading
            progress.completedUnitCount = 250
            progress.publish()
            try await Task.sleep(for: .milliseconds(1600))
            progress.completedUnitCount = 600
            try await Task.sleep(for: .milliseconds(1500))
            progress.completedUnitCount = 1000
            progress.unpublish()
            return
        }
        let awake = AwakeController()
        awake.start(seconds: 1, displayOn: false)
        precondition(awake.session?.displayOn == false && awake.session?.deadline != nil)
        try await Task.sleep(for: .milliseconds(1400))
        precondition(awake.session == nil)
        awake.start(seconds: nil, displayOn: true)
        precondition(awake.session?.displayOn == true && awake.session?.deadline == nil)
        awake.stop()
        awake.stop()
        precondition(awake.session == nil && awake.error == nil)
        print("PASS: timed release, manual stop, display modes")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults(suiteName: directory.lastPathComponent)!
        defer { defaults.removePersistentDomain(forName: directory.lastPathComponent) }
        let monitor = DownloadMonitor(directory: directory, defaults: defaults)
        monitor.restart()
        defer { monitor.stop() }
        @MainActor func expect(_ state: DownloadState?) async throws {
            for _ in 0..<80 {
                if monitor.state == state { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            fatalError("Expected \(String(describing: state)), got \(String(describing: monitor.state))")
        }
        let part = directory.appendingPathComponent("movie.part")
        let other = directory.appendingPathComponent("other.crdownload")
        try Data(count: 123).write(to: part)
        try await expect(DownloadState(received: 123, total: nil))
        try Data(count: 456).write(to: part)
        try await expect(DownloadState(received: 456, total: nil))
        try Data(count: 23).write(to: other)
        try await expect(DownloadState(received: 479, total: nil))
        precondition(PartialDownloadWatcher.partialBytes(part, now: Date().addingTimeInterval(20)) == nil)
        try FileManager.default.moveItem(at: part, to: part.deletingPathExtension())
        try FileManager.default.removeItem(at: other)
        try await expect(nil)
        let package = directory.appendingPathComponent("safari.download")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        try Data(count: 12).write(to: package.appendingPathComponent("Info.plist"))
        try Data(count: 5).write(to: package.appendingPathComponent("safari"))
        try await expect(DownloadState(received: 5, total: nil))
        try FileManager.default.removeItem(at: package)
        try await expect(nil)
        print("PASS: .part, .crdownload, .download, growth, simultaneous files, timeout and completion")
        let combined = DownloadState.combine([.init(received: 1, total: 10), .init(received: 29, total: 90)])
        precondition(combined?.fraction == 0.3)
        let mirrored = directory.appendingPathComponent("video.crdownload")
        try Data(count: 150).write(to: mirrored)
        try await expect(DownloadState(received: 150, total: nil))
        let publisher = Process()
        publisher.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        publisher.arguments = [directory.path]
        try publisher.run()
        try await expect(DownloadState(received: 250, total: 1000))
        precondition(monitor.state?.fraction == 0.25)
        try await expect(DownloadState(received: 600, total: 1000))
        try FileManager.default.moveItem(at: mirrored, to: mirrored.deletingPathExtension())
        try await expect(nil)
        publisher.waitUntilExit()
        precondition(publisher.terminationStatus == 0)
        monitor.enabled = false
        try Data(count: 10).write(to: part)
        try await Task.sleep(for: .milliseconds(300))
        precondition(monitor.state == nil)
        monitor.enabled = true
        try await expect(DownloadState(received: 10, total: nil))
        print("PASS: published Progress 25% → 60% → complete, disable and re-enable")
    }
}
