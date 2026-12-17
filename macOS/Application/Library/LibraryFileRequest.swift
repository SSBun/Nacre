import Foundation
import NacreDomain

package struct TrackedLibraryItems: Sendable {
    package var bookmarks: [String: Data] = [:]
    package var changes: [LibraryRelocation] = []
    package init() {}
}

package enum LibraryFileAction: Sendable {
    case newFolder, newMarkdown, copy, move, trash
}

/// One explicit user operation. Creation uses the selected folder as its source.
package struct LibraryFileRequest: Sendable {
    package let action: LibraryFileAction
    package let source: URL
    package let directory: Bool
    package let destination: URL?
    package var relocates: Bool { action == .move || action == .trash }

    package init(_ action: LibraryFileAction, item: LibraryItem, parent: URL? = nil, name: String? = nil) throws {
        self.action = action
        source = item.url
        directory = item.isDirectory
        if action == .trash { destination = nil; return }
        guard let parent, let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw ReaderError(localized: "Enter a valid file or folder name.")
        }
        let target = parent.appendingPathComponent(name)
        if (action == .move || action == .copy), LibraryQuery.isInside(target.path, item.path) {
            throw ReaderError(localized: "Choose a different destination outside the source folder.")
        }
        destination = target
    }
}

/// Maps both an exact path and any descendants, preserving bookmark and tab identity.
package struct LibraryRelocation: Sendable {
    package let source: String
    package let destination: String?
    package init(source: String, destination: String?) {
        self.source = source
        self.destination = destination
    }

    package func includes(_ path: String) -> Bool { LibraryQuery.isInside(path, source) }
    package func path(_ old: String) -> String? {
        guard includes(old) else { return old }
        return destination.map { $0 + old.dropFirst(source.count) }
    }
    package func item(_ old: LibraryItem) -> LibraryItem? {
        path(old.path).map { LibraryItem(path: $0, directory: old.isDirectory, bookmark: old.bookmark) }
    }
    private func remap<T>(_ values: [String: T]) -> [String: T] {
        var result = values.filter { !includes($0.key) }
        for (key, value) in values where includes(key) {
            if let new = path(key) { result[new] = value }
        }
        return result
    }
    package func apply(to state: inout LibraryState) {
        state.favorites = state.favorites.compactMap(item)
        state.recents = state.recents.compactMap(item)
        state.records = state.records.map(remap)
        state.organizationBookmarks = state.organizationBookmarks?.filter { !includes($0.key) }
        var organization = state.organization
        organization.pins = organization.pins.compactMap(item)
        organization.later = organization.later.compactMap(item)
        organization.colors = remap(organization.colors)
        organization.tags = organization.tags.map { original in
            var tag = original
            tag.paths = Set(tag.paths.compactMap(path))
            return tag
        }
        state.organization = organization
    }
}
