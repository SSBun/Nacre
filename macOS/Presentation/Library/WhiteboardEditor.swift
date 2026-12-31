import AppKit
import WebKit
import UniformTypeIdentifiers
import NacreDomain

@MainActor
final class WhiteboardEditor: NSViewController, WKNavigationDelegate, WKScriptMessageHandler {
    static let type = UTType(filenameExtension: "excalidraw") ?? .json
    private let canvas = WKWebView()
    private let page: URL
    private var original: Data?
    private var file: URL?
    private var changes = 0
    private var ready = false
    private(set) var saving = false
    private(set) var dirty = false
    var onChange: ((WhiteboardEditor) -> Void)?
    var onSave: ((URL) -> Void)?
    var onOpen: (() -> Void)?

    private final class Bridge: NSObject, WKScriptMessageHandler {
        weak var editor: WhiteboardEditor?
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            editor?.userContentController(controller, didReceive: message)
        }
    }

    private static func validate(_ data: Data) throws {
        guard let scene = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              scene["type"] as? String == "excalidraw", let elements = scene["elements"] as? [[String: Any]],
              elements.allSatisfy({ $0["type"] is String && $0["id"] is String }),
              String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadCorruptFile) }
    }

    init(_ document: DocumentData) throws {
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Reader/whiteboard") else {
            throw CocoaError(.fileNoSuchFile)
        }
        self.page = page
        file = document.url
        try Self.validate(document.contents)
        original = document.contents
        super.init(nibName: nil, bundle: nil)
    }

    override func loadView() {
        view = canvas
        let bridge = Bridge()
        bridge.editor = self
        canvas.navigationDelegate = self
        canvas.configuration.userContentController.add(bridge, name: "whiteboard")
        canvas.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    required init?(coder: NSCoder) { nil }

    package func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.targetFrame?.isMainFrame == true && action.request.url == page ? .allow : .cancel
    }

    package func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                let json = original.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let chinese = AppLanguage.bundle.bundleURL.lastPathComponent.hasPrefix("zh") ||
                    (AppLanguage.bundle == .main && Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true)
                _ = try await canvas.callAsyncJavaScript("return await window.board.open(json, chinese)", arguments: ["json": json, "chinese": chinese], in: nil, contentWorld: .page)
                ready = true
                if view.window?.firstResponder === view.window { view.window?.makeFirstResponder(canvas) }
            } catch { NSApp.presentError(error) }
        }
    }

    package func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === canvas, message.frameInfo.request.url == page else { return }
        switch message.body as? String {
        case "changed":
            changes += 1
            dirty = true
            onChange?(self)
        case "save": saveBoard()
        case "open": onOpen?()
        default: break
        }
    }

    func saveBoard(asCopy: Bool = false, completion: (() -> Void)? = nil) {
        guard ready, !saving else { return }
        saving = true
        onChange?(self)
        Task {
            defer { saving = false; onChange?(self) }
            var destination = file
            if destination == nil || asCopy {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [Self.type]
                panel.nameFieldStringValue = file?.lastPathComponent ?? "Untitled.excalidraw"
                guard panel.runModal() == .OK, let chosen = panel.url else { return }
                destination = chosen.standardizedFileURL
            }
            guard let destination else { return }
            do {
                guard destination.pathExtension.lowercased() == "excalidraw" else {
                    throw CocoaError(.fileWriteFileExists)
                }
                let revision = changes
                guard let text = try await canvas.callAsyncJavaScript("return window.board.snapshot()", arguments: [:], in: nil, contentWorld: .page) as? String else { throw CocoaError(.fileWriteUnknown) }
                let data = Data(text.utf8)
                try Self.validate(data)
                if destination == file, try Data(contentsOf: destination) != original {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "The whiteboard changed on disk. Use Save As to keep your changes.")
                    alert.addButton(withTitle: String(localized: "Save As…"))
                    alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
                    if alert.runModal() == .alertFirstButtonReturn {
                        Task { @MainActor in self.saveBoard(asCopy: true, completion: completion) }
                    }
                    return
                }
                guard data.count <= 32 * 1024 * 1024 else { throw ReaderError(localized: "The file exceeds 32 MiB.") }
                try data.write(to: destination, options: .atomic)
                if destination == file { original = data }
                if revision == changes { dirty = false }
                onSave?(destination)
                if !dirty, let completion { Task { @MainActor in completion() } }
            } catch { NSApp.presentError(error) }
        }
    }

    func confirmClose(afterSave: (() -> Void)? = nil) -> Bool {
        guard !saving else { return false }
        guard dirty else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Save changes to this whiteboard?")
        alert.informativeText = file?.lastPathComponent ?? "Excalidraw"
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Discard Changes")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: saveBoard(completion: afterSave); return false
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
}
