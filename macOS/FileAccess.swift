import Foundation
import UniformTypeIdentifiers

struct ReaderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    init(localized message: String.LocalizationValue) { errorDescription = String(localized: message) }
}

actor FileAccess {
    private struct Grants: Codable {
        var files: [String] = []
        var directories: [String] = []
    }

    private let store: URL
    private var grants: Grants
    private static let limit = 32 * 1024 * 1024

    init() {
        let data = URL.applicationSupportDirectory.appending(path: "com.linguamark.reader", directoryHint: .isDirectory)
        store = data.appending(path: "grants.json")
        grants = (try? JSONDecoder().decode(Grants.self, from: Data(contentsOf: store))) ?? Grants()
    }

    static let types: [UTType] = ["md", "markdown", "json", "html", "htm", "pdf", "png", "jpg", "jpeg", "gif", "webp", "avif", "svg"]
        .compactMap { UTType(filenameExtension: $0) }

    nonisolated static func kind(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": return "markdown"
        case "json": return "json"
        case "htm", "html": return "html"
        case "pdf": return "pdf"
        case "png", "jpg", "jpeg", "gif", "webp", "avif", "svg": return "image"
        default: return "other"
        }
    }

    func identify(_ path: String) throws -> (url: URL, directory: Bool) {
        guard path.hasPrefix("/"), !path.contains("\0"), let resolved = realpath(path, nil) else {
            throw ReaderError(localized: "The item is missing or unavailable.")
        }
        defer { free(resolved) }
        let url = URL(fileURLWithPath: String(cString: resolved))
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
        guard metadata.isDirectory == true || metadata.isRegularFile == true else {
            throw ReaderError(localized: "Only regular files and folders can be opened.")
        }
        return (url, metadata.isDirectory == true)
    }

    private func isAuthorized(_ url: URL) -> Bool {
        let path = url.path
        return grants.files.contains(path) || grants.directories.contains { root in
            path == root || path.hasPrefix(root == "/" ? root : root + "/")
        }
    }

    func authorize(_ path: String) throws -> (url: URL, directory: Bool) {
        let entry = try identify(path)
        guard isAuthorized(entry.url) else {
            throw ReaderError(localized: "Choose this file or folder in the Open dialog to allow access.")
        }
        return entry
    }

    func accessRequest(_ path: String) throws -> (url: URL, directory: Bool)? {
        let entry = try identify(path)
        guard entry.directory || Self.kind(entry.url) != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        return isAuthorized(entry.url) ? nil : entry
    }

    func select(_ path: String, onlyIfCanonical: Bool = false, expectedDirectory: Bool? = nil) throws -> [String: String] {
        let entry = try identify(path)
        guard !onlyIfCanonical || entry.url.path == path,
              expectedDirectory == nil || expectedDirectory == entry.directory else {
            throw ReaderError(localized: "The item changed. Please try again.")
        }
        guard entry.directory || Self.kind(entry.url) != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        var updated = grants
        if entry.directory {
            if !updated.directories.contains(entry.url.path) { updated.directories.append(entry.url.path) }
        } else if !updated.files.contains(entry.url.path) {
            updated.files.append(entry.url.path)
        }
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: store, options: .atomic)
        grants = updated
        return ["kind": entry.directory ? "directory" : "file", "path": entry.url.path]
    }

    func read(_ path: String, revision: String?) throws -> [String: String]? {
        let entry = try authorize(path)
        let kind = Self.kind(entry.url)
        guard !entry.directory, kind != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        let fd = open(entry.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ReaderError(localized: "Could not read the file.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var actualPath = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &actualPath) == 0, String(cString: actualPath) == entry.url.path else {
            throw ReaderError(localized: "The file path changed.")
        }
        var stat = stat()
        guard fstat(fd, &stat) == 0, stat.st_mode & S_IFMT == S_IFREG, stat.st_size <= Self.limit else {
            throw ReaderError(localized: "Open a regular file up to 32 MiB.")
        }
        let current = "\(stat.st_mtimespec.tv_sec):\(stat.st_mtimespec.tv_nsec):\(stat.st_size)"
        if revision == current { return nil }
        let data = try handle.read(upToCount: Self.limit + 1) ?? Data()
        guard data.count <= Self.limit else { throw ReaderError(localized: "The file exceeds 32 MiB.") }
        var result = ["kind": kind, "path": path, "revision": current]
        switch kind {
        case "pdf": result["base64"] = data.base64EncodedString()
        case "image":
            let mime = UTType(filenameExtension: entry.url.pathExtension)?.preferredMIMEType ?? "image/png"
            result["dataUrl"] = "data:\(mime);base64,\(data.base64EncodedString())"
        default:
            guard let text = String(data: data, encoding: .utf8) else { throw ReaderError(localized: "Text files must use UTF-8 encoding.") }
            result["text"] = text
        }
        return result
    }

    func directory(_ path: String, filesOnly: Bool, recursive: Bool = true) throws -> [String: Any] {
        let root = try authorize(path)
        guard root.directory else { throw ReaderError(localized: "This path is not a folder.") }
        return ["status": "granted", "rootName": root.url.path,
                "entries": try entries(in: root.url, prefix: "", depth: 0, filesOnly: filesOnly, recursive: recursive)]
    }

    private func entries(in directory: URL, prefix: String, depth: Int, filesOnly: Bool, recursive: Bool) throws -> [[String: Any]] {
        guard depth <= 32 else { throw ReaderError(localized: "This folder is more than 32 levels deep. Choose a smaller folder.") }
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        var folders: [[String: Any]] = []
        var files: [[String: Any]] = []
        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { continue }
            let name = url.lastPathComponent
            let path = prefix + name
            if values.isRegularFile == true {
                files.append(["name": name, "path": path, "type": "file", "fileKind": Self.kind(url)])
            } else if values.isDirectory == true && !filesOnly {
                var folder: [String: Any] = ["name": name, "path": path, "type": "directory"]
                if recursive {
                    folder["children"] = try entries(in: url, prefix: path + "/", depth: depth + 1, filesOnly: false, recursive: true)
                }
                folders.append(folder)
            }
        }
        return folders + files
    }

    func workspaceDirectory(_ path: String, query: String, showAll: Bool, recursive: Bool = false) throws -> WorkspaceListing {
        let root = try authorize(path)
        guard root.directory else { throw ReaderError("This path is not a folder.") }
        var remaining = 20_000
        var skipped = 0
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = try workspaceEntries(
            in: root.url, root: root.url.path, query: query, showAll: showAll, recursive: recursive,
            depth: 0, remaining: &remaining, skipped: &skipped
        )
        var notices: [String] = []
        if remaining == 0 { notices.append("Showing a partial listing. Refine the filter or choose a smaller folder.") }
        if skipped > 0 { notices.append("Some folders could not be searched.") }
        return WorkspaceListing(entries: entries, notice: notices.isEmpty ? nil : notices.joined(separator: " "))
    }

    private func workspaceEntries(
        in directory: URL, root: String, query: String, showAll: Bool, recursive: Bool,
        depth: Int, remaining: inout Int, skipped: inout Int
    ) throws -> [WorkspaceEntry] {
        try Task.checkCancellation()
        guard depth <= 32 else {
            skipped += 1
            return []
        }
        let canonical = try authorize(directory.path)
        guard canonical.directory, canonical.url.path == directory.path,
              directory.path == root || directory.path.hasPrefix(root == "/" ? root : root + "/") else {
            throw ReaderError("The folder path changed. Reopen the folder to continue.")
        }
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let dependencies: Set<String> = ["node_modules", "vendor", "Pods", "Carthage", "DerivedData", "build", "dist", "target", "__pycache__"]
        var folders: [WorkspaceEntry] = []
        var documents: [WorkspaceEntry] = []
        for url in urls {
            try Task.checkCancellation()
            guard remaining > 0 else { break }
            remaining -= 1
            let name = url.lastPathComponent
            if !showAll && name.hasPrefix(".") { continue }
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { continue }
            if values.isDirectory == true {
                if !showAll && dependencies.contains(name) { continue }
                var children: [WorkspaceEntry]?
                if recursive || !query.isEmpty {
                    do {
                        children = try workspaceEntries(
                            in: url, root: root, query: query, showAll: showAll, recursive: recursive,
                            depth: depth + 1, remaining: &remaining, skipped: &skipped
                        )
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        skipped += 1
                        continue
                    }
                    if children?.isEmpty != false { continue }
                }
                folders.append(WorkspaceEntry(name: name, path: url.path, isDirectory: true, fileKind: "other", children: children))
            } else if values.isRegularFile == true {
                let kind = Self.kind(url)
                guard showAll || kind != "other", query.isEmpty || name.localizedStandardContains(query) else { continue }
                documents.append(WorkspaceEntry(name: name, path: url.path, isDirectory: false, fileKind: kind))
            }
        }
        return folders + documents
    }

    func link(source: String, target: String) throws -> (url: URL, directory: Bool, authorized: Bool) {
        guard try !authorize(source).directory else { throw ReaderError("链接来源必须是已授权的文件") }
        let entry = try identify(target)
        guard entry.directory || Self.kind(entry.url) != "other" else { throw ReaderError("不支持此链接目标") }
        return (entry.url, entry.directory, isAuthorized(entry.url))
    }
}
