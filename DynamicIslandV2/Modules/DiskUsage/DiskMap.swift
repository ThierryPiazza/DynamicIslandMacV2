import Foundation

/// Paths are indices into the immutable, size-sorted scan.
struct DiskSelection: Equatable {
    let path: [Int]
    let name: String
    let bytes: Int64
    var grouped = false
}

struct DiskSector: Identifiable {
    let selection: DiskSelection
    let start: Double
    let end: Double
    var id: [Int] { selection.path }
    var depth: Int { id.count - 1 }
}

struct DiskLocation {
    let url: URL
    let item: DiskItem
    let sectors: [DiskSector]

    init(url: URL, item: DiskItem) {
        self.url = url
        self.item = item
        var arcs: [DiskSector] = []
        if item.bytes > 0 {
            Self.partition(item, path: [], start: 0, end: 1, into: &arcs)
        }
        sectors = arcs
    }

    // Keep each ring readable. The original list still exposes every file.
    private static func partition(_ parent: DiskItem, path: [Int], start: Double, end: Double,
                                  into arcs: inout [DiskSector]) {
        guard path.count < 3, parent.bytes > 0, end - start >= 0.004 else { return }
        var offset = start
        var remaining = parent.bytes
        for (index, item) in parent.items.enumerated() {
            let span = (end - start) * Double(item.bytes) / Double(parent.bytes)
            let count = parent.items.count - index
            // A group must be a strict subset, even for thousands of equal-size files.
            let group = count > 1 && (index >= 12 || (index >= 3 && span < 0.004))
            let next = group || count == 1 ? end : offset + span
            let selection = DiskSelection(path: path + [index],
                                          name: group ? "Altri \(count) elementi" : item.name,
                                          bytes: group ? remaining : item.bytes, grouped: group)
            arcs.append(DiskSector(selection: selection, start: offset, end: next))
            if group { break }
            if item.isDirectory {
                partition(item, path: selection.path, start: offset, end: next, into: &arcs)
            }
            remaining -= item.bytes
            offset = next
        }
    }

    func row(_ index: Int) -> DiskSelection {
        let child = item.items[index]
        return DiskSelection(path: [index], name: child.name, bytes: child.bytes)
    }

    // Jumping to a deeper ring preserves all intermediate folders for navigation.
    func route(to selection: DiskSelection) -> [DiskLocation] {
        var result: [DiskLocation] = []
        var parent = item
        var target = url
        for (depth, index) in selection.path.enumerated() {
            guard parent.items.indices.contains(index) else { return [] }
            if selection.grouped && depth == selection.path.count - 1 {
                let subset = DiskItem(name: selection.name, bytes: selection.bytes,
                                      children: Array(parent.items.dropFirst(index)))
                result.append(DiskLocation(url: target, item: subset))
            } else {
                parent = parent.items[index]
                target.appendPathComponent(parent.name, isDirectory: parent.isDirectory)
                result.append(DiskLocation(url: target, item: parent))
            }
        }
        return result
    }
}
