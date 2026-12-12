import SwiftUI

struct WorkspaceEntry: Identifiable, Sendable {
    let name: String
    let path: String
    let isDirectory: Bool
    let fileKind: String
    var children: [WorkspaceEntry]?

    var id: String { path }
}

struct WorkspaceListing: Sendable {
    let entries: [WorkspaceEntry]
    let notice: String?
}

struct WorkspaceSelection: Hashable, Sendable {
    let root: String
    let path: String
}

private struct ReadingSelectionKey: EnvironmentKey {
    static let defaultValue: WorkspaceSelection? = nil
}

private struct ReadingSelectionActionKey: EnvironmentKey {
    static let defaultValue: ((WorkspaceSelection) -> Void)? = nil
}

private struct ReadingDepthKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var readingDepth: Int {
        get { self[ReadingDepthKey.self] }
        set { self[ReadingDepthKey.self] = newValue }
    }

    var readingSelect: ((WorkspaceSelection) -> Void)? {
        get { self[ReadingSelectionActionKey.self] }
        set { self[ReadingSelectionActionKey.self] = newValue }
    }

    var readingSelection: WorkspaceSelection? {
        get { self[ReadingSelectionKey.self] }
        set { self[ReadingSelectionKey.self] = newValue }
    }
}

struct ReadingLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.font(.system(size: ReadingStyle.iconGlyphSize)).frame(width: ReadingStyle.iconSize)
            configuration.title
        }
    }
}

struct WorkspaceFilter: Equatable {
    let query: String
    let showAll: Bool
    let revision: Int
}

private struct WorkspaceLoad: Equatable {
    let filter: WorkspaceFilter
    let expanded: Bool
    let retry: Int
}

@MainActor
private final class WorkspaceFolderModel: ObservableObject {
    @Published var listing: WorkspaceListing?
    @Published var error: String?

    func load(reader: ReaderBridge, directory: String, root: String, filter: WorkspaceFilter) async {
        listing = nil
        error = nil
        do {
            if !filter.query.isEmpty {
                try await Task.sleep(for: .milliseconds(250))
            }
            let result = try await reader.workspaceEntries(
                directory, query: filter.query, showAll: filter.showAll,
                requestAccess: directory == root
            )
            guard !Task.isCancelled else { return }
            listing = result
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

struct WorkspaceRootRow: View {
    @ObservedObject var reader: ReaderBridge
    let root: String
    let filter: WorkspaceFilter
    @Binding var expanded: Set<String>
    @Binding var isExpanded: Bool
    let refresh: () -> Void
    let remove: (() -> Void)?
    @StateObject private var model = WorkspaceFolderModel()
    @State private var retry = 0

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            WorkspaceFolderContent(
                reader: reader, root: root, filter: filter, expanded: $expanded,
                entries: model.listing?.entries, notice: model.listing?.notice,
                error: model.error, retry: { retry += 1 }
            )
        } label: {
            Label {
                Text(URL(fileURLWithPath: root).lastPathComponent.isEmpty ? root : URL(fileURLWithPath: root).lastPathComponent)
                    .fontWeight(.medium)
                    .lineLimit(1)
            } icon: {
                Image(systemName: "folder").foregroundStyle(.secondary)
            }
            .help(root)
            .contextMenu {
                Button("Refresh", action: refresh)
                if let remove { Button("Remove from Reading Space", action: remove) }
            }
        }
        .disclosureGroupStyle(ReadingFolderStyle())
        .task(id: WorkspaceLoad(filter: filter, expanded: isExpanded, retry: retry)) {
            guard isExpanded else { return }
            await model.load(reader: reader, directory: root, root: root, filter: filter)
        }
    }
}

private struct WorkspaceFolderContent: View {
    @ObservedObject var reader: ReaderBridge
    let root: String
    let filter: WorkspaceFilter
    @Binding var expanded: Set<String>
    let entries: [WorkspaceEntry]?
    var notice: String?
    var error: String?
    let retry: () -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if let entries {
                if entries.isEmpty {
                    Text(filter.query.isEmpty ? "No readable documents" : "No matching documents")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
                ForEach(entries) { entry in
                    if entry.isDirectory {
                        WorkspaceDirectoryRow(
                            reader: reader, entry: entry, root: root,
                            filter: filter, expanded: $expanded
                        )
                    } else {
                        WorkspaceDocumentRow(reader: reader, entry: entry, root: root)
                    }
                }
                if let notice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
            } else if let error {
                VStack(alignment: .leading, spacing: 6) {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Retry", action: retry)
                }
                .selectionDisabled()
            } else {
                ProgressView().controlSize(.small).selectionDisabled()
            }
        }
    }
}

