import SwiftUI

private struct SidebarLibrarySelection: Equatable {
    let id: String
    let path: String
    let favorite: Bool
}

struct WorkspaceSidebar: View {
    @ObservedObject var reader: ReaderBridge
    var toggleSidebar: () -> Void = {}
    @State private var foldersHovered = false
    @State private var favoritesHovered = false
    @ObservedObject var library: ReadingLibraryModel
    @AppStorage("sidebarShowAllFiles") private var showAll = false
    private var query: String {
        get { library.filenameQuery }
        nonmutating set { library.filenameQuery = newValue }
    }
    @State private var choosing = false
    @State private var favoritesCollapsed = false
    @State private var foldersCollapsed = false
    @State private var collapsedRoots: Set<String> = []
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedDocument: WorkspaceSelection?
    @State private var selectedLibraryRow: SidebarLibrarySelection?
    @State private var selectionRequest: UUID?
    @FocusState private var filterFocused: Bool

    private var savedRoots: [String] { library.savedRoots }

    private var roots: [String] { library.roots(for: reader) }

    private var filter: WorkspaceFilter {
        WorkspaceFilter(query: query.trimmingCharacters(in: .whitespacesAndNewlines), showAll: showAll, revision: library.revision)
    }

    private var favorites: [LibraryRow] {
        reader.sidebarFavorites.filter {
            filter.query.isEmpty || $0.title.localizedStandardContains(filter.query)
        }
    }

    private var selection: Binding<WorkspaceSelection?> {
        Binding {
            library.destination == nil && selectedLibraryRow == nil ? selectedDocument : nil
        } set: { value in
            guard let value else { return }
            selectedLibraryRow = nil
            selectedDocument = value
            library.destination = nil
            let request = UUID()
            let navigationRevision = reader.navigationRevision
            selectionRequest = request
            Task {
                do {
                    let path = try await reader.openWorkspaceFile(value.path, root: value.root)
                    guard selectionRequest == request, reader.navigationRevision == navigationRevision else { return }
                    selectionRequest = nil
                    selectedDocument = documentSelection(path, preferredRoot: value.root)
                } catch {
                    guard selectionRequest == request, reader.navigationRevision == navigationRevision else { return }
                    selectionRequest = nil
                    selectedDocument = documentSelection(reader.documentPath)
                    reader.error = error.localizedDescription
                }
            }
        }
    }

