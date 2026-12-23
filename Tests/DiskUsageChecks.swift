import Foundation
import Darwin

@main struct DiskUsageChecks {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("DiskUsage-\(UUID())", isDirectory: true)
        let folder = root.appendingPathComponent("Progetti/Foto 🌅", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let empty = try DiskScanner.scan(root)
        precondition(empty.root.items.isEmpty && empty.totals.bytes == 0)

        func write(_ url: URL, _ count: Int) throws -> Int64 {
            try Data((0..<count).map { UInt8(truncatingIfNeeded: $0) }).write(to: url)
            var status = stat()
            precondition(lstat(url.path, &status) == 0)
            return status.st_blocks * 512
        }
        let photo = folder.appendingPathComponent("estate.jpg")
        let photoBytes = try write(photo, 100_000)
        let hiddenBytes = try write(root.appendingPathComponent(".nascosto"), 8_000)
        try fm.linkItem(at: photo, to: folder.appendingPathComponent("link-fisico"))
        try fm.createSymbolicLink(at: folder.appendingPathComponent("ciclo"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: photo)
        let sparse = root.appendingPathComponent("sparse")
        fm.createFile(atPath: sparse.path, contents: nil)
        let handle = try FileHandle(forWritingTo: sparse)
        try handle.truncate(atOffset: 16_777_216)
        try handle.close()
        var sparseStat = stat()
        precondition(lstat(sparse.path, &sparseStat) == 0)
        let scan = try DiskScanner.scan(root)
        precondition(scan.totals.files == 3 && scan.totals.unreadable == 0)
        precondition(scan.root.bytes == photoBytes + hiddenBytes + sparseStat.st_blocks * 512)
        precondition(scan.root.items.contains { $0.name == ".nascosto" })
        let location = DiskLocation(url: scan.url, item: scan.root)
        let inner = location.sectors.filter { $0.depth == 0 }
        precondition(inner.first?.start == 0 && inner.last?.end == 1)
        precondition(inner.map { $0.selection.bytes }.reduce(0, +) == scan.root.bytes)
        let nested = location.sectors.first { $0.depth == 1 && $0.selection.name == "Foto 🌅" }!
        let route = location.route(to: nested.selection)
        precondition(route.count == 2 && route.last?.item.bytes == photoBytes)
        precondition(route.last?.url.path == folder.resolvingSymlinksInPath().path)
        precondition(route.last?.sectors.first?.end == 1)
        let sample = (1...32).map { DiskItem(name: String($0), bytes: 5, children: nil) }
        let many = DiskLocation(url: root, item: DiskItem(name: "Test", bytes: 160, children: sample))
        let equal = DiskLocation(url: root, item: DiskItem(name: "Molti file", bytes: 5000,
            children: (1...1000).map { DiskItem(name: String($0), bytes: 5, children: nil) }))
        let tail = equal.sectors.last!.selection
        precondition(tail.grouped && tail.bytes < equal.item.bytes)
        precondition(equal.route(to: tail).last!.item.items.count < equal.item.items.count)
        let group = many.sectors.last!.selection
        precondition(group.grouped && group.bytes == 100)
        let rest = many.route(to: group).last!
        precondition(rest.url == root && rest.item.items.count == 20)
        precondition(rest.route(to: rest.row(0)).last?.url.lastPathComponent == "13")
        do {
            _ = try DiskScanner.scan(root.appendingPathComponent("missing"))
            preconditionFailure("Missing directory accepted")
        } catch {}
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DiskScanner.scan(root)
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancelled scan completed")
        } catch is CancellationError {}
        let model = DiskUsageModel()
        model.scan(root)
        model.reset()
        model.scan(folder)
        for _ in 0..<200 where model.progress != nil { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(model.error == nil && model.stack.last?.item.name == "Foto 🌅")
        precondition(model.stack.last?.item.bytes == photoBytes)
        model.reset()
        precondition(model.progress == nil && model.stack.isEmpty)
        try await checkTrash(root.resolvingSymlinksInPath())
        print("PASS: spazio allocato, file sparsi e nascosti, link, anelli, navigazione, annullamento e nuova analisi.")
    }
}

extension DiskUsageChecks {
    @MainActor static func checkTrash(_ root: URL) async throws {
        let fm = FileManager.default
        let home = root.appendingPathComponent("Home", isDirectory: true)
        let apps = root.appendingPathComponent("Applications", isDirectory: true)
        let app = apps.appendingPathComponent("Esempio.app", isDirectory: true)
        let id = "org.example.Example"
        func folder(_ path: String) throws -> URL {
            let url = home.appendingPathComponent(path, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 12_345).write(to: url.appendingPathComponent("data"))
            return url
        }
        let documents = try folder("Documents")
        let cache = try folder("Library/Caches/" + id)
        let logs = try folder("Library/Logs/" + id)
        _ = try folder("Library/Caches/" + id + ".Pro")
        _ = try folder("Library/Caches/Esempio")
        _ = try folder("Library/Application Support/" + id)
        _ = try folder("Library/Group Containers/" + id)
        _ = try folder("Library/Containers/" + id)
        _ = try folder("Library/Preferences/" + id)
        let plist = app.appendingPathComponent("Contents/Info.plist")
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        func writeID(_ identifier: String) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL"],
                                                          format: .xml, options: 0)
            try data.write(to: plist)
        }
        try writeID(id)
        func directory(_ url: URL) throws -> DiskTarget {
            DiskTarget(url: url, item: try DiskScanner.scan(url).root)
        }
        // Never call the real Trash API from tests. Only move synthetic fixtures.
        let bin = root.appendingPathComponent("MockTrash", isDirectory: true)
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let cleanup = DiskCleanup(home: home, applications: apps, runningApps: { [] },
                                  installedCopies: { _ in [app] }, signed: { _, _ in true },
                                  moveToTrash: { url in
            precondition(url.pathComponents.starts(with: root.pathComponents))
            try fm.moveItem(at: url, to: bin.appendingPathComponent(UUID().uuidString))
        })
        let target = try directory(app)
        let docs = try directory(documents)
        let cached = try directory(cache)
        precondition(!cleanup.allows(docs) && !cleanup.allows(cached))
        for path in ["/", "/System", "/Library", "/Users", "/Applications", "/private", "/System/Volumes/Data/Applications", "/Volumes/USB"] {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let fake = DiskItem(name: url.lastPathComponent, bytes: 1, children: [], stamp: target.item.stamp)
            precondition(!cleanup.allows(DiskTarget(url: url, item: fake)))
        }
        let appContents = try directory(plist.deletingLastPathComponent())
        precondition(!cleanup.allows(appContents))
        let plan = try cleanup.prepare([target])
        precondition(plan.entries[0].extras.map(\.url) == [cache, logs])
        precondition(plan.bytes(including: []) == target.item.bytes)
        precondition(plan.bytes(including: [cache]) == target.item.bytes + cached.item.bytes)
        var rejected = cleanup
        rejected.signed = { _, _ in false }
        let unsigned = try rejected.prepare([target])
        precondition(unsigned.entries[0].extras.isEmpty)
        rejected = cleanup
        rejected.installedCopies = { _ in [app, documents] }
        let duplicate = try rejected.prepare([target])
        precondition(duplicate.entries[0].extras.isEmpty)
        rejected = cleanup
        rejected.runningApps = { [app] }
        precondition((try? rejected.prepare([target])) == nil)
        let denied = rejected.perform(plan, including: [logs, cache])
        precondition(denied.moved == 0 && denied.failures.count == 1)
        rejected = cleanup
        rejected.moveToTrash = { _ in throw CocoaError(.fileWriteNoPermission) }
        let failed = rejected.perform(plan, including: [logs, cache])
        precondition(failed.moved == 0 && failed.failures.count == 1)
        precondition(fm.fileExists(atPath: cache.path) && fm.fileExists(atPath: logs.path))

