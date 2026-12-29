import Foundation
import NacreDomain

/// Keeps the last usable snapshot while a newer scan is in progress.
@MainActor
package final class LibraryCoordinator {
    private let store: any LibraryRepository
    private let scanner: any DirectoryScanning
    private let previews: any DocumentPreviewProviding
    package var query = LibraryQuery()
    private var listings: [String: WorkspaceListing] = [:]
    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0
    private var scanErrors: [String] = []
    package private(set) var scanning = false
    private var updatingDirectories = false
    private var incrementalChange: (() -> Void)?
    private var pendingDirectories = Set<String>()
    private var index = LibraryIndex()

    package var artifactRoots: [String] { store.roots }
    package var artifactRecords: [String: ReadingRecord] { store.state.records ?? [:] }

    package var artifacts: [LibraryDocument] {
        let records = store.state.records
        return index.documents.compactMap { entry in
            guard ["markdown", "html", "pdf", "json"].contains(entry.kind),
                  store.roots.contains(where: { LibraryQuery.isInside(entry.item.path, $0) }) else { return nil }
            var document = entry
            document.record = records?[entry.item.path]
            return document
        }
    }

    package init(store: any LibraryRepository, scanner: any DirectoryScanning, previews: any DocumentPreviewProviding) {
        self.store = store
        self.scanner = scanner
        self.previews = previews
    }

    deinit { scanTask?.cancel() }

    package func quickOpen(headings: [DocumentHeading]) -> QuickOpenIndex {
        QuickOpenIndex(documents: index.documents, state: store.state, headings: headings)
    }

    package func result() -> LibraryResult {
        query.result(in: index, state: store.state, scanning: scanning, notice: scanErrors.first)
    }

    package func children(in path: String, showHidden: Bool) async throws -> [WorkspaceEntry] {
        try await scanner.sidebarEntries(in: path, showHidden: showHidden)
    }

    package func preview(for document: LibraryDocument, gallery: Bool = false) async -> String {
        (try? await previews.previewText(document.item.path, gallery: gallery)) ?? ""
    }

    /// Serialize event batches behind the initial scan. Unchanged branches keep their cached children.
    package func refresh(directories: Set<String>, onChange: @escaping () -> Void) {
        incrementalChange = onChange
        pendingDirectories.formUnion(directories)
        guard !scanning, !updatingDirectories, !pendingDirectories.isEmpty else { return }
        let batch = pendingDirectories.sorted { $0.count < $1.count }
        pendingDirectories.removeAll()
        let generation = scanGeneration
        let hidden = store.state.showHidden
        let roots = store.roots
        updatingDirectories = true
        scanTask = Task { [weak self, scanner, listings] in
            var updated = listings
            var changed = false
            do {
                for directory in batch {
                    try Task.checkCancellation()
                    let owners = roots.filter { LibraryQuery.isInside(directory, $0) }
                    guard !owners.isEmpty else { continue }
                    var fresh: WorkspaceListing?
                    for root in owners {
                        guard let listing = updated[root], let old = listing.children(at: directory, root: root) else { continue }
                        if fresh == nil {
                            fresh = try await scanner.workspaceDirectory(directory, query: "", showAll: hidden, recursive: false, limit: 30_000)
                        }
                        guard let fresh, fresh.notice == nil else { throw RefreshFallback.incomplete }
                        let folders = Dictionary(uniqueKeysWithValues: old.filter(\.isDirectory).map { ($0.path, $0) })
                        var rows = fresh.entries
                        var added = 0
                        for i in rows.indices where rows[i].isDirectory {
                            if let prior = folders[rows[i].path] {
                                rows[i].children = prior.children
                            } else {
                                let budget = 30_000 - updated.values.reduce(added, { $0 + $1.visited })
                                guard budget > 0 else { throw RefreshFallback.incomplete }
                                let subtree = try await scanner.workspaceDirectory(rows[i].path, query: "", showAll: hidden, recursive: true, limit: budget)
                                let depth = rows[i].path.split(separator: "/").count - root.split(separator: "/").count
                                guard subtree.notice == nil, subtree.withinDepth(32 - depth) else { throw RefreshFallback.incomplete }
                                rows[i].children = subtree.entries
                                added += subtree.visited
                            }
                        }
                        guard rows != old else { continue }
                        if listing.notice != nil { throw RefreshFallback.incomplete }
                        let delta = rows.count - old.count + added
                        if updated.values.reduce(0, { $0 + $1.visited }) + delta >= 30_000 { throw RefreshFallback.incomplete }
                        updated[root] = listing.replacing(directory, root: root, with: rows, delta: delta)
                        changed = true
                    }
                }
            } catch {
                guard let self, !Task.isCancelled, generation == scanGeneration else { return }
                self.refresh(onChange: onChange)
                return
            }
            guard let self, !Task.isCancelled, generation == scanGeneration else { return }
            updatingDirectories = false
            if changed {
                self.listings = updated
                index = LibraryIndex(roots: roots, listings: updated)
            }
            // A replacement may preserve every visible directory attribute.
            onChange()
            if !pendingDirectories.isEmpty { refresh(directories: [], onChange: onChange) }
        }
    }

    package func refresh(onChange: @escaping () -> Void) {
        updatingDirectories = false
        incrementalChange = nil
        pendingDirectories.removeAll()
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        let paths = store.roots
        let hidden = store.state.showHidden
        scanning = !paths.isEmpty
        scanErrors = []
        listings = listings.filter { paths.contains($0.key) }
        index = LibraryIndex(roots: store.roots, listings: listings)
        onChange()
        scanTask = Task { [weak self, scanner] in
            var collected: [String: WorkspaceListing] = [:]
            var errors: [String] = []
            var remaining = 30_000
            for path in paths {
                do {
                    try Task.checkCancellation()
                    guard remaining > 0 else { errors.append(String(localized: "The library reached its scan limit.")); break }
                    let listing = try await scanner.workspaceDirectory(path, query: "", showAll: hidden, recursive: true, limit: remaining)
                    collected[path] = listing
                    remaining -= listing.visited
                    if let notice = listing.notice { errors.append(notice) }
                } catch is CancellationError { return }
                catch { errors.append("\(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)") }
            }
            guard let self, !Task.isCancelled, scanGeneration == generation else { return }
            scanning = false
            listings = collected
            scanErrors = errors
            index = LibraryIndex(roots: store.roots, listings: listings)
            onChange()
            if !pendingDirectories.isEmpty { refresh(directories: [], onChange: incrementalChange ?? onChange) }
        }
    }
}

