import AppKit
import PDFKit
import UniformTypeIdentifiers
import WebKit

struct DocumentHeading: Decodable {
    let id: String
    let title: String
    let level: Int
}

@MainActor
final class DocumentReader: NSViewController {
    // The previous native build used this origin for localStorage. The host and all resources are local.
    fileprivate static let origin = URL(string: "tauri://localhost/index.html")!

    var onFollowLink: ((String, String) async throws -> Void)?
    var onReadImage: ((String, String, @escaping () -> Bool) async throws -> String)?
    var onPosition: ((Int, ReadingPosition) -> Void)?
    var onOutline: (([DocumentHeading]) -> Void)?

    private let pdfView = PDFView()
    private let progress = NSProgressIndicator()
    private let message = NSTextField(wrappingLabelWithString: "")
    private var pdfObserver: NSObjectProtocol?
    private var navigation = [CheckedContinuation<Void, Error>]()
    private var ready = false
    private var loadingRenderer = false
    private var ticket = 0
    private var document: DocumentData?
    private var position = ReadingPosition()
    private var restoringPDF = false
    private var pdfQuery = ""
    private var pdfMatches: [PDFSelection] = []
    private var pdfMatchIndex = -1

    private lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(DocumentResources(), forURLScheme: "tauri")
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.addScriptMessageHandler(DocumentMessages(reader: self), contentWorld: .page, name: "nacreDocument")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.setAccessibilityLabel(String(localized: "Document Content"))
        return webView
    }()

    override func loadView() {
        view = NSView()
        for surface in [webView, pdfView, progress, message] {
            surface.translatesAutoresizingMaskIntoConstraints = false
            surface.isHidden = true
            view.addSubview(surface)
        }
        for surface in [webView, pdfView] {
            NSLayoutConstraint.activate([
                surface.leadingAnchor.constraint(equalTo: view.leadingAnchor), surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                surface.topAnchor.constraint(equalTo: view.topAnchor), surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }
        NSLayoutConstraint.activate([
            progress.centerXAnchor.constraint(equalTo: view.centerXAnchor), progress.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            message.centerXAnchor.constraint(equalTo: view.centerXAnchor), message.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.72)
        ])
        progress.style = .spinning
        progress.controlSize = .small
        message.textColor = .secondaryLabelColor
        message.alignment = .center
        pdfView.backgroundColor = .windowBackgroundColor
        pdfView.delegate = self
        pdfView.displayMode = .singlePageContinuous
        pdfView.autoScales = true
        pdfObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishPDFPosition() }
        }
        loadRenderer()
    }

    private func loadRenderer() {
        loadingRenderer = true
        webView.load(URLRequest(url: Self.origin))
    }

    deinit {
        if let pdfObserver { NotificationCenter.default.removeObserver(pdfObserver) }
    }

    func legacyData() async throws -> LegacyLibrary {
        let result = try await run("return window.readerDocument.legacyData()")
        guard let text = result as? String else { throw ReaderError(localized: "Could not read previous settings.") }
        return try JSONDecoder().decode(LegacyLibrary.self, from: Data(text.utf8))
    }

    func begin(_ ticket: Int, position: ReadingPosition) {
        _ = view
        self.ticket = ticket
        self.position = position
        document = nil
        pdfView.document = nil
        pdfMatches = []
        pdfQuery = ""
        hideSurfaces()
        progress.isHidden = false
        progress.startAnimation(nil)
        onOutline?([])
    }

    func clear(_ ticket: Int) {
        self.ticket = ticket
        document = nil
        pdfView.document = nil
        pdfMatches = []
        hideSurfaces()
        onOutline?([])
    }

    func showError(_ error: Error, ticket: Int) {
        guard self.ticket == ticket else { return }
        document = nil
        hideSurfaces()
        message.stringValue = error.localizedDescription
        message.isHidden = false
    }

    func show(_ data: DocumentData, ticket: Int, bookmark: ReadingBookmark?, preferences: ReaderPreferences) async throws {
        guard self.ticket == ticket else { return }
        document = data
        if data.kind == "pdf" {
            try showPDF(data.contents, bookmark: bookmark)
            return
        }
        let preferences = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))
        var payload: [String: Any] = [
            "ticket": ticket, "kind": data.kind, "path": data.url.path, "scrollTop": position.scrollTop,
            "source": data.kind == "image" ? data.imageURL : data.text ?? "", "preferences": preferences
        ]
        if let heading = bookmark?.heading { payload["heading"] = heading }
        try await waitUntilReady()
        guard self.ticket == ticket else { return }
        // Give WebKit its real viewport before restoring scroll and rendering media.
        hideSurfaces()
        webView.isHidden = false
        view.layoutSubtreeIfNeeded()
        let reply = try await webView.callAsyncJavaScript("return await window.readerDocument.render(content)", arguments: ["content": payload], in: nil, contentWorld: .page)
        guard self.ticket == ticket else { return }
        onOutline?(decode(reply) ?? [])
    }

    func changePreferences(_ preferences: ReaderPreferences) {
        guard document != nil, document?.kind != "pdf" else { return }
        Task {
            let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))
            _ = try? await run("window.readerDocument.settings(preferences)", ["preferences": object])
        }
    }

    func scrollTo(_ heading: String) {
        Task { _ = try? await run("window.readerDocument.jump(heading)", ["heading": heading]) }
    }

    func readingBookmark() async -> ReadingBookmark? {
        if let pdf = livePDFPosition() {
            return ReadingBookmark(heading: nil, page: pdf.page, label: String(localized: "Page \(pdf.page)"))
        }
        guard document?.kind == "markdown" || document?.kind == "html",
              let result = try? await run("return window.readerDocument.currentHeading()"),
              let heading: DocumentHeading = decode(result) else { return nil }
        return ReadingBookmark(heading: heading.id, page: nil, label: heading.title)
    }

    func find(_ query: String, backwards: Bool = false) async -> String {
        guard document != nil, !query.isEmpty else {
            pdfView.highlightedSelections = nil
            pdfView.clearSelection()
            return ""
        }
        if let pdf = pdfView.document {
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
        _ = try? await run("window.readerDocument.prepareFind()")
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        guard let result = try? await webView.find(query, configuration: configuration) else { return String(localized: "Could not search this document.") }
        return result.matchFound ? String(localized: "Match found") : String(localized: "No matches")
    }

    func pdfCommand(_ command: String) {
        guard pdfView.document != nil else { return }
        switch command {
        case "previous": pdfView.goToPreviousPage(nil)
        case "next": pdfView.goToNextPage(nil)
        case "zoomIn": pdfView.zoomIn(nil)
        case "zoomOut": pdfView.zoomOut(nil)
        case "fit": pdfView.autoScales = true
        case "continuous": pdfView.displayMode = .singlePageContinuous
        case "page": pdfView.displayMode = .singlePage
        default: return
        }
        publishPDFPosition()
    }

    private func showPDF(_ contents: Data, bookmark: ReadingBookmark?) throws {
        guard let pdf = PDFDocument(data: contents) else { throw ReaderError(localized: "The PDF could not be read.") }
        restoringPDF = true
        defer { restoringPDF = false; publishPDFPosition() }
        hideSurfaces()
        pdfView.isHidden = false
        pdfView.document = pdf
        let singlePage = ["page", "horizontal"].contains(position.pdf?.mode ?? "")
        pdfView.displayMode = singlePage ? .singlePage : .singlePageContinuous
        if let zoom = position.pdf?.zoom, let value = Double(zoom), value.isFinite, (0.1...10).contains(value) {
            pdfView.autoScales = false
            pdfView.scaleFactor = value
        } else { pdfView.autoScales = true }
        let page = max(1, min(bookmark?.page ?? position.pdf?.page ?? 1, pdf.pageCount))
        if let target = pdf.page(at: page - 1) { pdfView.go(to: target) }
    }

    private func livePDFPosition() -> PDFPosition? {
        guard let pdf = pdfView.document, let currentPage = pdfView.currentPage else { return nil }
        return PDFPosition(page: pdf.index(for: currentPage) + 1, mode: pdfView.displayMode == .singlePage ? "page" : "continuous",
                           zoom: pdfView.autoScales ? "0" : String(Double(pdfView.scaleFactor)))
    }

    private func publishPDFPosition() {
        guard !restoringPDF, document?.kind == "pdf", let pdf = livePDFPosition() else { return }
        position.pdf = pdf
        onPosition?(ticket, position)
    }

    private func hideSurfaces() {
        webView.isHidden = true
        pdfView.isHidden = true
        message.isHidden = true
        progress.stopAnimation(nil)
        progress.isHidden = true
    }

    private func decode<T: Decodable>(_ object: Any?) -> T? {
        guard let object, JSONSerialization.isValidJSONObject(object),
              let bytes = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }

    private func waitUntilReady() async throws {
        _ = view
        if ready { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            navigation.append(continuation)
            if !loadingRenderer { loadRenderer() }
        }
    }

    private func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await waitUntilReady()
        return try await webView.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page)
    }

    private func finishNavigation(_ result: Result<Void, Error>) {
        loadingRenderer = false
        if case .success = result { ready = true }
        let waiters = navigation
        navigation.removeAll()
        for waiter in waiters { waiter.resume(with: result) }
    }

    fileprivate func handle(_ message: WKScriptMessage) async throws -> Any? {
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.protocol == Self.origin.scheme, origin.host == "localhost",
              let payload = message.body as? [String: Any], let serial = payload["ticket"] as? Int, serial == ticket,
              let command = payload["command"] as? String, let document else {
            throw ReaderError(localized: "The document is no longer active.")
        }
        switch command {
        case "position":
            guard let value = payload["value"] as? Double, value.isFinite else { return nil }
            position.scrollTop = max(0, value)
            onPosition?(serial, position)
        case "image":
            guard let path = payload["value"] as? String else { return nil }
            return try await onReadImage?(document.url.path, path) { [weak self] in self?.ticket == serial }
        case "link":
            guard let raw = payload["value"] as? String else { return nil }
            try await onFollowLink?(document.url.path, raw)
        default:
            throw ReaderError(localized: "Unsupported document request.")
        }
        return nil
    }
}

