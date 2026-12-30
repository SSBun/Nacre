import AppKit
import WebKit
import UniformTypeIdentifiers
import NacreDomain

/// One local scene per window. Only the native side owns the destination URL.
@MainActor
package final class WhiteboardWindow: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private static var windows: [WhiteboardWindow] = []
    private static let type = UTType(filenameExtension: "excalidraw") ?? .json
    private let canvas = WKWebView()
    private let page: URL
    private var original: Data?
    private var file: URL?
    private var changes = 0
    private var ready = false
    private var saving = false
    private let saveButton = NSButton()
    private let copyButton = NSButton()

    static var active: WhiteboardWindow? { NSApp.keyWindow?.windowController as? WhiteboardWindow }

    package static func open(_ url: URL? = nil) {
        let target = url?.standardizedFileURL.resolvingSymlinksInPath()
        if let target, let existing = windows.first(where: { $0.file == target }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        do {
            let board = try WhiteboardWindow(file: target)
            windows.append(board)
            board.window?.makeKeyAndOrderFront(nil)
        } catch { NSApp.presentError(error) }
    }

    static func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    private static func validate(_ data: Data) throws {
        guard let scene = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              scene["type"] as? String == "excalidraw", let elements = scene["elements"] as? [[String: Any]],
              elements.allSatisfy({ $0["type"] is String && $0["id"] is String }),
              String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadCorruptFile) }
    }

    init(file: URL?) throws {
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Reader/whiteboard") else {
            throw CocoaError(.fileNoSuchFile)
        }
        self.page = page
        self.file = file
        if let file {
            guard file.isFileURL, file.pathExtension.lowercased() == "excalidraw",
                  try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
            let data = try Data(contentsOf: file)
            try Self.validate(data)
            original = data
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.title = file?.lastPathComponent ?? String(localized: "New Whiteboard")
        window.representedURL = file
        window.contentMinSize = NSSize(width: 620, height: 420)
        window.center()
        let bar = NSStackView(views: [NSView(), copyButton, saveButton])
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        copyButton.title = String(localized: "Save As…")
        saveButton.title = String(localized: "Save")
        for button in [copyButton, saveButton] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = #selector(saveClicked(_:))
            button.isEnabled = false
        }
        let stack = NSStackView(views: [bar, canvas])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        window.contentView = stack
        canvas.navigationDelegate = self
        canvas.configuration.userContentController.add(self, name: "whiteboard")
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
                saveButton.isEnabled = true
                copyButton.isEnabled = true
                window?.makeFirstResponder(canvas)
            } catch { NSApp.presentError(error) }
        }
    }

    package func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === canvas, message.frameInfo.request.url == page else { return }
        switch message.body as? String {
        case "changed":
            changes += 1
            window?.isDocumentEdited = true
        case "save": saveBoard()
        case "open": Self.choose()
        default: break
        }
    }

    @objc private func saveClicked(_ sender: NSButton) { saveBoard(asCopy: sender === copyButton) }

    func saveBoard(asCopy: Bool = false, close: Bool = false) {
        guard ready, !saving else { return }
        saving = true
        Task {
            defer { saving = false }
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
                guard destination.pathExtension.lowercased() == "excalidraw",
                      !Self.windows.contains(where: { $0 !== self && $0.file == destination.resolvingSymlinksInPath() }) else {
                    throw CocoaError(.fileWriteFileExists)
                }
                let revision = changes
                guard let text = try await canvas.callAsyncJavaScript("return window.board.snapshot()", arguments: [:], in: nil, contentWorld: .page) as? String else { throw CocoaError(.fileWriteUnknown) }
                let data = Data(text.utf8)
                try Self.validate(data)
                if destination == file, try Data(contentsOf: destination) != original {
                    throw NSError(domain: "Nacre.Whiteboard", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "The whiteboard changed on disk. Use Save As to keep your changes.")])
                }
                try data.write(to: destination, options: .atomic)
                original = data
                file = destination
                window?.title = destination.lastPathComponent
                window?.representedURL = destination
                if revision == changes {
                    window?.isDocumentEdited = false
                    if close { window?.close() }
                }
            } catch { NSApp.presentError(error) }
        }
    }

    package func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !saving else { return false }
        guard sender.isDocumentEdited else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Save changes to this whiteboard?")
        alert.informativeText = sender.title
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Discard Changes")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: saveBoard(close: true); return false
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    package static func canTerminate() -> Bool {
        for board in windows where board.saving || board.window?.isDocumentEdited == true {
            guard let window = board.window else { continue }
            window.makeKeyAndOrderFront(nil)
            guard board.windowShouldClose(window) else { return false }
            window.close()
        }
        return true
    }

    package func windowWillClose(_ notification: Notification) {
        canvas.configuration.userContentController.removeScriptMessageHandler(forName: "whiteboard")
        Self.windows.removeAll { $0 === self }
    }
}
