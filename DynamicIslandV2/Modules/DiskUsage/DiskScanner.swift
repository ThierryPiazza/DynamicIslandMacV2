import Darwin
import Foundation

/// A scan row must still refer to the same filesystem object at confirmation.
struct DiskStamp: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let changed: timespec

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        changed = info.st_ctimespec
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.device == rhs.device && lhs.inode == rhs.inode &&
        lhs.changed.tv_sec == rhs.changed.tv_sec && lhs.changed.tv_nsec == rhs.changed.tv_nsec
    }
}

/// Store names rather than a full path per file. Nil children indicate a file.
struct DiskItem: Sendable, Equatable {
    let name: String
    let bytes: Int64
    let children: [DiskItem]?
    // Synthetic groups and folders with unreadable descendants cannot be trashed.
    var stamp: DiskStamp? = nil

    var isDirectory: Bool { children != nil }
    var items: [DiskItem] { children ?? [] }
}

struct DiskScanProgress: Sendable {
    var files = 0
    var bytes: Int64 = 0
    var unreadable = 0
    var folder = ""
}

struct DiskScan: Sendable {
    let url: URL
    let root: DiskItem
    let totals: DiskScanProgress
}

enum DiskScanner {
    private struct Folder {
        let name: String
        let initialBytes: Int64
        let initialErrors: Int
        let stamp: DiskStamp?
        var items: [DiskItem] = []

        mutating func finish(_ state: DiskScanProgress) -> DiskItem {
            items.sort { $0.bytes == $1.bytes ? $0.name < $1.name : $0.bytes > $1.bytes }
            return DiskItem(name: name, bytes: state.bytes - initialBytes, children: items,
                            stamp: state.unreadable == initialErrors ? stamp : nil)
        }
    }

    /// Walk physical entries without reading file contents, changing cwd or crossing mounts.
    static func scan(_ url: URL, progress: (DiskScanProgress) -> Void = { _ in }) throws -> DiskScan {
        try Task.checkCancellation()
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let root = url.standardizedFileURL.resolvingSymlinksInPath()
        let path = root.path
        let isStartupDisk = path == "/"
        let rootName = isStartupDisk ? (try? root.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "/" : root.lastPathComponent
        guard let buffer = strdup(path) else { throw POSIXError(.ENOMEM) }
        defer { free(buffer) }
        let paths: [UnsafeMutablePointer<CChar>?] = [buffer, nil]
        guard let tree = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { fts_close(tree) }

        var folders: [Folder] = []
        var links = Set<ino_t>()
        var state = DiskScanProgress()
        var nextReport = 0.0
        var visited = 0

        while let entry = fts_read(tree) {
            try Task.checkCancellation()
            let level = Int(entry.pointee.fts_level)
            let kind = Int32(entry.pointee.fts_info)
            if level == 0 && kind != FTS_D && kind != FTS_DP {
                let code = entry.pointee.fts_errno
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .ENOTDIR,
                                 userInfo: [NSFilePathErrorKey: path])
            }

            visited += 1
            if visited % 256 == 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if now >= nextReport {
                    state.folder = folders.last?.name ?? ""
                    progress(state)
                    nextReport = now + 0.15
                }
            }

            // The path belongs to fts and changes on the next read.
            func name() -> String {
                let offset = Int(entry.pointee.fts_pathlen) - Int(entry.pointee.fts_namelen)
                return String(cString: entry.pointee.fts_path.advanced(by: offset))
            }
            switch kind {
            case FTS_D:
                let folder = level == 0 ? rootName : name()
                folders.append(Folder(name: folder, initialBytes: state.bytes, initialErrors: state.unreadable,
                                      stamp: entry.pointee.fts_statp.map { DiskStamp($0.pointee) }))
                // On the startup disk, Data is also exposed through /Users, /Applications, etc.
                if isStartupDisk && level == 2 && folder == "Volumes" && folders[1].name == "System" {
                    fts_set(tree, entry, FTS_SKIP)
                }
            case FTS_F:
                guard let file = entry.pointee.fts_statp?.pointee, !folders.isEmpty else { continue }
                if file.st_nlink > 1 && !links.insert(file.st_ino).inserted { continue }
                state.files += 1
                let allocated = file.st_blocks * 512
                guard allocated > 0 else { continue }
                state.bytes += allocated
                folders[folders.count - 1].items.append(DiskItem(name: name(), bytes: allocated, children: nil, stamp: DiskStamp(file)))
            case FTS_DP:
                guard folders.count == level + 1 else { throw CocoaError(.fileReadUnknown) }
                var folder = folders.removeLast()
                let node = folder.finish(state)
                if level == 0 {
                    try Task.checkCancellation()
                    return DiskScan(url: root, root: node, totals: state)
                }
                if node.bytes > 0 { folders[folders.count - 1].items.append(node) }
            case FTS_DNR, FTS_ERR, FTS_NS, FTS_DC:
                state.unreadable += 1
                if folders.count > level { folders.removeLast() }
            default:
                break // Symbolic links, devices, sockets and other special files.
            }
        }
        throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: path])
    }
}