// MARK: - WKNavigationDelegate

extension DocumentReader: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true, action.request.url == Self.origin else { return .cancel }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                // The bundle's ES modules can still be initializing when a local navigation finishes.
                let script = """
                for (let i = 0; i < 80 && !window.readerDocument; i++) {
                    await new Promise(resolve => setTimeout(resolve, 25));
                }
                return typeof window.readerDocument === 'object';
                """
                let result = try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
                guard result as? Bool == true else { throw ReaderError(localized: "The document renderer did not load.") }
                finishNavigation(.success(()))
            } catch { finishNavigation(.failure(error)) }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ready = false
        finishNavigation(.failure(error))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ready = false
        finishNavigation(.failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        let error = ReaderError(localized: "The document renderer stopped. Reload the document to continue.")
        finishNavigation(.failure(error))
        if document != nil, document?.kind != "pdf" { showError(error, ticket: ticket) }
    }
}

// MARK: - PDFViewDelegate

extension DocumentReader: PDFViewDelegate {
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        Task { @MainActor [weak self] in
            guard let self, let source = document?.url.path else { return }
            try? await onFollowLink?(source, url.absoluteString)
        }
    }
}

@MainActor
private final class DocumentMessages: NSObject, WKScriptMessageHandlerWithReply {
    weak var reader: DocumentReader?

    init(reader: DocumentReader) { self.reader = reader }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        Task {
            do { replyHandler(try await reader?.handle(message) ?? NSNull(), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }
}

private final class DocumentResources: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "localhost", task.request.httpMethod == "GET",
              !url.pathComponents.contains(".."), let resources = Bundle.main.resourceURL else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let root = resources.appendingPathComponent("Reader", isDirectory: true).resolvingSymlinksInPath()
        let file = root.appendingPathComponent(String(url.path.dropFirst())).resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime: String
        switch file.pathExtension {
        case "html": mime = "text/html; charset=utf-8"
        case "js", "mjs": mime = "text/javascript; charset=utf-8"
        case "css": mime = "text/css; charset=utf-8"
        default: mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
        let headers = [
            "Content-Type": mime,
            "Access-Control-Allow-Origin": "*",
            "Content-Security-Policy": "default-src 'none'; script-src tauri: 'wasm-unsafe-eval'; style-src tauri: 'unsafe-inline'; img-src tauri: data: blob: https: http:; font-src tauri: data:; connect-src tauri:; worker-src tauri: blob:; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
        ]
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers) else {
            task.didFailWithError(URLError(.badServerResponse))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
