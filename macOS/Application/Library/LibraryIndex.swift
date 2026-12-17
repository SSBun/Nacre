import Foundation
import NacreDomain

/// A snapshot of the latest listings in library root order.
struct LibraryIndex {
    private(set) var documents: [LibraryDocument] = []
    private(set) var folderDocuments: [String: [LibraryDocument]] = [:]
    private var sizes: [String: Int] = [:]
    private var dates: [String: Date] = [:]

    init(roots: [String] = [], listings: [String: WorkspaceListing] = [:]) {
        var seen = Set<String>()
        func add(_ values: [WorkspaceEntry], in parent: String) {
            var documents: [LibraryDocument] = []
            for entry in values {
                if let date = entry.modified { dates[entry.path] = date }
                if entry.isDirectory {
                    add(entry.children ?? [], in: entry.path)
                } else if entry.fileKind != "other" {
                    sizes[entry.path] = entry.byteCount
                    let document = LibraryDocument(item: LibraryItem(path: entry.path), modified: entry.modified, byteCount: entry.byteCount)
                    documents.append(document)
                    if seen.insert(entry.path).inserted { self.documents.append(document) }
                }
            }
            folderDocuments[parent] = documents
        }
        for root in roots {
            guard let listing = listings[root] else { continue }
            add(listing.entries, in: root)
        }
    }

    func document(for item: LibraryItem) -> LibraryDocument {
        LibraryDocument(item: item, modified: dates[item.path], byteCount: sizes[item.path])
    }
}
