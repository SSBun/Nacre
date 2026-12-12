import SwiftUI
import UniformTypeIdentifiers

struct ReaderNewTab: View {
    @ObservedObject var reader: ReaderBridge
    @State private var query = ""
    @State private var dropTargeted = false
    @FocusState private var searchFocused: Bool

    private var results: [LibraryRow] {
        let favorites = reader.sidebarFavorites
        let favoriteIDs = Set(favorites.map(\.id))
        let files = favorites + reader.sidebarRecents.filter { !favoriteIDs.contains($0.id) }
        let terms = query.split(whereSeparator: \.isWhitespace)
        if terms.isEmpty { return Array(files.prefix(2)) }
        return files.filter { item in
            let filename = URL(fileURLWithPath: item.path).lastPathComponent
            return terms.allSatisfy { filename.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quick Open").font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField("Search by filename", text: $query)
                            .textFieldStyle(.plain)
                            .accessibilityLabel("Search by filename")
                            .focused($searchFocused)
                            .onSubmit {
                                if let first = results.first { open(first) }
                            }
                    }
                    .padding(9)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(searchFocused ? Color.accentColor : Color.secondary.opacity(0.24))
                            .allowsHitTesting(false)
                    }

                    let matches = results
                    if matches.isEmpty {
                        let status: LocalizedStringKey = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Favorites and recent files will appear here."
                            : "No matching files"
                        Text(status)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(matches) { item in
                                resultButton(item)
                            }
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { openButtons }
                        VStack(alignment: .leading, spacing: 8) { openButtons }
                    }

                    Label("Drop a file or folder to open it", systemImage: "arrow.down.to.line")
                        .font(.callout)
                        .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !reader.directoryNotice.isEmpty {
                        Label(reader.directoryNotice, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(.background)
        .contentShape(Rectangle())
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: acceptDrop)
        .onAppear { searchFocused = true }
    }

    @ViewBuilder
    private var openButtons: some View {
        Button {
            reader.send("open")
        } label: {
            HStack(spacing: 6) {
                Text("Open File")
                Text(verbatim: "⌘O").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .fixedSize()
        }
        Button {
            reader.send("openFolder")
        } label: {
            HStack(spacing: 6) {
                Text("Open Folder")
                Text(verbatim: "⇧⌘O").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .fixedSize()
        }
    }

    private func resultButton(_ item: LibraryRow) -> some View {
        let url = URL(fileURLWithPath: item.path)
        return Button {
            open(item)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.text").foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: url.lastPathComponent).fontWeight(.medium)
                    Text(verbatim: url.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.path)
    }

    private func open(_ item: LibraryRow) {
        reader.send("libraryItem", value: item.id)
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard providers.count == 1, let provider = providers.first else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
            Task { @MainActor in
                guard let data,
                      let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL,
                      url.host == nil || url.host == "localhost", url.path.hasPrefix("/") else {
                    reader.error = String(localized: "Could not open the dropped item. Drop a local file or folder from Finder.")
                    return
                }
                reader.receive([url])
            }
        }
        return true
    }
}
