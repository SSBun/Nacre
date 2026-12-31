import AppKit
import UniformTypeIdentifiers
import WebKit
import NacreDomain
import NacreApplication

@MainActor
package final class WebRenderer: NSObject, DocumentRenderer {
    private let localOnly: Bool
    package init(localOnly: Bool = false) { self.localOnly = localOnly; super.init() }

    package var view: NSView { webView }
    package var onReloadDocument: ((Int) -> Void)?
    package var onChapterProgress: ((ChapterProgress) -> Void)?
    private var request: RenderRequest?
    private var mountedMarkdown: (path: String, source: String, editing: Bool, ticket: Int)?
    // The previous native build used this origin for localStorage. The host and all resources are local.
    fileprivate static let origin = URL(string: "tauri://localhost/index.html")!
    private var navigation = [CheckedContinuation<Void, Error>]()
    private var ready = false
    private var loadingRenderer = false

    private lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(DocumentResources(localOnly: localOnly), forURLScheme: "tauri")
        if localOnly { config.websiteDataStore = .nonPersistent() }
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.addScriptMessageHandler(DocumentMessages(reader: self), contentWorld: .page, name: "nacreDocument")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.setAccessibilityLabel(String(localized: "Document Content"))
        return webView
    }()

    private func loadRenderer() {
        loadingRenderer = true
        webView.load(URLRequest(url: Self.origin))
    }

    package func legacyData() async throws -> LegacyLibrary {
        let result = try await run("return window.readerDocument.legacyData()")
        guard let text = result as? String else { throw ReaderError(localized: "Could not read previous settings.") }
        return try JSONDecoder().decode(LegacyLibrary.self, from: Data(text.utf8))
    }

    package func reset() {
        onChapterProgress = nil
        request = nil
        // The host keeps the last frame mounted until the next document replaces it.
    }

    package func render(_ request: RenderRequest) async throws -> [DocumentHeading] {
        self.request = request
        let data = request.document
        let ticket = request.ticket
        let previous = mountedMarkdown
        mountedMarkdown = nil
        if ready, !localOnly, data.kind == "markdown", let previous, request.bookmark == nil,
           previous.path == data.url.path, previous.editing != (request.edit != nil),
           let text = data.text, previous.source.utf8.elementsEqual(text.utf8) {
            let result = try await run("return window.readerDocument.setEditing(previous, ticket, enabled)",
                ["previous": previous.ticket, "ticket": ticket, "enabled": request.edit != nil])
            guard self.request?.ticket == ticket else { throw CancellationError() }
            if let headings: [DocumentHeading] = decode(result) {
                mountedMarkdown = (previous.path, text, request.edit != nil, ticket)
                return headings
            }
        }
        let preferences = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request.preferences))
        var payload: [String: Any] = [
            "ticket": ticket, "kind": data.kind, "path": data.url.path, "scrollTop": request.position.scrollTop,
            "source": data.kind == "image" ? data.imageURL : data.text ?? "", "preferences": preferences
        ]
        if !localOnly && data.kind == "markdown" {
            payload["editing"] = request.edit != nil
        }
        if let fraction = request.position.fraction, (0...1).contains(fraction) { payload["fraction"] = fraction }
        if let heading = request.bookmark?.heading { payload["heading"] = heading }
        try await waitUntilReady()
        guard self.request?.ticket == ticket else { throw CancellationError() }
        webView.superview?.layoutSubtreeIfNeeded()
        let reply = try await webView.callAsyncJavaScript("return await window.readerDocument.render(content)", arguments: ["content": payload], in: nil, contentWorld: .page)
        guard self.request?.ticket == ticket else { throw CancellationError() }
        if !localOnly, data.kind == "markdown", let source = data.text {
            mountedMarkdown = (data.url.path, source, request.edit != nil, ticket)
        }
        return decode(reply) ?? []
    }

    private func decode<T: Decodable>(_ object: Any?) -> T? {
        guard let object, JSONSerialization.isValidJSONObject(object),
              let bytes = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }

    private func waitUntilReady() async throws {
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
              let payload = message.body as? [String: Any], let serial = payload["ticket"] as? Int, let request, serial == request.ticket,
              let command = payload["command"] as? String else {
            throw ReaderError(localized: "The document is no longer active.")
        }
        switch command {
        case "edit":
            guard let edit = request.edit, let source = payload["value"] as? String else { return nil }
            mountedMarkdown?.source = source
            edit(source)
        case "exitEditing": request.exitEditing?()
        case "chapters":
            guard let update: ChapterProgress = decode(payload["value"]),
                  (0...1).contains(update.fraction) else { return nil }
            onChapterProgress?(update)
        case "position":
            guard let value = payload["value"] as? Double, value.isFinite else { return nil }
            var position = request.position
            position.scrollTop = max(0, value)
            if let fraction = payload["fraction"] as? Double, (0...1).contains(fraction) {
                position.fraction = fraction
            }
            request.reportPosition(position)
        case "image":
            guard let path = payload["value"] as? String else { return nil }
            return try await request.readImage(path)
        case "link":
            guard let raw = payload["value"] as? String else { return nil }
            try await request.followLink(raw)
        default:
            throw ReaderError(localized: "Unsupported document request.")
        }
        return nil
    }
}