private enum RefreshFallback: Error { case incomplete }

private extension WorkspaceListing {
    func withinDepth(_ remaining: Int) -> Bool {
        func fits(_ entries: [WorkspaceEntry], _ depth: Int) -> Bool {
            depth >= 0 && entries.allSatisfy { !$0.isDirectory || fits($0.children ?? [], depth - 1) }
        }
        return fits(entries, remaining)
    }

    func children(at path: String, root: String) -> [WorkspaceEntry]? {
        var rows = entries
        var current = root
        while current != path {
            guard let folder = rows.first(where: { $0.isDirectory && LibraryQuery.isInside(path, $0.path) }),
                  let children = folder.children else { return nil }
            current = folder.path
            rows = children
        }
        return rows
    }

    func replacing(_ path: String, root: String, with replacement: [WorkspaceEntry], delta: Int) -> WorkspaceListing {
        func patch(_ rows: [WorkspaceEntry], at parent: String) -> [WorkspaceEntry] {
            if path == parent { return replacement }
            var result = rows
            if let i = rows.firstIndex(where: { $0.isDirectory && LibraryQuery.isInside(path, $0.path) }) {
                result[i].children = patch(rows[i].children ?? [], at: rows[i].path)
            }
            return result
        }
        return WorkspaceListing(entries: patch(entries, at: root), notice: notice, visited: visited + delta)
    }
}
