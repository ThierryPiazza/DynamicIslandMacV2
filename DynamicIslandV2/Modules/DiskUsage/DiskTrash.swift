import AppKit
import Security

struct DiskTarget: Identifiable, Sendable {
    let url: URL
    let item: DiskItem
    var id: URL { url }
    var isApp: Bool { item.isDirectory && url.pathExtension.lowercased() == "app" }

    init(url: URL, item: DiskItem) {
        self.url = url
        self.item = item
    }

    init(location: DiskLocation, index: Int) {
        let child = location.item.items[index]
        self.init(url: location.url.appendingPathComponent(child.name, isDirectory: child.isDirectory), item: child)
    }
}

struct DiskReview: Identifiable, Sendable {
    let id = UUID()
    struct Entry: Identifiable, Sendable {
        let target: DiskTarget
        var id: URL { target.url }
        var bundleID: String?
        var extras: [DiskTarget] = []
        var note: String?
    }
    let entries: [Entry]

    func bytes(including checked: Set<URL>) -> Int64 {
        entries.reduce(0) { total, entry in
            total + entry.target.item.bytes + entry.extras.filter { checked.contains($0.url) }
                .reduce(0) { $0 + $1.item.bytes }
        }
    }
}

struct DiskTrashResult: Sendable {
    var moved = 0
    var failures: [String] = []
}

