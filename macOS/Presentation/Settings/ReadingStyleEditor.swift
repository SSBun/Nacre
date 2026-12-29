import AppKit
import WebKit
import UniformTypeIdentifiers
import NacreDomain

@MainActor
final class ReadingStyleEditor: NSWindowController, WKNavigationDelegate {
    private let cssType = UTType(filenameExtension: "css") ?? .plainText
    private let schemes = ReadingSchemes()
    private let web = WKWebView()
    private let picker = NSPopUpButton()
    private let bar = NSStackView()
    private let preferences: ReaderPreferences
    private let apply: (String, String) -> Void
    private var selected: String
    private var ready = false
    private lazy var save = NSButton(title: "Save & Apply", target: self, action: #selector(performAction(_:)))

    init(preferences: ReaderPreferences, apply: @escaping (String, String) -> Void) {
        self.preferences = preferences
        self.apply = apply
        selected = preferences.readingScheme ?? "Default"
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 970, height: 650),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        panel.minSize = NSSize(width: 740, height: 440)
        panel.title = "Reading Styles"
        super.init(window: panel)
        picker.target = self
        picker.action = #selector(performAction(_:))
        picker.setAccessibilityLabel("Reading style")
        bar.spacing = 8
        bar.addArrangedSubview(picker)
        for (tag, title) in ["Duplicate…", "Import…", "Export…"].enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(performAction(_:)))
            button.tag = tag + 1
            bar.addArrangedSubview(button)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        bar.addArrangedSubview(spacer)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(performAction(_:)))
        cancel.tag = 4
        cancel.keyEquivalent = "\u{1b}"
        bar.addArrangedSubview(cancel)
        save.tag = 5
        save.keyEquivalent = "s"
        save.keyEquivalentModifierMask = .command
        bar.addArrangedSubview(save)
        let root = panel.contentView!
        for view in [bar, web] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            picker.widthAnchor.constraint(equalToConstant: 170),
            web.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        enable(false)
        web.navigationDelegate = self
        web.loadFileURL(schemes.resources.appending(path: "style-editor.html"), allowingReadAccessTo: schemes.resources)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func enable(_ enabled: Bool) {
        for case let control as NSControl in bar.arrangedSubviews where control.tag != 4 {
            control.isEnabled = enabled
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                if try !schemes.names().contains(selected) { selected = "Default" }
                try await select(selected)
                ready = true
                enable(true)
            } catch { present(error) }
        }
    }

    private func select(_ name: String) async throws {
        let css = try schemes.load(name)
        let builtIn = ReadingSchemes.builtIns.contains(name)
        let prefs = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))
        _ = try await web.callAsyncJavaScript("loadStyle(css, locked, prefs)",
            arguments: ["css": css, "locked": builtIn, "prefs": prefs], in: nil, contentWorld: .page)
        selected = name
        picker.removeAllItems()
        picker.addItems(withTitles: try schemes.names())
        picker.selectItem(withTitle: name)
        save.title = builtIn ? "Apply" : "Save & Apply"
    }

    private func present(_ error: Error) {
        guard let window else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }

    private func confirmDiscard() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Discard unsaved CSS changes?"
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Discard")
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc private func performAction(_ sender: NSControl) {
        guard let window else { return }
        let action = sender === picker ? 0 : sender.tag
        if !ready { window.sheetParent?.endSheet(window); return }
        let next = picker.titleOfSelectedItem
        picker.selectItem(withTitle: selected)
        enable(false)
        Task {
            defer { enable(true) }
            do {
                guard let result = try await web.callAsyncJavaScript("return draft()", arguments: [:], in: nil, contentWorld: .page) as? [String: Any],
                      let css = result["css"] as? String else { return }
                if [0, 2, 4].contains(action), result["dirty"] as? Bool == true, !confirmDiscard() { return }
                if [1, 3, 5].contains(action) {
                    guard result["valid"] as? Bool == true else { NSSound.beep(); return }
                    guard css.utf8.count <= ReadingSchemes.limit else { throw CocoaError(.fileReadTooLarge) }
                }
                switch action {
                case 0:
                    if let next { try await select(next) }
                case 1:
                    let alert = NSAlert()
                    alert.messageText = "Duplicate Style"
                    let name = NSTextField(string: selected + " Copy")
                    name.frame.size = NSSize(width: 260, height: 24)
                    alert.accessoryView = name
                    alert.window.initialFirstResponder = name
                    alert.addButton(withTitle: "Duplicate")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn {
                        try await select(schemes.create(css, suggested: name.stringValue))
                    }
                case 2:
                    let open = NSOpenPanel()
                    open.allowedContentTypes = [cssType]
                    guard await open.beginSheetModal(for: window) == .OK, let url = open.url else { return }
                    let imported = try schemes.read(url)
                    _ = try await web.callAsyncJavaScript("readingStyle.parse(css); return true", arguments: ["css": imported], in: nil, contentWorld: .page)
                    try await select(schemes.create(imported, suggested: url.deletingPathExtension().lastPathComponent))
                case 3:
                    let export = NSSavePanel()
                    export.allowedContentTypes = [cssType]
                    export.nameFieldStringValue = selected + ".css"
                    guard await export.beginSheetModal(for: window) == .OK, let url = export.url else { return }
                    try Data(css.utf8).write(to: url, options: .atomic)
                case 5:
                    if !ReadingSchemes.builtIns.contains(selected) { try schemes.save(css, as: selected) }
                    apply(selected, css)
                    window.sheetParent?.endSheet(window)
                default: window.sheetParent?.endSheet(window)
                }
            } catch { present(error) }
        }
    }
}
