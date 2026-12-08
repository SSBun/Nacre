import SwiftUI

enum ReaderPanel: String, Identifiable {
    case library, folderSearch, backlinks
    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "快捷打开"
        case .folderSearch: return "搜索当前文件夹"
        case .backlinks: return "反向链接"
        }
    }
}

struct ReaderPanelView: View {
    let panel: ReaderPanel
    @ObservedObject var reader: ReaderBridge
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var submitted = ""
    @State private var result: SearchResponse?
    @State private var running = false
    @State private var searchID = 0
    @State private var selection: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading) {
            Text(panel.title).font(.headline)
            if panel != .backlinks {
                TextField(panel == .library ? "搜索收藏、书签与最近打开" : "搜索 Markdown 文件名和正文", text: $query)
                    .focused($searchFocused)
                    .onSubmit {
                        if panel == .library {
                            if let item = selection ?? libraryRows.first?.id { openLibrary(item) }
                        } else { searchID += 1 }
                    }
            }
            if panel == .library {
                List(selection: $selection) {
                    ForEach(["阅读书签", "收藏", "最近打开"], id: \.self) { section in
                        let items = libraryRows.filter { $0.section == section }
                        if !items.isEmpty {
                            Section(section) {
                                ForEach(items) { item in
                                    VStack(alignment: .leading) {
                                        Text(item.title)
                                        Text(item.path).foregroundStyle(.secondary).font(.caption).lineLimit(1)
                                    }
                                    .tag(item.id)
                                }
                            }
                        }
                    }
                }
            } else {
                if running { ProgressView().controlSize(.small) }
                if let result { Text(result.summary).foregroundStyle(.secondary) }
                List(selection: $selection) {
                    ForEach(result?.rows ?? []) { item in
                        VStack(alignment: .leading) {
                            Text(item.title)
                            if !item.detail.isEmpty { Text(item.detail).foregroundStyle(.secondary).font(.caption) }
                        }
                        .tag(String(item.id))
                    }
                }
                .task(id: searchID) {
                    if panel == .backlinks || searchID > 0 { await search() }
                }
            }
            HStack {
                Spacer()
                Button("关闭", role: .cancel) { dismiss() }
                if panel == .folderSearch {
                    Button("搜索") { searchID += 1 }.disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button("打开", action: openSelection).disabled(selection == nil)
            }
        }
        .padding()
        .frame(width: 540, height: 400)
        .onAppear { searchFocused = panel != .backlinks }
    }

    private var libraryRows: [LibraryRow] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        return reader.library.filter { item in
            terms.allSatisfy { term in item.title.localizedStandardContains(String(term)) || item.path.localizedStandardContains(String(term)) }
        }
    }

    private func search() async {
        running = true
        result = nil
        selection = nil
        let request = query
        do {
            let response = try await reader.search(backlinks: panel == .backlinks, query: request)
            guard !Task.isCancelled else { return }
            result = response
            submitted = request
        } catch {
            guard !Task.isCancelled else { return }
            result = SearchResponse(summary: error.localizedDescription, rows: [])
        }
        running = false
    }

    private func openLibrary(_ id: String) {
        reader.send("libraryItem", value: id)
        dismiss()
    }

    private func openSelection() {
        guard let selection else { return }
        if panel == .library {
            openLibrary(selection)
        } else if let id = Int(selection) {
            reader.send("openSearchResult", value: ["id": id, "query": submitted])
            dismiss()
        }
    }
}
