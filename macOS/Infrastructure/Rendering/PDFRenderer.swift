import AppKit
import PDFKit
import NacreDomain
import NacreApplication

@MainActor
package final class PDFRenderer: NSObject, DocumentRenderer {
    package var view: NSView { pdfView }
    private var request: RenderRequest?
    private let pdfView = PDFView()
    private var pdfOutlineDestinations: [PDFDestination] = []
    private var pdfObserver: NSObjectProtocol?
    private var restoringPDF = false
    private var pdfQuery = ""
    private var pdfMatches: [PDFSelection] = []
    private var pdfMatchIndex = -1

    package override init() {
        super.init()
        pdfView.backgroundColor = .windowBackgroundColor
        pdfView.delegate = self
        pdfView.displayMode = .singlePageContinuous
        pdfView.autoScales = true
        pdfObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishPDFPosition() }
        }
    }

    deinit {
        if let pdfObserver { NotificationCenter.default.removeObserver(pdfObserver) }
    }

    package var onChapterProgress: ((ChapterProgress) -> Void)?
    package func reset() {
        onChapterProgress = nil
        request = nil
        pdfView.highlightedSelections = nil
        pdfView.clearSelection()
        pdfView.document = nil
        pdfOutlineDestinations.removeAll()
        pdfMatches.removeAll()
        pdfQuery = ""
    }

    package func render(_ request: RenderRequest) async throws -> [DocumentHeading] {
        self.request = request
        let position = request.position
        let bookmark = request.bookmark
        guard let pdf = PDFDocument(data: request.document.contents) else { throw ReaderError(localized: "The PDF could not be read.") }
        restoringPDF = true
        defer { restoringPDF = false; publishPDFPosition() }
        pdfView.document = pdf
        let singlePage = ["page", "horizontal"].contains(position.pdf?.mode ?? "")
        pdfView.displayMode = singlePage ? .singlePage : .singlePageContinuous
        if let zoom = position.pdf?.zoom, let value = Double(zoom), value.isFinite, (0.1...10).contains(value) {
            pdfView.autoScales = false
            pdfView.scaleFactor = value
        } else { pdfView.autoScales = true }
        let page = max(1, min(bookmark?.page ?? position.pdf?.page ?? 1, pdf.pageCount))
        if let target = pdf.page(at: page - 1) { pdfView.go(to: target) }
        return outline(of: pdf)
    }

    private func outline(of pdf: PDFDocument) -> [DocumentHeading] {
        guard let root = pdf.outlineRoot else { return [] }
        var headings: [DocumentHeading] = []
        var remaining = [(outline: root, level: 0)]
        while let entry = remaining.popLast() {
            if let title = entry.outline.label, !title.isEmpty,
               let destination = entry.outline.destination, destination.page?.document === pdf {
                headings.append(DocumentHeading(id: String(pdfOutlineDestinations.count), title: title, level: entry.level))
                pdfOutlineDestinations.append(destination)
            }
            for index in (0..<entry.outline.numberOfChildren).reversed() {
                if let child = entry.outline.child(at: index) { remaining.append((child, entry.level + 1)) }
            }
        }
        return headings
    }

    private func livePDFPosition() -> PDFPosition? {
        guard let pdf = pdfView.document, let currentPage = pdfView.currentPage else { return nil }
        return PDFPosition(page: pdf.index(for: currentPage) + 1, mode: pdfView.displayMode == .singlePage ? "page" : "continuous",
                           zoom: pdfView.autoScales ? "0" : String(Double(pdfView.scaleFactor)))
    }

    private func publishPDFPosition() {
        guard !restoringPDF, let request, let pdf = livePDFPosition() else { return }
        var position = request.position
        position.pdf = pdf
        request.reportPosition(position)
        if let count = pdfView.document?.pageCount, count > 0 {
            onChapterProgress?(.init(fraction: Double(pdf.page) / Double(count), current: pdf.page - 1,
                                    scrollable: count > 1, minutes: Double(count) * 1.5))
        }
    }
}

// MARK: - OutlineNavigating

extension PDFRenderer: ChapterProgressProviding {
    package func scrollTo(_ heading: String) {
        guard let index = Int(heading), pdfOutlineDestinations.indices.contains(index) else { return }
        pdfView.go(to: pdfOutlineDestinations[index])
    }
}

// MARK: - ReadingBookmarkProviding

extension PDFRenderer: ReadingBookmarkProviding {
    package func readingBookmark() async -> ReadingBookmark? {
        guard let pdf = livePDFPosition() else { return nil }
        return ReadingBookmark(heading: nil, page: pdf.page, label: String(localized: "Page \(pdf.page)"))
    }
}

// MARK: - DocumentSearching

extension PDFRenderer: DocumentSearching {
    package func find(_ query: String, backwards: Bool = false) async -> String {
        guard let pdf = pdfView.document, !query.isEmpty else {
            pdfView.highlightedSelections = nil
            pdfView.clearSelection()
            return ""
        }
        if pdfQuery != query || pdfMatches.isEmpty {
            pdfQuery = query
            pdfMatches = pdf.findString(query, withOptions: .caseInsensitive)
            pdfMatchIndex = backwards ? 0 : -1
        }
        guard !pdfMatches.isEmpty else {
            pdfView.highlightedSelections = nil
            pdfView.clearSelection()
            return String(localized: "No matches")
        }
        let count = pdfMatches.count
        pdfMatchIndex = (pdfMatchIndex + count + (backwards ? -1 : 1)) % count
        let match = pdfMatches[pdfMatchIndex]
        pdfView.highlightedSelections = pdfMatches
        pdfView.setCurrentSelection(match, animate: false)
        pdfView.go(to: match)
        return String(localized: "\(pdfMatchIndex + 1) of \(count)")
    }
}

// MARK: - PageControlling

extension PDFRenderer: PageControlling {
    package func performPageCommand(_ command: PageCommand) {
        guard pdfView.document != nil else { return }
        switch command {
        case .show(let index):
            if let page = pdfView.document?.page(at: index) { pdfView.go(to: page) }
        case .previous: pdfView.goToPreviousPage(nil)
        case .next: pdfView.goToNextPage(nil)
        case .zoomIn: pdfView.zoomIn(nil)
        case .zoomOut: pdfView.zoomOut(nil)
        case .fit: pdfView.autoScales = true
        case .continuous: pdfView.displayMode = .singlePageContinuous
        case .singlePage: pdfView.displayMode = .singlePage
        }
        publishPDFPosition()
    }
}

// MARK: - PDFViewDelegate

extension PDFRenderer: PDFViewDelegate {
    package nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        MainActor.assumeIsolated {
            guard let request else { return }
            Task { try? await request.followLink(url.absoluteString) }
        }
    }
}
