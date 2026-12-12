import Foundation
import UniformTypeIdentifiers

struct ReaderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    init(localized message: String.LocalizationValue) { errorDescription = String(localized: message) }
}

struct DocumentData: Sendable {
    let url: URL
    let kind: String
    let revision: String
    let contents: Data

    var text: String? { String(data: contents, encoding: .utf8) }

    var imageURL: String {
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return "data:\(mime);base64,\(contents.base64EncodedString())"
    }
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
        let identity = Bundle.main.bundleIdentifier ?? "com.linguamark.reader"
        let data = URL.applicationSupportDirectory.appending(path: identity, directoryHint: .isDirectory)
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

    func read(_ path: String, revision: String? = nil) throws -> DocumentData? {
        let entry = try authorize(path)
        let kind = Self.kind(entry.url)
        guard !entry.directory, kind != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        let (handle, metadata) = try openFile(entry.url)
        let current = "\(metadata.st_mtimespec.tv_sec):\(metadata.st_mtimespec.tv_nsec):\(metadata.st_size)"
        if revision == current { return nil }
        let data = try handle.read(upToCount: Self.limit + 1) ?? Data()
        guard data.count <= Self.limit else { throw ReaderError(localized: "The file exceeds 32 MiB.") }
        if ["markdown", "html", "json"].contains(kind), String(data: data, encoding: .utf8) == nil {
            throw ReaderError(localized: "Text files must use UTF-8 encoding.")
        }
        return DocumentData(url: entry.url, kind: kind, revision: current, contents: data)
    }

    func previewText(_ path: String) throws -> String {
        try Task.checkCancellation()
        let entry = try authorize(path)
        guard !entry.directory, ["markdown", "json"].contains(Self.kind(entry.url)) else { return "" }
        let (handle, _) = try openFile(entry.url)
        let prefix = try handle.read(upToCount: 2_048) ?? Data()
        return String(decoding: prefix, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("```") && !$0.hasPrefix("---") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#>*- \t")) }
            .filter { !$0.isEmpty }
            .prefix(4)
            .joined(separator: " ")
    }

    private func openFile(_ url: URL) throws -> (FileHandle, stat) {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ReaderError(localized: "Could not read the file.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var actualPath = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &actualPath) == 0, String(cString: actualPath) == url.path else {
            throw ReaderError(localized: "The file path changed.")
        }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size <= Self.limit else {
            throw ReaderError(localized: "Open a regular file up to 32 MiB.")
        }
        return (handle, metadata)
    }

    func workspaceDirectory(_ path: String, query: String, showAll: Bool, recursive: Bool = false, limit: Int = 20_000) throws -> WorkspaceListing {
        let root = try authorize(path)
        guard root.directory else { throw ReaderError("This path is not a folder.") }
        var remaining = max(0, limit)
        var skipped = 0
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = try workspaceEntries(
            in: root.url, root: root.url.path, query: query, showAll: showAll, recursive: recursive,
            depth: 0, remaining: &remaining, skipped: &skipped
        )
        var notices: [String] = []
        if remaining == 0 { notices.append("Showing a partial listing. Refine the filter or choose a smaller folder.") }
        if skipped > 0 { notices.append("Some folders could not be searched.") }
        return WorkspaceListing(entries: entries, notice: notices.isEmpty ? nil : notices.joined(separator: " "), visited: limit - remaining)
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
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]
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
                    if !query.isEmpty && children?.isEmpty != false { continue }
                }
                folders.append(WorkspaceEntry(name: name, path: url.path, isDirectory: true, fileKind: "other", modified: values.contentModificationDate, children: children))
            } else if values.isRegularFile == true {
                let kind = Self.kind(url)
                guard showAll || kind != "other", query.isEmpty || name.localizedStandardContains(query) else { continue }
                documents.append(WorkspaceEntry(name: name, path: url.path, isDirectory: false, fileKind: kind, modified: values.contentModificationDate))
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