private struct WorkspaceDirectoryRow: View {
    @ObservedObject var reader: ReaderBridge
    let entry: WorkspaceEntry
    let root: String
    let filter: WorkspaceFilter
    @Binding var expanded: Set<String>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = WorkspaceFolderModel()
    @State private var retry = 0

    private var isExpanded: Binding<Bool> {
        Binding {
            !filter.query.isEmpty || expanded.contains(entry.path)
        } set: { value in
            guard filter.query.isEmpty else { return }
            withAnimation(ReadingStyle.animation(reduced: reduceMotion)) {
                if value { expanded.insert(entry.path) }
                else { expanded.remove(entry.path) }
            }
        }
    }

    var body: some View {
        DisclosureGroup(isExpanded: isExpanded) {
            WorkspaceFolderContent(
                reader: reader, root: root, filter: filter, expanded: $expanded,
                entries: entry.children ?? model.listing?.entries,
                notice: model.listing?.notice, error: model.error,
                retry: { retry += 1 }
            )
        } label: {
            Label(entry.name, systemImage: "folder")
                .lineLimit(1)
                .help(entry.path)
        }
        .disclosureGroupStyle(ReadingFolderStyle())
        .task(id: WorkspaceLoad(filter: filter, expanded: isExpanded.wrappedValue, retry: retry)) {
            guard isExpanded.wrappedValue, entry.children == nil else { return }
            await model.load(reader: reader, directory: entry.path, root: root, filter: filter)
        }
    }
}

struct WorkspaceFileMenu: View {
    @ObservedObject var reader: ReaderBridge
    let path: String
    var root: String?
    var supported = true

    private var favorite: Bool { reader.sidebarFavorites.contains { $0.path == path } }

    var body: some View {
        if supported {
            Button("Open in New Tab") {
                reader.send("openFileNewTab", value: ["path": path, "root": root ?? ""])
            }
            Divider()
            Button(favorite ? "Remove from Favorites" : "Add to Favorites") {
                reader.send("favoriteFile", value: path)
            }
            Divider()
        }
        Button("Copy Absolute Path") { reader.performFileAction("copy_file_path", path: path) }
        Button("Copy File Name") { reader.performFileAction("copy_file_name", path: path) }
        Button("Show in Finder") { reader.performFileAction("reveal_file", path: path) }
    }
}

private struct WorkspaceDocumentRow: View {
    @ObservedObject var reader: ReaderBridge
    let entry: WorkspaceEntry
    let root: String
    @Environment(\.readingSelection) private var selection
    @Environment(\.readingSelect) private var select
    @Environment(\.readingDepth) private var depth

    private var supported: Bool { entry.fileKind != "other" }
    private var selected: Bool { selection == WorkspaceSelection(root: root, path: entry.path) }
    private var favorite: Bool { reader.sidebarFavorites.contains { $0.path == entry.path } }

    var body: some View {
        Button {
            select?(WorkspaceSelection(root: root, path: entry.path))
        } label: {
            HStack(spacing: 10) {
                Label(entry.name, systemImage: symbol)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 20)
            }
            .padding(.leading, CGFloat(depth) * ReadingStyle.indent)
        }
        .buttonStyle(ReadingNavigationStyle(selected: selected))
        .disabled(!supported)
        .overlay(alignment: .trailing) {
            if supported {
                Button(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "star.fill" : "star") {
                    reader.send("favoriteFile", value: entry.path)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(selected ? ReadingStyle.selectionText : favorite ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: ReadingStyle.rowHeight)
                .padding(.trailing, 6)
                .help(favorite ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .opacity(supported ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(entry.path)
        .contextMenu {
            WorkspaceFileMenu(reader: reader, path: entry.path, root: root, supported: supported)
        }
    }

    private var symbol: String {
        switch entry.fileKind {
        case "pdf": return selected ? "doc.richtext.fill" : "doc.richtext"
        case "image": return selected ? "photo.fill" : "photo"
        case "json": return "curlybraces"
        case "html": return "globe"
        default: return selected ? "doc.text.fill" : "doc.text"
        }
    }
}