    private func documentSelection(_ path: String, preferredRoot: String? = nil) -> WorkspaceSelection? {
        guard !path.isEmpty else { return nil }
        if let preferredRoot, roots.contains(preferredRoot), contains(path, in: preferredRoot) {
            return WorkspaceSelection(root: preferredRoot, path: path)
        }
        guard let root = roots.filter({ contains(path, in: $0) }).max(by: { $0.count < $1.count }) else {
            return nil
        }
        return WorkspaceSelection(root: root, path: path)
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 46)
            header
            ScrollView {
                LazyVStack(spacing: 0) {
                    navigationButton(.allDocuments, symbol: "doc.on.doc")
                    if !reader.sidebarFavorites.isEmpty { favoriteSection }
                    folderHeader
                    if !foldersCollapsed || !filter.query.isEmpty {
                        folderList.transition(.opacity.combined(with: .offset(y: -6)))
                    }
                }
                .padding(.horizontal, ReadingStyle.inset)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            footer
        }
        .controlSize(.small)
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: favoritesCollapsed)
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: foldersCollapsed)
        .onChange(of: reader.documentPath, initial: true) { _, path in
            guard selectionRequest == nil else { return }
            if let selectedLibraryRow, selectedLibraryRow.path != path {
                self.selectedLibraryRow = nil
            }
            selectedDocument = documentSelection(path, preferredRoot: selectedDocument?.root)
        }
        .onChange(of: reader.navigationRevision) { _, _ in
            selectionRequest = nil
            selectedLibraryRow = nil
            selectedDocument = documentSelection(reader.documentPath, preferredRoot: selectedDocument?.root)
        }
        .onChange(of: library.destination) { _, destination in
            guard destination != nil else { return }
            selectionRequest = nil
            selectedLibraryRow = nil
        }
        .onChange(of: reader.sidebarFavorites.map(\.id)) { _, ids in
            if let selectedLibraryRow, selectedLibraryRow.favorite, !ids.contains(selectedLibraryRow.id) {
                self.selectedLibraryRow = nil
            }
        }
        .onChange(of: roots) { _, _ in
            guard selectionRequest == nil else { return }
            selectedDocument = documentSelection(reader.documentPath, preferredRoot: selectedDocument?.root)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter documents…", text: Binding(get: { query }, set: { query = $0 }))
                    .textFieldStyle(.plain)
                    .focused($filterFocused)
                    .accessibilityLabel("Filter documents by file name")
                if !query.isEmpty {
                    Button("Clear filter", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }
            }
            .font(.system(size: ReadingStyle.sidebarFont))
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: ReadingStyle.rowRadius))
        }
        .padding(.horizontal, 12)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .background {
            Button("Filter documents") { filterFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        }
    }

    private func navigationButton(_ destination: ReadingDestination, symbol: String) -> some View {
        Button {
            library.destination = destination
        } label: {
            HStack(spacing: 10) {
                Image(systemName: library.destination == destination ? symbol + ".fill" : symbol).font(.system(size: ReadingStyle.iconGlyphSize)).frame(width: ReadingStyle.iconSize)
                Text(destination.title)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(ReadingNavigationStyle(selected: library.destination == destination))
        .accessibilityAddTraits(library.destination == destination ? .isSelected : [])
    }

    private var favoriteSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    favoritesCollapsed.toggle()
                } label: {
                    HStack {
                        Text("FAVORITES")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(favoritesCollapsed ? 0 : 90))
                            .opacity(favoritesHovered ? 0.9 : 0)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 10, design: .monospaced))
            .tracking(0.9)
            .foregroundStyle(.secondary.opacity(0.7))
            .padding(.horizontal, 12)
            .padding(.top, 24)
            .padding(.bottom, 8)
            .onHover { favoritesHovered = $0 }
            if favoritesCollapsed {
                EmptyView()
            } else if favorites.isEmpty {
                Text(filter.query.isEmpty ? "Pin documents from their context menu." : "No matching favorites")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(favorites) { item in
                        libraryButton(item, favorite: true)
                    }
                }
            }
        }
        .padding(.bottom, 0)
    }

    private var folderHeader: some View {
        HStack {
            Button {
                foldersCollapsed.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text("FOLDERS").font(.system(size: 10, design: .monospaced)).tracking(0.9)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(foldersCollapsed ? 0 : 90))
                        .font(.system(size: 10, weight: .medium))
                        .opacity(foldersHovered ? 0.9 : 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            Menu {
                Button("Refresh Folders") { library.revision += 1 }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .opacity(foldersHovered ? 1 : 0)
            .allowsHitTesting(foldersHovered)
            .help("Folder options")
            Button("Add Folder…", systemImage: "plus", action: addWorkspace)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(choosing)
                .opacity(foldersHovered ? 1 : 0)
                .allowsHitTesting(foldersHovered)
                .help("Add a reading folder")
        }
        .padding(.horizontal, 12)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .foregroundStyle(.secondary.opacity(0.7))
        .onHover { foldersHovered = $0 }
    }

    private var folderList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if roots.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Keep your reading folders together.").foregroundStyle(.secondary)
                    Button("Add Folder…", action: addWorkspace).disabled(choosing)
                }
                .font(.callout)
                .selectionDisabled()
            }
            ForEach(roots, id: \.self) { root in
                WorkspaceRootRow(
                    reader: reader, root: root, filter: filter, expanded: $expanded,
                    isExpanded: rootExpanded(root), refresh: { library.revision += 1 },
                    remove: savedRoots.contains(root) ? { removeWorkspace(root) } : nil
                )
                .id(root)
            }
        }
        .animation(nil, value: library.destination)
        .font(.system(size: ReadingStyle.sidebarFont))
        .labelStyle(ReadingLabelStyle())
        .environment(\.readingSelect, { selection.wrappedValue = $0 })
        .environment(\.readingSelection, selection.wrappedValue)
        .accessibilityLabel("Reading folders")
    }

    private var footer: some View {
        Menu {
            Button("Add Folder…", action: addWorkspace).disabled(choosing)
            Button("Recent Reading") { library.destination = .recent }
            Button("Refresh Folders") { library.revision += 1 }
            Divider()
            Toggle("Show all files", isOn: $showAll)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "books.vertical").frame(width: ReadingStyle.iconSize)
                Text("Reading Space").font(.system(size: ReadingStyle.sidebarFont, weight: .medium))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: ReadingStyle.rowRadius))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 40)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: ReadingStyle.rowRadius))
        .overlay(alignment: .trailing) {
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(.trailing, 12)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .accessibilityLabel("Reading Space")
    }

    private func libraryButton(_ item: LibraryRow, favorite: Bool) -> some View {
        let row = SidebarLibrarySelection(id: item.id, path: item.path, favorite: favorite)
        let selected = selectedLibraryRow == row && library.destination == nil
        return Button {
            openLibraryItem(item, selection: row)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "doc.text").font(.system(size: ReadingStyle.iconGlyphSize)).frame(width: ReadingStyle.iconSize)
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if favorite {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ReadingNavigationStyle(selected: selected))
        .help(item.path)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            WorkspaceFileMenu(reader: reader, path: item.path)
        }
    }

    private func openLibraryItem(_ item: LibraryRow, selection: SidebarLibrarySelection) {
        library.destination = nil
        selectedLibraryRow = selection
        let request = UUID()
        let navigationRevision = reader.navigationRevision
        selectionRequest = request
        Task {
            do {
                let path = try await reader.openLibraryItem(item.id)
                guard selectionRequest == request, reader.navigationRevision == navigationRevision else { return }
                selectionRequest = nil
                selectedDocument = documentSelection(path)
                if path != item.path { selectedLibraryRow = nil }
            } catch {
                guard selectionRequest == request, reader.navigationRevision == navigationRevision else { return }
                selectionRequest = nil
                selectedLibraryRow = nil
                selectedDocument = documentSelection(reader.documentPath)
                reader.error = error.localizedDescription
            }
        }
    }

    private func rootExpanded(_ root: String) -> Binding<Bool> {
        Binding {
            !filter.query.isEmpty || !collapsedRoots.contains(root)
        } set: { value in
            guard filter.query.isEmpty else { return }
            withAnimation(ReadingStyle.animation(reduced: reduceMotion)) {
                if value { collapsedRoots.remove(root) }
                else { collapsedRoots.insert(root) }
            }
        }
    }

    private func contains(_ path: String, in root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? root : root + "/")
    }

    private func addWorkspace() {
        choosing = true
        Task {
            defer { choosing = false }
            do {
                guard let path = try await reader.chooseWorkspace(), !path.isEmpty else { return }
                if savedRoots.contains(path) { library.revision += 1 }
                else { try library.add(path) }
                collapsedRoots.remove(path)
                foldersCollapsed = false
            } catch {
                reader.error = error.localizedDescription
            }
        }
    }

    private func removeWorkspace(_ root: String) {
        do {
            try library.remove(root)
        } catch {
            reader.error = error.localizedDescription
        }
    }
}
