import SwiftUI

private struct ReadingLibraryRequest: Equatable {
    let roots: [String]
    let revision: Int
    let destination: ReadingDestination?
}

struct ReadingLibraryView: View {
    @ObservedObject var reader: ReaderBridge
    @ObservedObject var library: ReadingLibraryModel
    @State private var opening: String?
    @State private var openID: UUID?
    @State private var openNotice: String?

    private var destination: ReadingDestination { library.destination ?? .allDocuments }

    private var documents: [ReadingDocument] {
        if destination == .allDocuments { return library.documents }
        let roots = library.roots(for: reader)
        return reader.sidebarRecents.map { item in
            let root = roots.filter { item.path.hasPrefix($0 == "/" ? $0 : $0 + "/") }
                .max(by: { $0.count < $1.count })
                ?? URL(fileURLWithPath: item.path).deletingLastPathComponent().path
            return ReadingDocument(path: item.path, root: root, kind: FileAccess.kind(URL(fileURLWithPath: item.path)))
        }
    }

    private var matches: [ReadingDocument] {
        let terms = library.filenameQuery.split(whereSeparator: \.isWhitespace)
        return documents.filter { document in
            terms.allSatisfy { document.title.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let width = min(1320, max(0, geometry.size.width - 64))
            let count = min(5, max(1, Int((width + 18) / 238)))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if matches.isEmpty && !(destination == .allDocuments && library.loading) { emptyState }
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(0..<count, id: \.self) { column in
                            LazyVStack(spacing: 18) {
                                ForEach(columnDocuments(column, count: count)) { document in
                                    ReadingDocumentCard(reader: reader, document: document, opening: opening == document.path) {
                                        open(document)
                                    }
                                }
                            }
                            .frame(width: max(0, (width - CGFloat(count - 1) * 18) / CGFloat(count)))
                        }
                    }
                    if let openNotice { Text(openNotice).font(.callout).foregroundStyle(.secondary) }
                    if destination == .allDocuments {
                        ForEach(Array(library.notices.enumerated()), id: \.offset) { _, notice in
                            Text(notice).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, alignment: .leading)
                .padding(.top, 64)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task(id: ReadingLibraryRequest(roots: library.roots(for: reader), revision: library.revision, destination: library.destination)) {
            guard destination == .allDocuments else { return }
            await library.load(reader: reader, roots: library.roots(for: reader))
        }
        .onChange(of: destination) { _, _ in
            library.filenameQuery = ""
            openID = nil
            opening = nil
            openNotice = nil
        }
    }

    private func columnDocuments(_ column: Int, count: Int) -> [ReadingDocument] {
        matches.enumerated().compactMap { $0.offset % count == column ? $0.element : nil }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(destination.title).font(.custom("Helvetica Neue", size: 28)).tracking(-0.4)
                Text("\(matches.count) \(matches.count == 1 ? "ITEM" : "ITEMS")")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(0.9)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(matches.count) documents")
            }
            Spacer()
            if library.loading && destination == .allDocuments {
                ProgressView().controlSize(.small).accessibilityLabel("Loading documents")
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(library.filenameQuery.isEmpty ? "No documents yet" : "No matching documents").font(.headline)
            Text(library.filenameQuery.isEmpty ? "Add a reading folder from the sidebar, or open a file with ⌘O." : "Try a different file name.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(.vertical, 36)
    }

    private func open(_ document: ReadingDocument) {
        let request = UUID()
        let origin = destination
        openID = request
        opening = document.path
        openNotice = nil
        Task {
            do {
                let path = try await reader.openWorkspaceFile(document.path, root: document.root)
                guard openID == request, library.destination == origin else { return }
                opening = nil
                if path == document.path { library.destination = nil }
                else { openNotice = String(localized: "The document could not be opened.") }
            } catch {
                guard openID == request, library.destination == origin else { return }
                opening = nil
                openNotice = error.localizedDescription
            }
        }
    }
}
