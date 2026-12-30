import Foundation
import UniformTypeIdentifiers
import NacreDomain
import NacreApplication

package actor FileAccess: LibraryFileAccess {
    private struct Grants: Codable {
        var files: [String] = []
        var directories: [String] = []
        // Older grants have no image-only permissions.
        var imageFolders: Set<String>?
    }

    private let store: URL
    private var grants: Grants
    private static let limit = 32 * 1024 * 1024

    package init(grantsAt location: URL? = nil) {
        let identity = Bundle.main.bundleIdentifier ?? "com.ssbun.nacre"
        let data = URL.applicationSupportDirectory.appending(path: identity, directoryHint: .isDirectory)
        let store = location ?? data.appending(path: "grants.json")
        self.store = store
        let legacy = URL.applicationSupportDirectory
            .appending(path: "com.linguamark.reader/grants.json")
        let source = location == nil && identity == "com.ssbun.nacre"
            && !FileManager.default.fileExists(atPath: store.path) ? legacy : store
        grants = (try? JSONDecoder().decode(Grants.self, from: Data(contentsOf: source))) ?? Grants()
    }

    package static let types: [UTType] = ["md", "markdown", "excalidraw", "json", "html", "htm", "pdf", "png", "jpg", "jpeg", "gif", "webp", "avif", "svg"]
        .compactMap { UTType(filenameExtension: $0) }

    private func identify(_ path: String) throws -> (url: URL, directory: Bool) {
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

    package func authorize(_ path: String) throws -> (url: URL, directory: Bool) {
        let entry = try identify(path)
        guard isAuthorized(entry.url) else {
            throw ReaderError(localized: "Choose this file or folder in the Open dialog to allow access.")
        }
        return entry
    }

    package func imageAccess(source: String, path: String) throws -> (folder: String?, allowed: Bool) {
        let document = try authorize(source)
        let image = try identify(path)
        guard !document.directory, !image.directory, image.url.path == path,
              DocumentData.kind(of: image.url) == "image" else {
            throw ReaderError(localized: "Image access was unavailable.")
        }
        let parent = document.url.deletingLastPathComponent().path
        let folder = parent != "/" && path.hasPrefix(parent + "/") ? parent : nil
        // A document outside the approved tree cannot use its image permission.
        let covered = grants.imageFolders?.contains { root in
            document.url.path.hasPrefix(root + "/") && path.hasPrefix(root + "/")
        } == true
        return (folder, covered || isAuthorized(image.url))
    }

    package func allowImageFolder(_ folder: String, source: String, path: String) throws {
        guard try imageAccess(source: source, path: path).folder == folder else {
            throw ReaderError(localized: "The item changed. Please try again.")
        }
        var updated = grants
        updated.imageFolders = (updated.imageFolders ?? []).union([folder])
        try persist(updated)
    }

    package func readImage(source: String, path: String) throws -> DocumentData {
        try Task.checkCancellation()
        guard try imageAccess(source: source, path: path).allowed else {
            throw ReaderError(localized: "Image access was unavailable.")
        }
        let url = URL(fileURLWithPath: path)
        let (handle, metadata) = try openFile(url)
        return try readDocument(at: url, kind: "image", handle: handle, revision: fileRevision(metadata))
    }

    package func accessRequest(_ path: String) throws -> (url: URL, directory: Bool)? {
        try checkPreviewPath(path)
        let entry = try identify(path)
        if isAuthorized(entry.url) { return nil }
        guard entry.directory || DocumentData.kind(of: entry.url) != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        return entry
    }

    package func select(_ path: String, onlyIfCanonical: Bool = false, expectedDirectory: Bool? = nil) throws -> [String: String] {
        let entry = try identify(path)
        guard !onlyIfCanonical || entry.url.path == path,
              expectedDirectory == nil || expectedDirectory == entry.directory else {
            throw ReaderError(localized: "The item changed. Please try again.")
        }
        guard entry.directory || DocumentData.kind(of: entry.url) != "other" else { throw ReaderError(localized: "This file type is unsupported.") }
        var updated = grants
        if entry.directory {
            if !updated.directories.contains(entry.url.path) { updated.directories.append(entry.url.path) }
        } else if !updated.files.contains(entry.url.path) {
            updated.files.append(entry.url.path)
        }
        try persist(updated)
        return ["kind": entry.directory ? "directory" : "file", "path": entry.url.path]
    }

    private func persist(_ updated: Grants) throws {
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: store, options: .atomic)
        grants = updated
    }

    // Bookmarks identify moved items but never grant access to a new location.
    package func track(_ paths: Set<String>, previous: [String: Data]) -> TrackedLibraryItems {
        var result = TrackedLibraryItems()
        for path in paths.sorted(by: { $0.count < $1.count }) {
            if Task.isCancelled { break }
            if let old = previous[path] {
                result.bookmarks[path] = old
                if FileManager.default.fileExists(atPath: path) { continue }
                var stale = false
                guard let url = try? URL(resolvingBookmarkData: old, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
                      url.path != path, !url.pathComponents.contains(".Trash"), !url.pathComponents.contains(".Trashes"),
                      let entry = try? authorize(url.path), entry.url.path == url.path,
                      !result.changes.contains(where: { $0.includes(path) }) else { continue }
                result.changes.append(LibraryRelocation(source: path, destination: url.path))
            } else if let entry = try? authorize(path), entry.url.path == path {
                result.bookmarks[path] = try? entry.url.bookmarkData(options: .minimalBookmark)
            }
        }
        return result
    }

    // Only native, confirmed file commands reach this path. A read grant alone never initiates a write.
    package func mutationIdentity(_ request: LibraryFileRequest) throws -> String {
        let source = request.source
        let entry = try authorize(source.path)
        guard source.path != "/", entry.url.path == source.path, entry.directory == request.directory else {
            throw ReaderError(localized: "The item changed. Please try again.")
        }
        func identity(_ url: URL) throws -> String {
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else {
                throw ReaderError(localized: "The item changed. Please try again.")
            }
            return "\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
        }
        let original = try identity(source)
        guard let target = request.destination else { return original }
        let parent = target.deletingLastPathComponent()
        let folder = try identify(parent.path)
        guard folder.directory, folder.url.path == parent.path else {
            throw ReaderError(localized: "The folder path changed. Reopen the folder to continue.")
        }
        switch request.action {
        case .newFolder, .newMarkdown:
            guard entry.directory, parent.path == source.path else { throw ReaderError(localized: "Choose a folder.") }
        case .copy, .move:
            if parent.path != source.deletingLastPathComponent().path { _ = try authorize(parent.path) }
        case .trash: break
        }
        var existing = stat()
        guard lstat(target.path, &existing) != 0, errno == ENOENT else {
            throw ReaderError(localized: "An item already exists there or the destination is inaccessible.")
        }
        return try original + ":" + identity(parent)
    }

    /// After a successful disk change, report grant persistence failures without retrying the mutation.
    package func perform(_ request: LibraryFileRequest, matching identity: String) throws -> String? {
        guard try mutationIdentity(request) == identity else { throw ReaderError(localized: "The item changed. Please try again.") }
        let manager = FileManager.default
        let source = request.source
        if let target = request.destination {
            switch request.action {
            case .newFolder: try manager.createDirectory(at: target, withIntermediateDirectories: false)
            case .newMarkdown: try Data().write(to: target, options: .withoutOverwriting)
            case .copy: try manager.copyItem(at: source, to: target)
            case .move: try manager.moveItem(at: source, to: target)
            case .trash: return nil
            }
        } else if request.action == .trash {
            try manager.trashItem(at: source, resultingItemURL: nil)
        }
        var updated = grants
        if request.relocates {
            let change = LibraryRelocation(source: source.path, destination: request.destination?.path)
            updated.files = updated.files.compactMap(change.path)
            updated.directories = updated.directories.compactMap(change.path)
        }
        if let target = request.destination, !isAuthorized(target) {
            if request.directory && request.action != .newMarkdown {
                if !updated.directories.contains(target.path) { updated.directories.append(target.path) }
            } else if !updated.files.contains(target.path) { updated.files.append(target.path) }
        }
        guard updated.files != grants.files || updated.directories != grants.directories else { return nil }
        grants = updated
        do { try JSONEncoder().encode(updated).write(to: store, options: .atomic) }
        catch { return String(localized: "The disk change succeeded, but Nacre could not save access permissions.") }
        return nil
    }

    package func read(_ path: String, revision: String? = nil) throws -> DocumentData? {
        try Task.checkCancellation()
        try checkPreviewPath(path)
        let entry = try authorize(path)
        guard !entry.directory else { throw ReaderError(localized: "This file type is unsupported.") }
        let (handle, metadata) = try openFile(entry.url)
        let current = fileRevision(metadata)
        if revision == current { return nil }
        return try readDocument(at: entry.url, kind: DocumentData.kind(of: entry.url), handle: handle, revision: current)
    }

    /// Reads attributes from the same validated file descriptor used for document previews.
    package func fileInfo(for path: String) throws -> DocumentFileInfo {
        try Task.checkCancellation()
        try checkPreviewPath(path)
        let entry = try authorize(path)
        guard !entry.directory else { throw ReaderError(localized: "Could not read the file.") }
        let (_, metadata) = try openFile(entry.url, sizeLimit: nil)
        let modified = Double(metadata.st_mtimespec.tv_sec) + Double(metadata.st_mtimespec.tv_nsec) / 1_000_000_000
        return DocumentFileInfo(url: entry.url, size: metadata.st_size, modified: Date(timeIntervalSince1970: modified))
    }

    private func checkPreviewPath(_ path: String) throws {
        guard path.hasPrefix("/"), !path.contains("\0") else { return }
        var metadata = stat()
        if lstat(path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFLNK {
            throw ReaderError(localized: "Symbolic links cannot be previewed.")
        }
    }

    /// Reads an authorized Markdown file and captures its version for a future save.
    package func markdownForEditing(_ path: String) throws -> MarkdownFile {
        let entry = try authorize(path)
        guard !entry.directory, DocumentData.kind(of: entry.url) == "markdown" else {
            throw ReaderError(localized: "Only Markdown files can be edited.")
        }
        return try markdownFile(at: entry.url)
    }

    /// Replaces the original file if its identity and contents still match the draft's baseline.
    package func saveMarkdown(_ source: String, basedOn baseline: MarkdownFile,
                      diagnosticContext: DiagnosticLog.Context? = nil) throws -> MarkdownFile {
        func report(_ stage: DiagnosticLog.Event.Stage, _ result: DiagnosticLog.Event.Result) {
            DiagnosticLog.shared.record(.init(.save, .init(stage: stage, result: result)), context: diagnosticContext)
        }

        let bytes = baseline.contents(with: source)
        guard bytes.count <= Self.limit else {
            report(.fileCheck, .tooLarge)
            throw ReaderError(localized: "The file exceeds 32 MiB.")
        }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<MarkdownFile, Error>?
        coordinator.coordinate(writingItemAt: baseline.document.url, options: .forReplacing, error: &coordinationError) { url in
            result = Result {
                let entry: (url: URL, directory: Bool)
                do { entry = try authorize(url.path) }
                catch { report(.fileCheck, .failed); throw error }
                guard !entry.directory, entry.url.path == baseline.path, url.path == baseline.path,
                      DocumentData.kind(of: entry.url) == "markdown" else {
                    report(.fileCheck, .changedOnDisk)
                    throw ReaderError(localized: "The Markdown file moved or changed on disk. Your draft is still open.")
                }
                let (handle, metadata) = try openFile(entry.url, writable: true, diagnosticContext: diagnosticContext)
                let current = try readDocument(at: entry.url, kind: "markdown", handle: handle, revision: fileRevision(metadata))
                guard metadata.st_dev == baseline.device, metadata.st_ino == baseline.inode,
                      current.revision == baseline.document.revision, current.contents == baseline.document.contents else {
                    report(.fileCheck, .changedOnDisk)
                    throw ReaderError(localized: "The Markdown file changed on disk. Your draft is still open.")
                }
                report(.fileCheck, .succeeded)
                if bytes != current.contents {
                    try replaceMarkdown(bytes, at: entry.url, original: handle, metadata: metadata, diagnosticContext: diagnosticContext)
                } else {
                    report(.replace, .unchanged)
                }
                return try markdownFile(at: entry.url)
            }
        }
        if let coordinationError { report(.fileCheck, .ioFailure); throw coordinationError }
        guard let result else { report(.fileCheck, .failed); throw ReaderError(localized: "Could not save the Markdown file.") }
        return try result.get()
    }

    private func replaceMarkdown(_ bytes: Data, at url: URL, original: FileHandle, metadata: stat,
                                 diagnosticContext: DiagnosticLog.Context?) throws {
        var outcome = DiagnosticLog.Event.Result.ioFailure
        defer {
            DiagnosticLog.shared.record(.init(.save, .init(stage: .replace, result: outcome)), context: diagnosticContext)
        }
        let parent = url.deletingLastPathComponent().path
        let directory = open(parent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw ReaderError(localized: "Could not save the Markdown file.") }
        defer { close(directory) }
        guard descriptor(directory, matches: parent) else {
            outcome = .changedOnDisk
            throw ReaderError(localized: "The Markdown file moved or changed on disk. Your draft is still open.")
        }

        let stagingName = ".nacre-\(UUID().uuidString).tmp"
        let fd = openat(directory, stagingName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ReaderError(localized: "Could not save the Markdown file.") }
        let staging = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { _ = unlinkat(directory, stagingName, 0) }
        try staging.write(contentsOf: bytes)
        guard fcopyfile(original.fileDescriptor, fd, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0 else {
            throw ReaderError(localized: "Could not preserve the Markdown file's attributes.")
        }
        // Keep the permissions and other metadata. Set a new modification date for the edited content.
        guard futimens(fd, nil) == 0 else { throw ReaderError(localized: "Could not save the Markdown file.") }
        try staging.synchronize()

        let name = url.lastPathComponent
        var destination = stat()
        guard descriptor(directory, matches: parent),
              fstatat(directory, name, &destination, AT_SYMLINK_NOFOLLOW) == 0,
              destination.st_dev == metadata.st_dev, destination.st_ino == metadata.st_ino,
              fileRevision(destination) == fileRevision(metadata),
              destination.st_ctimespec.tv_sec == metadata.st_ctimespec.tv_sec,
              destination.st_ctimespec.tv_nsec == metadata.st_ctimespec.tv_nsec else {
            outcome = .changedOnDisk
            throw ReaderError(localized: "The Markdown file changed on disk. Your draft is still open.")
        }
        guard renameat(directory, stagingName, directory, name) == 0 else {
            throw ReaderError(localized: "Could not save the Markdown file.")
        }
        outcome = .succeeded
    }

    private func markdownFile(at url: URL) throws -> MarkdownFile {
        let (handle, metadata) = try openFile(url)
        let document = try readDocument(at: url, kind: "markdown", handle: handle, revision: fileRevision(metadata))
        guard let source = document.text else { throw ReaderError(localized: "Text files must use UTF-8 encoding.") }
        return MarkdownFile(document: document, source: source, device: metadata.st_dev, inode: metadata.st_ino)
    }

    private func fileRevision(_ metadata: stat) -> String {
        let version = "\(metadata.st_mtimespec.tv_sec):\(metadata.st_mtimespec.tv_nsec):\(metadata.st_size)"
        let change = "\(metadata.st_ctimespec.tv_sec):\(metadata.st_ctimespec.tv_nsec)"
        return "\(version):\(metadata.st_dev):\(metadata.st_ino):\(change)"
    }

    private func readDocument(at url: URL, kind: String, handle: FileHandle, revision: String) throws -> DocumentData {
        let data = try handle.read(upToCount: Self.limit + 1) ?? Data()
        guard data.count <= Self.limit else { throw ReaderError(localized: "The file exceeds 32 MiB.") }
        if kind == "other" {
            let text = try plainText(from: data)
            return DocumentData(url: url, kind: "text", revision: revision, contents: text)
        }
        if ["markdown", "html", "json"].contains(kind), String(data: data, encoding: .utf8) == nil {
            throw ReaderError(localized: "Text files must use UTF-8 encoding.")
        }
        return DocumentData(url: url, kind: kind, revision: revision, contents: data)
    }

    private func plainText(from data: Data) throws -> Data {
        let encoding: String.Encoding
        if data.starts(with: [0xff, 0xfe, 0x00, 0x00]) || data.starts(with: [0x00, 0x00, 0xfe, 0xff]) {
            encoding = .utf32
        } else if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
            encoding = .utf16
        } else {
            encoding = .utf8
        }
        guard let text = String(data: data, encoding: encoding), !text.unicodeScalars.contains(where: { scalar in
            let code = scalar.value
            return (code < 0x20 && code != 9 && code != 10 && code != 13) || code == 0x7f
        }) else {
            throw ReaderError(localized: "This file is binary or uses an unsupported text encoding.")
        }
        guard text.utf8.count <= Self.limit else { throw ReaderError(localized: "The text preview exceeds 32 MiB.") }
        return Data(text.utf8)
    }

    package func previewText(_ path: String, gallery: Bool = false) throws -> String {
        try Task.checkCancellation()
        let entry = try authorize(path)
        guard !entry.directory, ["markdown", "json"].contains(DocumentData.kind(of: entry.url)) else { return "" }
        let (handle, _) = try openFile(entry.url)
        let prefix = try handle.read(upToCount: gallery ? 8_192 : 2_048) ?? Data()
        let text = String(decoding: prefix, as: UTF8.self)
        if gallery {
            guard DocumentData.kind(of: entry.url) == "markdown" else { return text }
            let source = text.drop(while: { $0 == "\u{FEFF}" })
            let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return String(source) }
            let body = lines.dropFirst().drop(while: { !["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }).dropFirst()
            return body.isEmpty ? MarkdownSummary.extract(from: text) : body.joined(separator: "\n")
        }
        if DocumentData.kind(of: entry.url) == "markdown" { return MarkdownSummary.extract(from: text) }
        return text.split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("```") && !$0.hasPrefix("---") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#>*- \t")) }
            .filter { !$0.isEmpty }
            .prefix(4)
            .joined(separator: " ")
    }

    private func openFile(_ url: URL, writable: Bool = false, sizeLimit: Int? = FileAccess.limit,
                          diagnosticContext: DiagnosticLog.Context? = nil) throws -> (FileHandle, stat) {
        let access = writable ? O_RDWR : O_RDONLY
        let fd = open(url.path, access | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if writable {
                let outcome: DiagnosticLog.Event.Result
                switch errno {
                case EACCES, EPERM, EROFS: outcome = .denied
                case ENOENT, ELOOP: outcome = .changedOnDisk
                default: outcome = .ioFailure
                }
                DiagnosticLog.shared.record(.init(.save, .init(stage: .fileCheck, result: outcome)), context: diagnosticContext)
                throw ReaderError(localized: "The Markdown file is not writable.")
            }
            throw ReaderError(localized: "Could not read the file.")
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard descriptor(fd, matches: url.path) else { throw ReaderError(localized: "The file path changed.") }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
            throw ReaderError(localized: "Open a regular file up to 32 MiB.")
        }
        if let sizeLimit, metadata.st_size > sizeLimit {
            throw ReaderError(localized: "Open a regular file up to 32 MiB.")
        }
        return (handle, metadata)
    }

    private func descriptor(_ fd: Int32, matches path: String) -> Bool {
        var actualPath = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return fcntl(fd, F_GETPATH, &actualPath) == 0 && String(cString: actualPath) == path
    }

    /// Lists the direct children of an authorized folder without reading file contents.
    package func sidebarEntries(in path: String, showHidden: Bool) throws -> [WorkspaceEntry] {
        try Task.checkCancellation()
        let directory = try authorize(path)
        guard directory.directory, directory.url.path == path else {
            throw ReaderError(localized: "The folder path changed. Reopen the folder to continue.")
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(at: directory.url, includingPropertiesForKeys: Array(keys),
                                                               options: showHidden ? [] : [.skipsHiddenFiles])
        var folders: [WorkspaceEntry] = []
        var files: [WorkspaceEntry] = []
        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            try Task.checkCancellation()
            let metadata = try? url.resourceValues(forKeys: keys)
            let isLink = metadata?.isSymbolicLink == true
            let isFolder = metadata?.isDirectory == true && !isLink
            let entry = WorkspaceEntry(name: url.lastPathComponent, path: url.path, isDirectory: isFolder,
                                       fileKind: isLink ? "link" : DocumentData.kind(of: url), modified: nil)
            if isFolder { folders.append(entry) }
            else { files.append(entry) }
        }
        return folders + files
    }

    package func workspaceDirectory(_ path: String, query: String, showAll: Bool, recursive: Bool = false, limit: Int = 20_000) throws -> WorkspaceListing {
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
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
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
                let kind = DocumentData.kind(of: url)
                guard showAll || kind != "other", query.isEmpty || name.localizedStandardContains(query) else { continue }
                documents.append(WorkspaceEntry(name: name, path: url.path, isDirectory: false, fileKind: kind,
                                                modified: values.contentModificationDate, byteCount: values.fileSize))
            }
        }
        return folders + documents
    }

    package func link(source: String, target: String) throws -> (url: URL, directory: Bool, authorized: Bool) {
        guard try !authorize(source).directory else { throw ReaderError("链接来源必须是已授权的文件") }
        let entry = try identify(target)
        guard entry.directory || DocumentData.kind(of: entry.url) != "other" else { throw ReaderError("不支持此链接目标") }
        return (entry.url, entry.directory, isAuthorized(entry.url))
    }
}