struct DiskCleanup {
    struct Refusal: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
        init(_ reason: String) { self.reason = reason }
    }

    var home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
    var applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
    var runningApps: () -> [URL] = { NSWorkspace.shared.runningApplications.compactMap(\.bundleURL) }
    var installedCopies: (String) -> [URL] = { NSWorkspace.shared.urlsForApplications(withBundleIdentifier: $0) }
    var signed: (URL, String) -> Bool = DiskCleanup.validSignature
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private static let protectedFolders: Set<String> = [
        "applications", "desktop", "documents", "downloads", "library", "movies", "music",
        "pictures", "public", "sites", "system", "users", "private", "volumes", "backups.backupdb"
    ]

    // Pure path check for the UI. Repeated with filesystem checks at both trust boundaries.
    func allows(_ target: DiskTarget) -> Bool {
        let url = target.url
        guard target.item.stamp != nil, url.isFileURL, url.lastPathComponent == target.item.name else { return false }
        let parts = url.pathComponents
        let relative: ArraySlice<String>
        if parts.starts(with: home.pathComponents) {
            relative = parts.dropFirst(home.pathComponents.count)
            if relative.first?.lowercased() == "library" { return false }
        } else if parts.starts(with: applications.pathComponents) {
            return target.isApp && parts.count == applications.pathComponents.count + 1 &&
                !target.item.name.hasPrefix(".") && url.path != Bundle.main.bundlePath
        } else if parts.starts(with: ["/", "Volumes"]), parts.count > 3 {
            relative = parts.dropFirst(3)
            if let first = relative.first, Self.protectedFolders.contains(first.lowercased()) { return false }
        } else {
            return false
        }
        guard let first = relative.first, !first.hasPrefix("."),
              relative.count > 1 || !Self.protectedFolders.contains(first.lowercased()),
              url.path != Bundle.main.bundlePath else { return false }
        return !relative.dropLast().contains { $0.lowercased().hasSuffix(".app") }
    }

    private func validate(_ target: DiskTarget, related: Bool = false) throws {
        let url = target.url
        guard related || allows(target) else { throw Refusal("Elemento protetto o analisi incompleta.") }
        guard url.standardizedFileURL.path == url.path, url.resolvingSymlinksInPath().path == url.path else {
            throw Refusal("Percorso modificato o collegamento simbolico.")
        }
        var info = stat()
        guard lstat(url.path, &info) == 0, DiskStamp(info) == target.item.stamp,
              info.st_mode & S_IFMT == (target.item.isDirectory ? S_IFDIR : S_IFREG) else {
            throw Refusal("Elemento cambiato. Aggiorna l’analisi.")
        }
        let flags = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | SF_RESTRICTED)
        guard info.st_flags & flags == 0, !related || info.st_uid == getuid() else {
            throw Refusal("Elemento protetto o di un altro utente.")
        }
        if target.item.isDirectory {
            guard try url.resourceValues(forKeys: [.isVolumeKey]).isVolume != true else {
                throw Refusal("Non puoi spostare un intero volume.")
            }
            if !related && runningApps().contains(where: { $0.pathComponents.starts(with: url.pathComponents) }) {
                throw Refusal("Chiudi prima l’app in esecuzione.")
            }
        }
    }

    private func verifyContents(_ target: DiskTarget, related: Bool = false) throws {
        try validate(target, related: related)
        if target.item.isDirectory {
            let current = try DiskScanner.scan(target.url)
            guard current.totals.unreadable == 0, current.root == target.item else {
                throw Refusal("Contenuto cambiato o non leggibile. Aggiorna l’analisi.")
            }
        }
        try validate(target, related: related)
    }

    private func appID(_ app: URL) throws -> String {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        var metadata = stat()
        guard plist.resolvingSymlinksInPath().path == plist.path,
              lstat(plist.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_size > 0, metadata.st_size <= 4_194_304,
              let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundlePackageType"] as? String == "APPL",
              let id = info["CFBundleIdentifier"] as? String, id.utf8.count <= 200,
              id.range(of: #"\A[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z"#, options: .regularExpression) != nil,
              !id.lowercased().hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier else {
            throw Refusal("App di sistema, in uso o senza identificativo valido.")
        }
        return id
    }

    private static func validSignature(_ app: URL, _ id: String) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: 0)
        let rule = "anchor apple generic and identifier \"\(id)\""
        guard SecStaticCodeCreateWithPath(app as CFURL, flags, &code) == errSecSuccess,
              let code, SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private func uniqueInstall(_ app: URL, id: String) -> Bool {
        let parent = app.deletingLastPathComponent().path
        guard parent == applications.path || parent == home.appendingPathComponent("Applications").path else { return false }
        let paths = Set(installedCopies(id).map { $0.resolvingSymlinksInPath().path })
        return paths == [app.path]
    }

    // No substring searches, vendor folders, preference files, containers or user documents.
    private func candidates(_ id: String) -> [URL] {
        ["Caches", "Logs"].map {
            home.appendingPathComponent("Library/\($0)", isDirectory: true).appendingPathComponent(id, isDirectory: true)
        }
    }

    func prepare(_ targets: [DiskTarget]) throws -> DiskReview {
        var entries: [DiskReview.Entry] = []
        for target in targets {
            try Task.checkCancellation()
            do {
                try validate(target)
                var entry = DiskReview.Entry(target: target)
                if target.isApp {
                    let id = try appID(target.url)
                    entry.bundleID = id
                    if uniqueInstall(target.url, id: id), signed(target.url, id) {
                        for url in candidates(id) {
                            try Task.checkCancellation()
                            var info = stat()
                            guard url.resolvingSymlinksInPath().path == url.path,
                                  lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                                  info.st_uid == getuid(),
                                  (try? url.resourceValues(forKeys: [.nameKey]).name) == id,
                                  let scan = try? DiskScanner.scan(url), scan.root.bytes > 0,
                                  scan.root.stamp == DiskStamp(info) else { continue }
                            let extra = DiskTarget(url: url, item: scan.root)
                            if (try? validate(extra, related: true)) != nil { entry.extras.append(extra) }
                        }
                        if entry.extras.isEmpty { entry.note = "Nessuna cache o registro identificato con certezza." }
                    } else {
                        entry.note = "Solo l’app. Firma o installazione univoca non verificata."
                    }
                }
                entries.append(entry)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw Refusal("\(target.item.name) — \(error.localizedDescription)")
            }
        }
        return DiskReview(entries: entries)
    }

    func perform(_ review: DiskReview, including checked: Set<URL>) -> DiskTrashResult {
        var result = DiskTrashResult()
        for entry in review.entries {
            let target = entry.target
            let extras = entry.extras.filter { checked.contains($0.url) }
            do {
                if target.isApp {
                    try validate(target)
                    let id = try appID(target.url)
                    guard id == entry.bundleID else { throw Refusal("Identificativo dell’app cambiato.") }
                    if !extras.isEmpty {
                        guard uniqueInstall(target.url, id: id), signed(target.url, id) else {
                            throw Refusal("Firma o installazione cambiata.")
                        }
                    }
                }
                try verifyContents(target)
                try moveToTrash(target.url)
                result.moved += 1
            } catch {
                result.failures.append("\(target.item.name) — \(error.localizedDescription)")
                continue // Never move related files if the app did not reach the Trash.
            }
            for extra in extras {
                do {
                    guard target.isApp, let id = entry.bundleID, candidates(id).contains(extra.url),
                          !FileManager.default.fileExists(atPath: target.url.path) else {
                        throw Refusal("Associazione non valida.")
                    }
                    try verifyContents(extra, related: true)
                    try moveToTrash(extra.url)
                    result.moved += 1
                } catch {
                    result.failures.append("\(extra.url.path) — \(error.localizedDescription)")
                }
            }
        }
        return result
    }
}
