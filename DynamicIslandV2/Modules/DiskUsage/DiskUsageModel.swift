import AppKit
import Combine

struct DiskVolume: Identifiable {
    let url: URL
    let name: String
    let capacity: Int64
    let available: Int64
    var id: URL { url }

    static func localVolumes() -> [DiskVolume] {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeNameKey,
                                        .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                         options: .skipHiddenVolumes) ?? []
        let startup = URL(fileURLWithPath: "/", isDirectory: true)
        return ([startup] + urls.filter { $0.path != "/" }).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true,
                  let capacity = values.volumeTotalCapacity, capacity > 0,
                  let available = values.volumeAvailableCapacity else { return nil }
            return DiskVolume(url: url, name: values.volumeName ?? url.lastPathComponent,
                              capacity: Int64(capacity), available: Int64(available))
        }
    }
}

@MainActor
final class DiskUsageModel: ObservableObject {
    @Published private(set) var stack: [DiskLocation] = []
    @Published private(set) var progress: DiskScanProgress?
    @Published private(set) var error: String?
    private(set) var rootURL: URL?
    private(set) var totals = DiskScanProgress()
    @Published private(set) var selected: Set<Int> = []
    @Published private(set) var busy: String?
    @Published var review: DiskReview?
    @Published var warning: String?
    @Published private(set) var moved = 0
    let cleanup: DiskCleanup

    init(cleanup: DiskCleanup = DiskCleanup()) {
        self.cleanup = cleanup
    }

    private var task: Task<Void, Never>?
    private var generation = 0

    func reset() {
        generation += 1
        task?.cancel()
        selected.removeAll()
        review = nil
        busy = nil
        warning = nil
        moved = 0
        task = nil
        progress = nil
        stack = []
        error = nil
        rootURL = nil
    }

    func scan(_ url: URL, returningTo folder: URL? = nil) {
        reset()
        rootURL = url
        progress = DiskScanProgress()
        let token = generation
        task = Task.detached(priority: .utility) { [weak self] in
            do {
                let scan = try DiskScanner.scan(url) { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == token, self.progress != nil else { return }
                        self.progress = value
                    }
                }
                try Task.checkCancellation()
                await self?.finish(scan, token: token, returningTo: folder)
            } catch is CancellationError {
                return
            } catch {
                await self?.fail(error, token: token)
            }
        }
    }

    private func finish(_ scan: DiskScan, token: Int, returningTo folder: URL?) {
        guard token == generation else { return }
        task = nil
        totals = scan.totals
        var path = [DiskLocation(url: scan.url, item: scan.root)]
        if let folder, folder.pathComponents.starts(with: scan.url.pathComponents) {
            for name in folder.pathComponents.dropFirst(scan.url.pathComponents.count) {
                guard let parent = path.last, let child = parent.item.items.first(where: { $0.name == name && $0.isDirectory }) else { break }
                path.append(DiskLocation(url: parent.url.appendingPathComponent(name, isDirectory: true), item: child))
            }
        }
        stack = path
        progress = nil
    }

    private func fail(_ cause: Error, token: Int) {
        guard token == generation else { return }
        task = nil
        error = cause.localizedDescription
        progress = nil
    }

    func goBack(to index: Int) {
        guard stack.indices.contains(index) else { return }
        selected.removeAll()
        stack.removeLast(stack.count - index - 1)
    }

    func open(_ selection: DiskSelection) {
        guard let route = stack.last?.route(to: selection), let destination = route.last else { return }
        if destination.item.isDirectory {
            selected.removeAll()
            stack.append(contentsOf: route)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([destination.url])
        }
    }

    var selection: [DiskTarget] {
        guard let location = stack.last else { return [] }
        return selected.sorted().compactMap { index in
            guard location.item.items.indices.contains(index) else { return nil }
            return DiskTarget(location: location, index: index)
        }
    }

    func toggle(_ index: Int) {
        guard let location = stack.last, location.item.items.indices.contains(index),
              cleanup.allows(DiskTarget(location: location, index: index)) else { return }
        if !selected.insert(index).inserted { selected.remove(index) }
    }

    func clearSelection() { selected.removeAll() }

    func prepareTrash(_ targets: [DiskTarget]) {
        guard !targets.isEmpty, busy == nil, review == nil else { return }
        busy = "Verifica degli elementi…"
        let token = generation
        let cleanup = cleanup
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try cleanup.prepare(targets) }
            await self?.prepared(result, token: token)
        }
    }

    private func prepared(_ result: Result<DiskReview, Error>, token: Int) {
        guard token == generation else { return }
        task = nil
        busy = nil
        switch result {
        case .success(let plan): review = plan
        case .failure(let error): warning = error.localizedDescription
        }
    }

    func confirmTrash(_ id: UUID, including extras: Set<URL>) {
        guard let plan = review, plan.id == id, busy == nil else { return }
        review = nil
        busy = "Spostamento nel Cestino…"
        let token = generation
        let cleanup = cleanup
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = cleanup.perform(plan, including: extras)
            await self?.completed(result, token: token)
        }
    }

    private func completed(_ result: DiskTrashResult, token: Int) {
        guard token == generation, let rootURL else { return }
        scan(rootURL, returningTo: stack.last?.url)
        moved = result.moved
        if !result.failures.isEmpty {
            let details = result.failures.prefix(6).joined(separator: "\n")
            warning = "Elementi non spostati: \(result.failures.count)\n" + details
        }
    }

    deinit { task?.cancel() }
}
