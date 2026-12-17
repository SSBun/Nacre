import AppKit
import NacreDomain
import NacreApplication

struct ArtifactRow {
    let title: String
    let detail: String
}

@MainActor
final class ArtifactWorkspace {
    private weak var panel: ArtifactPanel?
    private let store: any ArtifactStoring
    private let index: ArtifactIndex
    private var documents = [String: LibraryDocument]()
    private var rows = [(LibraryDocument, ArtifactSection?)]()
    private var indexing: Task<Void, Never>?
    private var lookup: Task<Void, Never>?
    private var segment = 0
    private var query = ""
    private var skimPath: String?
    private var ready = false
    private var skipped = 0
    private let reviewKey = "NacreArtifactReviews"
    private var reviewed: [String: String]

    init(panel: ArtifactPanel, store: any ArtifactStoring, index: ArtifactIndex) {
        self.panel = panel
        self.store = store
        self.index = index
        reviewed = UserDefaults.standard.dictionary(forKey: reviewKey) as? [String: String] ?? [:]
    }

    func start(library: LibraryCoordinator, current: String?, open: @escaping (NacreDomain.LibraryItem, ArtifactSection?, String) -> Void) {
        skimPath = current
        panel?.onQuery = { [self] tab, text in
            segment = tab
            query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            reload()
        }
        panel?.onSkim = { [self] i in
            skimPath = rows[i].0.item.path
            panel?.select(3)
            panel?.onQuery?(3, "")
        }
        panel?.onOpen = { [self] i in open(rows[i].0.item, rows[i].1, query) }
        panel?.onDismissItem = { [self] i in
            let document = rows[i].0
            reviewed[document.item.path] = stamp(document)
            UserDefaults.standard.set(reviewed, forKey: reviewKey)
            reload()
        }
        panel?.show([], status: String(localized: "Indexing local documents…"))
        indexing = Task { [self] in
            do {
                while library.scanning { try await Task.sleep(for: .milliseconds(100)) }
                let snapshot = library.artifacts
                let paths = try await index.refresh(snapshot.map { $0.item.path })
                try Task.checkCancellation()
                for doc in snapshot where paths.contains(doc.item.path) { documents[doc.item.path] = doc }
                skipped = snapshot.count - documents.count
                ready = true
                reload()
            } catch { if !Task.isCancelled { panel?.show([], status: error.localizedDescription) } }
        }
    }

    func stop() {
        indexing?.cancel()
        lookup?.cancel()
    }

    private func stamp(_ doc: LibraryDocument) -> String {
        "\(doc.modified?.timeIntervalSince1970 ?? 0):\(doc.byteCount ?? 0)"
    }

    private func reload() {
        guard ready else { return }
        lookup?.cancel()
        rows = []
        panel?.show([], status: String(localized: "Loading…"))
        lookup = Task { [self, query, segment] in
            do {
                var matches = [(LibraryDocument, ArtifactSection?)]()
                var status = ""
                if !query.isEmpty {
                    try await Task.sleep(for: .milliseconds(160))
                    let hits = try await store.search(query, limit: 201)
                    matches = hits.prefix(200).compactMap { hit in documents[hit.path].map { ($0, hit.section) } }
                    if hits.count > 200 { status = String(localized: "First 200 matches") }
                } else if segment == 3 {
                    if let path = skimPath, let doc = documents[path] {
                        matches = try await store.overview(path).map { (doc, $0) }
                        status = doc.item.title
                    } else { status = String(localized: "Select a document and choose Skim.") }
                } else {
                    let list = documents.values.filter { doc in
                        if segment == 0 { return true }
                        let previous = reviewed[doc.item.path]
                        if previous == stamp(doc) { return false }
                        if let record = doc.record { return segment == 2 && (doc.modified ?? .distantPast) > record.lastRead }
                        return segment == (previous == nil ? 1 : 2)
                    }.sorted { a, b in
                        let left = (segment == 0 ? a.record?.lastRead : nil) ?? a.modified ?? .distantPast
                        let right = (segment == 0 ? b.record?.lastRead : nil) ?? b.modified ?? .distantPast
                        return left == right ? a.item.path < b.item.path : left > right
                    }
                    matches = list.map { ($0, nil) }
                }
                try Task.checkCancellation()
                rows = matches
                if status.isEmpty { status = matches.isEmpty ? String(localized: "No results") : String(matches.count) }
                if skipped > 0 { status += " · \(skipped) " + String(localized: "unavailable") }
                panel?.show(matches.map { row($0.0, $0.1, query) }, status: status)
            } catch { if !Task.isCancelled { panel?.show([], status: error.localizedDescription) } }
        }
    }

    private func row(_ doc: LibraryDocument, _ section: ArtifactSection?, _ query: String) -> ArtifactRow {
        guard let section else {
            let progress = doc.record.map { "\(Int($0.fraction * 100))% · " } ?? ""
            return ArtifactRow(title: progress + doc.item.title, detail: doc.item.path)
        }
        let body: String
        if query.isEmpty, section.heading != nil, let newline = section.text.firstIndex(where: \.isNewline) {
            body = String(section.text[newline...].dropFirst().prefix(1200))
        } else { body = section.text }
        let hit = query.split(whereSeparator: \.isWhitespace).lazy.compactMap { body.range(of: String($0), options: .caseInsensitive) }.first
        let start = hit.flatMap { body.index($0.lowerBound, offsetBy: -40, limitedBy: body.startIndex) } ?? body.startIndex
        let excerpt = body[start...].prefix(210).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let title = section.title == doc.item.title ? section.title : doc.item.title + " › " + section.title
        return ArtifactRow(title: title, detail: (start == body.startIndex ? "" : "…") + excerpt)
    }
}
