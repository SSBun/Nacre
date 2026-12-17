import Foundation
import NacreDomain
import NacreApplication

@MainActor
package final class LibraryStore: LibraryRepository {
    package typealias State = LibraryState

    private let defaults: UserDefaults
    private let stateKey = "nacre-appkit-library-v1"
    private let rootsKey = "workspaceDirectories"
    package private(set) var state: State
    package private(set) var roots: [String]

    package init(defaults: UserDefaults = .standard) {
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

    package func update(_ change: (inout State) -> Void) {
        var updated = state
        change(&updated)
        guard let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: stateKey)
        state = updated
    }

    package func addRoot(_ path: String) {
        guard !roots.contains(path) else { return }
        saveRoots(roots + [path])
    }

    package func removeRoot(_ path: String) {
        saveRoots(roots.filter { $0 != path })
    }

    package func saveRoots(_ paths: [String]) {
        guard let data = try? JSONEncoder().encode(paths) else { return }
        defaults.set(data, forKey: rootsKey)
        roots = paths
    }

    package func migrate(_ legacy: LegacyLibrary) {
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

    package var readingPreferences: ReaderPreferences { state.preferences }

    package func saveSession(_ tabs: [ReadingTab], activeIndex: Int?) {
        update { state in
            state.tabs = tabs
            state.activeIndex = activeIndex
        }
    }

    package func recordRecent(_ item: LibraryItem) {
        let entry = LibraryItem(path: item.path, directory: item.isDirectory)
        update { state in
            state.recents = Array(([entry] + state.recents.filter { $0 != entry }).prefix(30))
        }
    }

    package func toggleFavorite(_ item: LibraryItem) {
        update { state in
            if let index = state.favorites.firstIndex(of: item) { state.favorites.remove(at: index) }
            else { state.favorites.insert(item, at: 0) }
        }
    }
}
