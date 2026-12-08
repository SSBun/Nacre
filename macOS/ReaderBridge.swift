import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ReaderRow: Decodable, Identifiable {
    let id: Int
    let title: String
    let selected: Bool
    let path: String?
    let file: Bool?
}

struct LibraryRow: Decodable, Identifiable {
    let id: String
    let title: String
    let path: String
    let section: String
}

struct SearchResult: Decodable, Identifiable {
    let id: Int
    let title: String
    let detail: String
}

struct PDFControls: Decodable, Equatable {
    let page: Int
    let count: Int
    let mode: String
    let zoom: String
}

struct SearchResponse: Decodable {
    let summary: String
    let rows: [SearchResult]
}

@MainActor
final class ReaderBridge: NSObject, ObservableObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    // Match the previous app’s WebKit origin so settings, bookmarks and sessions carry over.
    static let origin = URL(string: "tauri://localhost/index.html")!
    private let files = FileAccess()
    private var pending: [URL] = []
    private var ready = false
    private var permissionRequests: [String: Task<Bool, Error>] = [:]
    private var permissionQueue: Task<Void, Never>?
    @Published private(set) var tabs: [ReaderRow] = []
    @Published private(set) var splitTabID: Int?
    @Published private(set) var rows: [ReaderRow] = []
    @Published private(set) var outline: [ReaderRow] = []
    @Published private(set) var documentPath = ""
    @Published private(set) var wordCount = ""
    @Published private(set) var folder = ""
    @Published private(set) var documentOpen = false
    @Published private(set) var canSearchFolder = false
    @Published private(set) var canShowBacklinks = false
    @Published private(set) var canAllowFolder = false
    @Published private(set) var folderOpen = false
    @Published private(set) var library: [LibraryRow] = []
    @Published private(set) var pdf: PDFControls?
    @Published var panel: ReaderPanel?
    @Published var findVisible = false
    @Published private(set) var findSummary = "输入关键词"
    @Published private(set) var findHasMatches = false
    @Published private(set) var canBack = false
    @Published private(set) var canForward = false
    @Published private(set) var preferences: [String: Any] = [:]
    @Published var error: String?

    lazy var view: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(ReaderResources(), forURLScheme: Self.origin.scheme!)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "folio")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.load(URLRequest(url: Self.origin))
        return view
    }()

    var window: NSWindow? { ready ? view.window : nil }

    func receive(_ urls: [URL]) {
        pending.append(contentsOf: urls.filter(\.isFileURL))
        if ready { send("systemOpen") }
    }

    func send(_ action: String, value: Any = NSNull()) {
        guard ready else { return }
        view.callAsyncJavaScript("await window.folioAction(action, value); return null", arguments: ["action": action, "value": value],
                                 in: nil, in: .page) { [weak self] result in
            if case .failure(let error) = result { self?.error = error.localizedDescription }
        }
    }

    func chooseWorkspace() async throws -> String? {
        try await invoke("pick_directory", [:]) as? String
    }

    func workspaceEntries(_ path: String) async throws -> [WorkspaceEntry] {
        guard try await requestPathAccess(path) else { throw ReaderError("已取消文件夹访问授权") }
        let directory = try await files.directory(path, filesOnly: false, recursive: false)
        guard let entries: [WorkspaceEntry] = Self.decode(directory["entries"]) else {
            throw ReaderError("无法读取工作区文件列表")
        }
        return entries
    }

    func search(backlinks: Bool, query: String) async throws -> SearchResponse {
        try await search(action: backlinks ? "backlinks" : "folderSearch", query: query)
    }

    func search(action: String, query: String) async throws -> SearchResponse {
        let result = try await view.callAsyncJavaScript(
            "return await window.folioAction(action, query)",
            arguments: ["action": action, "query": query], in: nil, contentWorld: .page
        )
        guard let decoded: SearchResponse = Self.decode(result) else { throw ReaderError("无法读取搜索结果") }
        return decoded
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.error = error.localizedDescription
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url,
              url.scheme == Self.origin.scheme, url.host == Self.origin.host, url.path == Self.origin.path else { return .cancel }
        return .allow
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.`protocol` == Self.origin.scheme, origin.host == Self.origin.host,
              let body = message.body as? [String: Any], let command = body["command"] as? String else {
            replyHandler(nil, "无效的阅读器请求")
            return
        }
        let arguments = body["args"] as? [String: Any] ?? [:]
        Task {
            do { replyHandler(try await invoke(command, arguments), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }

    private func invoke(_ command: String, _ args: [String: Any]) async throws -> Any {
        func text(_ key: String) throws -> String {
            guard let value = args[key] as? String else { throw ReaderError("请求缺少必要参数") }
            return value
        }
        switch command {
        case "find_state":
            findSummary = args["summary"] as? String ?? "输入关键词"
            findHasMatches = args["hasMatches"] as? Bool ?? false
            return NSNull()
        case "close_find":
            findSummary = "输入关键词"
            findHasMatches = false
            findVisible = false
            return NSNull()
        case "reader_state":
            splitTabID = args["splitTabID"] as? Int
            tabs = Self.decode(args["tabs"]) ?? []
            rows = Self.decode(args["rows"]) ?? []
            library = Self.decode(args["library"]) ?? []
            folder = args["folder"] as? String ?? ""
            outline = Self.decode(args["outline"]) ?? []
            documentPath = args["documentPath"] as? String ?? ""
            wordCount = args["wordCount"] as? String ?? ""
            documentOpen = args["documentOpen"] as? Bool ?? false
            canSearchFolder = args["canSearchFolder"] as? Bool ?? false
            canShowBacklinks = args["canShowBacklinks"] as? Bool ?? false
            canAllowFolder = args["canAllowFolder"] as? Bool ?? false
            folderOpen = args["folderOpen"] as? Bool ?? false
            let controls: PDFControls? = Self.decode(args["pdf"])
            if controls != pdf { pdf = controls }
            preferences = args["preferences"] as? [String: Any] ?? [:]
            ready = true
            return NSNull()
        case "set_navigation_state":
            canBack = args["canBack"] as? Bool ?? false
            canForward = args["canForward"] as? Bool ?? false
            return NSNull()
        case "take_opened_file":
            guard !pending.isEmpty else { return NSNull() }
            return try await files.select(pending.removeFirst().path)
        case "pick_entry", "pick_directory":
            let directoryOnly = command == "pick_directory"
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = !directoryOnly
            if !directoryOnly { panel.allowedContentTypes = FileAccess.types }
            panel.allowsMultipleSelection = false
            let response = await withCheckedContinuation { continuation in
                if let window = view.window { panel.beginSheetModal(for: window) { continuation.resume(returning: $0) } }
                else { panel.begin { continuation.resume(returning: $0) } }
            }
            guard response == .OK, let path = panel.url?.path else { return NSNull() }
            let entry = try await files.select(path)
            if directoryOnly { return entry["path"] ?? "" }
            return entry
        case "read_file":
            let path = try text("path")
            guard try await requestPathAccess(path) else { throw ReaderError("已取消文件访问授权") }
            return try await files.read(path, revision: args["knownRevision"] as? String) as Any? ?? NSNull()
        case "read_directory":
            let path = try text("path")
            if args["requestAccess"] as? Bool != false {
                guard try await requestPathAccess(path) else { throw ReaderError("已取消文件夹访问授权") }
            }
            return try await files.directory(path, filesOnly: args["filesOnly"] as? Bool ?? false)
        case "resolve_link_target":
            let target = try await files.link(source: text("source"), target: text("path"))
            if target.authorized { return ["kind": target.directory ? "directory" : "file", "path": target.url.path] }
            if args["authorizedOnly"] as? Bool == true { return NSNull() }
            guard try await requestPathAccess(target.url.path) else { return NSNull() }
            return try await files.select(target.url.path, onlyIfCanonical: true, expectedDirectory: target.directory)
        case "reveal_file":
            let path = try text("path")
            guard try await requestPathAccess(path) else { return NSNull() }
            let entry = try await files.authorize(path)
            NSWorkspace.shared.activateFileViewerSelecting([entry.url])
            return NSNull()
        case "open_external":
            let raw = try text("url")
            guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
                  (["http", "https"].contains(scheme) && url.host != nil) ||
                  (["mailto", "tel", "sms"].contains(scheme) && !raw.dropFirst(scheme.count + 1).isEmpty) else {
                throw ReaderError("不支持此链接类型")
            }
            guard NSWorkspace.shared.open(url) else { throw ReaderError("无法打开链接") }
            return NSNull()
        default:
            throw ReaderError("不支持此阅读器请求")
        }
    }

    private func requestPathAccess(_ path: String) async throws -> Bool {
        guard let target = try await files.accessRequest(path) else { return true }
        let key = target.url.path
        if let pending = permissionRequests[key] { return try await pending.value }
        let previous = permissionQueue
        let request = Task { @MainActor in
            await previous?.value
            // Another request may have authorized an ancestor while this one waited.
            guard try await self.files.accessRequest(key) != nil else { return true }
            guard let window = self.view.window else { return false }
            let alert = NSAlert()
            alert.messageText = target.directory ? "允许访问文件夹？" : "允许访问文件？"
            alert.informativeText = "Nacre 需要读取以下\(target.directory ? "文件夹及其所有子文件夹中的文档" : "文件")以继续操作：\n\n\(key)\n\n此授权仅用于读取，取消将不会授予访问权限。"
            alert.addButton(withTitle: "允许访问")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            let response = await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
            guard response == .alertFirstButtonReturn else { return false }
            _ = try await self.files.select(key, onlyIfCanonical: true, expectedDirectory: target.directory)
            return true
        }
        permissionRequests[key] = request
        permissionQueue = Task { _ = try? await request.value }
        defer { permissionRequests[key] = nil }
        return try await request.value
    }

    private static func decode<Value: Decodable>(_ value: Any?) -> Value? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }
}

private final class ReaderResources: NSObject, WKURLSchemeHandler {
    private let root = Bundle.main.resourceURL!.appendingPathComponent("Reader", isDirectory: true)

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == ReaderBridge.origin.host, task.request.httpMethod == "GET",
              !url.pathComponents.contains("..") else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let file = root.appendingPathComponent(String(url.path.dropFirst())).resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime: String
        switch file.pathExtension {
        case "html": mime = "text/html"
        case "js", "mjs": mime = "text/javascript"
        case "css": mime = "text/css"
        default: mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
        let headers = ["Content-Type": mime, "Access-Control-Allow-Origin": "*",
                       "Content-Security-Policy": "default-src 'none'; script-src tauri: 'wasm-unsafe-eval'; style-src tauri: 'unsafe-inline'; img-src tauri: data: blob: https: http:; font-src tauri: data:; connect-src tauri:; worker-src tauri: blob:; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