// MARK: - ReaderPreferenceApplying

extension WebRenderer: ReaderPreferenceApplying {
    package func changePreferences(_ preferences: ReaderPreferences) {
        guard let ticket = request?.ticket else { return }
        Task {
            guard request?.ticket == ticket else { return }
            let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))
            _ = try? await run("window.readerDocument.settings(preferences)", ["preferences": object])
        }
    }
}

// MARK: - OutlineNavigating

extension WebRenderer: ChapterProgressProviding {
    package func scrollTo(_ heading: String) {
        guard let ticket = request?.ticket else { return }
        Task {
            guard request?.ticket == ticket else { return }
            _ = try? await run("window.readerDocument.jump(heading)", ["heading": heading])
        }
    }
}

// MARK: - ReadingBookmarkProviding

extension WebRenderer: ReadingBookmarkProviding {
    package func readingBookmark() async -> ReadingBookmark? {
        let document = request?.document
        guard document?.kind == "markdown" || document?.kind == "html",
              let result = try? await run("return window.readerDocument.currentHeading()"),
              let heading: DocumentHeading = decode(result) else { return nil }
        return ReadingBookmark(heading: heading.id, page: nil, label: heading.title)
    }
}

// MARK: - DocumentSearching

extension WebRenderer: DocumentSearching {
    package func find(_ query: String, backwards: Bool) async -> String {
        guard let ticket = request?.ticket, !query.isEmpty else { return "" }
        _ = try? await run("window.readerDocument.prepareFind()")
        guard request?.ticket == ticket else { return "" }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        guard let result = try? await webView.find(query, configuration: configuration) else { return String(localized: "Could not search this document.") }
        return result.matchFound ? String(localized: "Match found") : String(localized: "No matches")
    }
}

// MARK: - WKNavigationDelegate

extension WebRenderer: WKNavigationDelegate {
    package func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true, action.request.url == Self.origin else { return .cancel }
        // WebKit's Reload replaces the shell without replaying the native document payload.
        if action.navigationType == .reload {
            if ready, let ticket = request?.ticket { onReloadDocument?(ticket) }
            return .cancel
        }
        return .allow
    }

    package func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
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

    package func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ready = false
        finishNavigation(.failure(error))
    }

    package func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ready = false
        finishNavigation(.failure(error))
    }

    package func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        let error = ReaderError(localized: "The document renderer stopped. Reload the document to continue.")
        finishNavigation(.failure(error))
        request?.reportFailure(error)
    }
}

@MainActor
private final class DocumentMessages: NSObject, WKScriptMessageHandlerWithReply {
    weak var reader: WebRenderer?

    init(reader: WebRenderer) { self.reader = reader }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        Task {
            do { replyHandler(try await reader?.handle(message) ?? NSNull(), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }
}

private final class DocumentResources: NSObject, WKURLSchemeHandler {
    private let localOnly: Bool
    init(localOnly: Bool) { self.localOnly = localOnly; super.init() }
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
        let remoteImages = localOnly ? "" : " https: http:"
        let headers = [
            "Content-Type": mime,
            "Access-Control-Allow-Origin": "*",
            "Content-Security-Policy": "default-src 'none'; script-src tauri: 'wasm-unsafe-eval'; style-src tauri: 'unsafe-inline'; img-src tauri: data: blob:\(remoteImages); font-src tauri: data:; connect-src tauri:; worker-src tauri: blob:; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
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