        // Changed contents must not be removed, even if the directory itself is unchanged.
        try Data(repeating: 2, count: 25_000).write(to: logs.appendingPathComponent("data"))
        let result = cleanup.perform(plan, including: [logs, cache, documents])
        precondition(result.moved == 2 && result.failures.count == 1)
        precondition(!fm.fileExists(atPath: app.path) && !fm.fileExists(atPath: cache.path))
        precondition(fm.fileExists(atPath: documents.path) && fm.fileExists(atPath: logs.path))

        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: cache, withDestinationURL: documents)
        try writeID("com.apple.SomeApp")
        precondition((try? cleanup.prepare([directory(app)])) == nil)
        try writeID("../Documents")
        precondition((try? cleanup.prepare([directory(app)])) == nil)
        try writeID(id)
        let linked = try cleanup.prepare([directory(app)])
        precondition(linked.entries[0].extras.map(\.url) == [logs])
        let appOnly = cleanup.perform(linked, including: [])
        precondition(appOnly.moved == 1 && fm.fileExists(atPath: logs.path))

        let first = documents.appendingPathComponent("a")
        try Data(repeating: 1, count: 8_192).write(to: first)
        let loc = DiskLocation(url: documents, item: try DiskScanner.scan(documents).root)
        let original = DiskTarget(location: loc, index: loc.item.items.firstIndex(where: { $0.name == "a" })!)
        let before = try cleanup.prepare([original])
        try fm.moveItem(at: first, to: bin.appendingPathComponent("old-a"))
        try fm.createSymbolicLink(at: first, withDestinationURL: logs)
        precondition(cleanup.perform(before, including: []).moved == 0)
        precondition(fm.fileExists(atPath: logs.path))
        let second = documents.appendingPathComponent("second")
        try Data(repeating: 1, count: 4_096).write(to: second)
        let model = DiskUsageModel(cleanup: cleanup)
        func waitForModel() async throws {
            for _ in 0..<250 where model.progress != nil || model.busy != nil {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        model.scan(documents)
        try await waitForModel()
        model.toggle(0)
        model.toggle(1)
        precondition(model.selection.count == 2)
        model.prepareTrash(model.selection)
        try await waitForModel()
        let pending = model.review!
        model.review = nil
        model.confirmTrash(pending.id, including: [])
        precondition(fm.fileExists(atPath: second.path))
        model.prepareTrash(model.selection)
        try await waitForModel()
        model.confirmTrash(model.review!.id, including: [])
        try await waitForModel()
        precondition(model.moved == 2 && model.stack.last?.item.bytes == 0 && model.selected.isEmpty)
        print("PASS: percorsi protetti, firma, copie, link, selezione, conferma, errori e aggiornamento dopo Cestino simulato.")
    }
}
