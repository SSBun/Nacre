import Foundation

struct WorkspaceEntry: Sendable {
    let name: String
    let path: String
    let isDirectory: Bool
    let fileKind: String
    let modified: Date?
    var children: [WorkspaceEntry]?
}

struct WorkspaceListing: Sendable {
    let entries: [WorkspaceEntry]
    let notice: String?
    let visited: Int
}

struct ReadingBookmark: Codable, Hashable {
    let heading: String?
    let page: Int?
    let label: String
}

struct LibraryItem: Codable, Hashable {
    let kind: String
    let path: String
    var bookmark: ReadingBookmark?

    init(path: String, directory: Bool = false, bookmark: ReadingBookmark? = nil) {
        kind = directory ? "directory" : "file"
        self.path = path
        self.bookmark = bookmark
    }

    var isDirectory: Bool { kind == "directory" }
    var url: URL { URL(fileURLWithPath: path) }
    var title: String {
        let name = url.lastPathComponent
        let title = name.isEmpty ? path : name
        guard let bookmark else { return title }
        return "\(title) · \(bookmark.label)"
    }

    var isValid: Bool {
        path.hasPrefix("/") && !path.contains("\0") && (isDirectory || (kind == "file" && FileAccess.kind(url) != "other"))
    }
}

struct PDFPosition: Codable, Equatable {
    var page: Int
    var mode: String
    var zoom: String
}

struct ReadingPosition: Codable, Equatable {
    var scrollTop: Double = 0
    var pdf: PDFPosition?
}

struct ReadingTab: Codable, Identifiable {
    var id = UUID()
    var item: LibraryItem?
    var root: String?
    var scrollTop: Double = 0
    var pdf: PDFPosition?

    var position: ReadingPosition { ReadingPosition(scrollTop: scrollTop, pdf: pdf) }
}

struct ReaderPreferences: Codable, Equatable {
    var font = "theme"
    var fontSize: Double = 18
    var lineHeight: Double = 1.78
    var readingWidth = "fixed"
    var restoreSession = true
    var appearance = "system"
    var reduceTransparency = false

    mutating func normalize() {
        if !font.hasPrefix("installed:") && !["theme", "system", "serif"].contains(font) { font = "theme" }
        fontSize = fontSize.isFinite ? min(max(fontSize, 14), 28) : 18
        lineHeight = lineHeight.isFinite ? min(max(lineHeight, 1.4), 2.4) : 1.78
        if readingWidth != "full" { readingWidth = "fixed" }
        if !["light", "dark"].contains(appearance) { appearance = "system" }
    }
}

struct LegacyLibrary: Decodable {
    let favorites: [LibraryItem]?
    let recents: [LibraryItem]?
    let tabs: [LegacyTab]?
    let activeIndex: Int?
    let preferences: ReaderPreferences?
}

struct LegacyTab: Decodable {
    let item: LibraryItem?
    let root: String?
    let scrollTop: Double?
    let pdf: PDFPosition?
}

@MainActor
final class LibraryStore {
    struct State: Codable {
        var favorites: [LibraryItem] = []
        var recents: [LibraryItem] = []
        var tabs: [ReadingTab] = []
        var activeIndex: Int?
        var preferences = ReaderPreferences()
        var migrated = false
        var gallery = true
        var showHidden = false
        var groupByDate = true
        var sort = DocumentSort.modified
    }

    private let defaults: UserDefaults
    private let stateKey = "nacre-appkit-library-v1"
    private let rootsKey = "workspaceDirectories"
    private(set) var state: State
    private(set) var roots: [String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "nacre-appkit-library-v1"),
           let existing = try? JSONDecoder().decode(State.self, from: data) {
            state = existing
        } else {
            state = State()
        }
        state.preferences.normalize()
        let existing = defaults.data(forKey: "workspaceDirectories")
            .flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        var seen = Set<String>()
        roots = existing.filter { $0.hasPrefix("/") && !$0.contains("\0") && seen.insert($0).inserted }
    }

    func update(_ change: (inout State) -> Void) {
        var updated = state
        change(&updated)
        guard let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: stateKey)
        state = updated
    }

    func addRoot(_ path: String) {
        guard !roots.contains(path) else { return }
        saveRoots(roots + [path])
    }

    func removeRoot(_ path: String) {
        saveRoots(roots.filter { $0 != path })
    }

    private func saveRoots(_ paths: [String]) {
        guard let data = try? JSONEncoder().encode(paths) else { return }
        defaults.set(data, forKey: rootsKey)
        roots = paths
    }

    func migrate(_ legacy: LegacyLibrary) {
        guard !state.migrated else { return }
        func merged(_ current: [LibraryItem], _ old: [LibraryItem]?) -> [LibraryItem] {
            var seen = Set<LibraryItem>()
            return (current + (old ?? [])).filter { $0.isValid && seen.insert($0).inserted }
        }
        update { state in
            state.favorites = merged(state.favorites, legacy.favorites)
            state.recents = Array(merged(state.recents, legacy.recents).prefix(30))
            if let tabs = legacy.tabs, !tabs.isEmpty {
                let imported = tabs.map { old in
                    var tab = ReadingTab(item: old.item.flatMap { $0.isValid ? $0 : nil }, root: old.root)
                    tab.scrollTop = max(0, old.scrollTop ?? 0)
                    tab.pdf = old.pdf
                    return tab
                }
                if state.tabs.isEmpty {
                    state.tabs = imported
                    let index = legacy.activeIndex ?? 0
                    state.activeIndex = imported.indices.contains(index) ? index : 0
                } else {
                    let present = Set(state.tabs.compactMap(\.item))
                    state.tabs.append(contentsOf: imported.filter { $0.item.map { !present.contains($0) } == true })
                }
            }
            if let preferences = legacy.preferences, state.preferences == ReaderPreferences() {
                state.preferences = preferences
                state.preferences.normalize()
            }
            state.migrated = true
        }
    }

    func recordRecent(_ item: LibraryItem) {
        let entry = LibraryItem(path: item.path, directory: item.isDirectory)
        update { state in
            state.recents = Array(([entry] + state.recents.filter { $0 != entry }).prefix(30))
        }
    }

    func toggleFavorite(_ item: LibraryItem) {
        update { state in
            if let index = state.favorites.firstIndex(of: item) { state.favorites.remove(at: index) }
            else { state.favorites.insert(item, at: 0) }
        }
    }
}

enum DocumentSort: String, CaseIterable, Codable {
    case modified, name, kind
}

struct LibraryDocument: Hashable {
    let item: LibraryItem
    var modified: Date?

    var kind: String { item.isDirectory ? "folder" : FileAccess.kind(item.url) }
    var directoryName: String { item.url.deletingLastPathComponent().lastPathComponent }
    var shortType: String { item.isDirectory ? String(localized: "Folder") : item.url.pathExtension.uppercased() }
}
