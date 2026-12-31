import AppKit
import NacreDomain
import NacreApplication

struct ArtifactRow {
    let title: String
    let detail: String
    var preview: (@MainActor () async -> String)? = nil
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
    private weak var library: LibraryCoordinator?
    private var skimPath: String?
    private var restoring: (path: String, section: ArtifactSection?)?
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
        self.library = library
        skimPath = current
        panel?.onQuery = { [self] tab, text in
            restoring = nil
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
            reviewed = UserDefaults.standard.dictionary(forKey: reviewKey) as? [String: String] ?? [:]
            reviewed[document.item.path] = stamp(document)
            UserDefaults.standard.set(reviewed, forKey: reviewKey)
            reload()
        }
        refresh()
    }

    func refresh() {
        guard let library else { return }
        stop()
        if let index = panel?.selectedIndex, rows.indices.contains(index) {
            let (doc, section) = rows[index]
            restoring = (doc.item.path, section)
        }
        ready = false
        rows = []
        documents = [:]
        reviewed = UserDefaults.standard.dictionary(forKey: reviewKey) as? [String: String] ?? [:]
        panel?.show([], status: String(localized: "Indexing local documents…"))
        indexing = Task { [self] in
            do {
                while library.scanning { try await Task.sleep(for: .milliseconds(100)) }
                let snapshot = library.artifacts
                panel?.roots = library.artifactRoots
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

    func refreshLanguage() {
        panel?.refreshLanguage()
        guard ready else {
            panel?.show([], status: String(localized: "Indexing local documents…"))
            return
        }
        if let index = panel?.selectedIndex, rows.indices.contains(index) {
            restoring = (rows[index].0.item.path, rows[index].1)
        }
        reload()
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
                let filters = panel?.filters ?? ArtifactFilters()
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(160)) }
                let now = Date()
                if let records = library?.artifactRecords {
                    for path in documents.keys { documents[path]?.record = records[path] }
                }
                if !query.isEmpty {
                    let paths = Set(documents.values.compactMap { filters.accepts($0, now: now) ? $0.item.path : nil })
                    let hits = try await store.search(query, paths: paths, limit: 201)
                    matches = hits.prefix(200).compactMap { hit in documents[hit.path].map { ($0, hit.section) } }
                    if hits.count > 200 { status = String(localized: "First 200 matches") }
                } else if segment == 3 {
                    if let path = skimPath, let doc = documents[path] {
                        if filters.accepts(doc, now: now) {
                            matches = try await store.overview(path).map { (doc, $0) }
                            status = doc.item.title
                        }
                    } else { status = String(localized: "Select a document and choose Skim.") }
                } else {
                    let list = documents.values.filter { doc in
                        guard filters.accepts(doc, now: now) else { return false }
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
                var selected: Int? = 0
                if let target = restoring {
                    // Markdown ordinals shift when new headings are inserted.
                    let candidates = matches.indices.filter { i in
                        let (doc, section) = matches[i]
                        return doc.item.path == target.path && section?.page == target.section?.page &&
                            section?.title == target.section?.title && section?.text == target.section?.text
                    }
                    selected = candidates.count == 1 ? candidates.first : nil
                }
                restoring = nil
                panel?.show(matches.map { row($0.0, $0.1, query) }, status: status, selection: selected)
            } catch { if !Task.isCancelled { panel?.show([], status: error.localizedDescription) } }
        }
    }

    private func row(_ doc: LibraryDocument, _ section: ArtifactSection?, _ query: String) -> ArtifactRow {
        guard let section else {
            let progress = doc.record.map { "\(Int($0.fraction * 100))% · " } ?? ""
            guard panel?.embedded == true else { return ArtifactRow(title: progress + doc.item.title, detail: doc.item.path) }
            let folder = doc.item.url.deletingLastPathComponent().lastPathComponent
            return ArtifactRow(title: progress + doc.item.title, detail: folder + " · " + doc.shortType) { [weak library] in
                await library?.preview(for: doc) ?? ""
            }
        }
        let body: String
        if query.isEmpty, section.heading != nil, let newline = section.text.firstIndex(where: \.isNewline) {
            body = String(section.text[newline...].dropFirst().prefix(1200))
        } else { body = section.text }
        let hit = query.split(whereSeparator: \.isWhitespace).lazy.compactMap { body.range(of: String($0), options: .caseInsensitive) }.first
        let start = hit.flatMap { body.index($0.lowerBound, offsetBy: -40, limitedBy: body.startIndex) } ?? body.startIndex
        let excerpt = body[start...].prefix(210).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let title = section.title == doc.item.title ? section.title : section.title + " · " + doc.item.title
        return ArtifactRow(title: title, detail: (start == body.startIndex ? "" : "…") + excerpt)
    }
}
