import Foundation
import NacreDomain

package enum LibraryDestination: Equatable {
    case whiteboards, artifacts(Int)
    case tag(UUID), untagged
    case all, favorites, later, recent, folder(String), file(String), heading, status
}

package struct LibrarySection {
    package let title: String
    package let documents: [LibraryDocument]
}

/// A single result for both gallery and list presentation.
package struct LibraryResult {
    package let title: String
    package let sections: [LibrarySection]
    package let query: String
    package let busy: Bool
    package let notice: String?
}

package struct LibraryQuery {
    package var location: LibraryDestination = .all
    package var text = ""

    func result(in index: LibraryIndex, state: LibraryState, scanning: Bool, notice: String?) -> LibraryResult {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        let documents: [LibraryDocument]
        switch location {
        case .tag(let id):
            let tag = state.organization.tags.first { $0.id == id }
            title = tag?.name ?? String(localized: "Tags")
            documents = (tag?.paths ?? []).sorted().map { index.document(for: LibraryItem(path: $0)) }
        case .artifacts, .all, .heading, .file, .status, .untagged, .whiteboards:
            title = location == .whiteboards ? "Excalidraw" :
                (location == .untagged ? String(localized: "Untagged") : String(localized: "All Documents"))
            let indexed = Set(index.documents.map(\.item))
            let direct = (state.recents + state.favorites).filter { !$0.isDirectory && $0.bookmark == nil && !indexed.contains($0) }
            var seen = Set<LibraryItem>()
            let all = index.documents + direct.filter { seen.insert($0).inserted }.map(index.document)
            if location == .whiteboards {
                documents = all.filter { $0.kind == "excalidraw" }
            } else if location == .untagged {
                let tagged = Set(state.organization.tags.flatMap(\.paths))
                documents = all.filter { !tagged.contains($0.item.path) }
            } else { documents = all }
        case .favorites:
            title = String(localized: "Favorites")
            documents = state.favorites.map(index.document)
        case .later:
            title = String(localized: "Read Later")
            documents = state.organization.later.map(index.document)
        case .recent:
            title = String(localized: "Recent Reading")
            documents = state.recents.map(index.document)
        case .folder(let path):
            let name = URL(fileURLWithPath: path).lastPathComponent
            title = name.isEmpty ? path : name
            if query.isEmpty { documents = index.folderDocuments[path] ?? [] }
            else { documents = index.documents.filter { Self.isInside($0.item.path, path) } }
        }
        let filtered = documents.filter { query.isEmpty || $0.item.title.localizedStandardContains(query) }.map { document in
            var row = document
            row.record = state.records?[document.item.path]
            return row
        }
        let grouped = sections(filtered, state: state)
        let browsingFolders = location != .favorites && location != .recent
        return LibraryResult(title: title, sections: grouped, query: query,
                             busy: scanning && browsingFolders, notice: browsingFolders ? notice : nil)
    }

    private func sections(_ documents: [LibraryDocument], state: LibraryState) -> [LibrarySection] {
        guard !documents.isEmpty else { return [] }
        if location == .recent { return [LibrarySection(title: "", documents: documents)] }
        let sort = state.activeSort
        let ordered = documents.sorted { left, right in
            if sort == .modified, left.modified != right.modified { return (left.modified ?? .distantPast) > (right.modified ?? .distantPast) }
            if sort == .kind, left.kind != right.kind { return left.kind < right.kind }
            let compare = left.item.title.localizedStandardCompare(right.item.title)
            return compare == .orderedSame ? left.item.path < right.item.path : compare == .orderedAscending
        }
        guard sort == .modified, state.activeDateGroups else { return [LibrarySection(title: "", documents: ordered)] }
        let now = Date()
        let calendar = Calendar.current
        func title(_ date: Date?) -> String {
            guard let date else { return String(localized: "Undated") }
            if calendar.isDateInToday(date) { return String(localized: "Today") }
            if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
            if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.month(.wide)) }
            return date.formatted(.dateTime.year())
        }
        var groups: [String: [LibraryDocument]] = [:]
        var sequence: [String] = []
        for item in ordered {
            let key = title(item.modified)
            if groups[key] == nil { sequence.append(key) }
            groups[key, default: []].append(item)
        }
        return sequence.map { LibrarySection(title: $0, documents: groups[$0] ?? []) }
    }

    package static func isInside(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? root : root + "/")
    }
}
