import AppKit
import NacreApplication
import NacreDomain
import struct NacreDomain.LibraryItem

@MainActor
final class LibraryFileMenu {
    var submit: ((LibraryFileRequest) -> Void)?
    var report: ((String) -> Void)?

    func append(to menu: NSMenu, item: LibraryItem, includeTrash: Bool = true) {
        menu.addItem(.separator())
        if item.isDirectory {
            menu.command(String(localized: "New Folder…")) { [weak self] in self?.name(item, action: .newFolder) }
            menu.command(String(localized: "New Markdown File…")) { [weak self] in self?.name(item, action: .newMarkdown) }
        }
        menu.command(String(localized: "Rename…")) { [weak self] in self?.name(item, action: .move) }
        menu.command(String(localized: "Duplicate…")) { [weak self] in self?.name(item, action: .copy) }
        for copy in [false, true] {
            menu.command(copy ? String(localized: "Copy to…") : String(localized: "Move to…")) { [weak self] in
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.directoryURL = item.url.deletingLastPathComponent()
                panel.prompt = String(localized: "Choose Folder")
                guard panel.runModal() == .OK, let parent = panel.url else { return }
                guard let canonical = parent.libraryCanonicalURL else {
                    self?.report?(String(localized: "The item changed. Please try again."))
                    return
                }
                self?.transfer(item, to: canonical, copy: copy)
            }
        }
        guard includeTrash else { return }
        menu.addItem(.separator())
        menu.command(String(localized: "Move to Trash…")) { [weak self] in self?.trash(item) }
    }

    func create(in directory: LibraryItem, markdown: Bool) {
        guard directory.isDirectory else { return }
        name(directory, action: markdown ? .newMarkdown : .newFolder)
    }

    func trash(_ item: LibraryItem) { request(.trash, item, nil, nil) }

    func transfer(_ item: LibraryItem, to parent: URL, copy: Bool) {
        request(copy ? .copy : .move, item, parent, item.url.lastPathComponent)
    }

    private func name(_ item: LibraryItem, action: LibraryFileAction) {
        let alert = NSAlert()
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        let creating = action == .newFolder || action == .newMarkdown
        let parent = creating ? item.url : item.url.deletingLastPathComponent()
        switch action {
        case .newFolder: alert.messageText = String(localized: "New Folder…")
        case .newMarkdown: alert.messageText = String(localized: "New Markdown File…")
        case .move:
            alert.messageText = String(localized: "Rename…")
            field.stringValue = item.url.lastPathComponent
        case .copy:
            alert.messageText = String(localized: "Duplicate…")
            let ext = item.isDirectory ? "" : item.url.pathExtension
            let base = ext.isEmpty ? item.url : item.url.deletingPathExtension()
            field.stringValue = base.lastPathComponent + String(localized: " copy") + (ext.isEmpty ? "" : "." + ext)
        case .trash: return
        }
        field.placeholderString = String(localized: "Name")
        alert.informativeText = parent.path
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: String(localized: "Continue"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if action == .newMarkdown, !name.isEmpty, name != ".", name != "..",
           !["md", "markdown"].contains((name as NSString).pathExtension.lowercased()) { name += ".md" }
        request(action, item, parent, name)
    }

    private func request(_ action: LibraryFileAction, _ item: LibraryItem, _ parent: URL?, _ name: String?) {
        do { submit?(try LibraryFileRequest(action, item: item, parent: parent, name: name)) }
        catch { report?(error.localizedDescription) }
    }

    func confirm(_ request: LibraryFileRequest) -> Bool {
        let panel = NSAlert()
        switch request.action {
        case .trash: panel.messageText = String(localized: "Move to Trash?")
        case .copy: panel.messageText = String(localized: "Copy this item?")
        case .move: panel.messageText = String(localized: "Move or rename this item?")
        case .newFolder: panel.messageText = String(localized: "Create this folder?")
        case .newMarkdown: panel.messageText = String(localized: "Create this Markdown file?")
        }
        panel.informativeText = request.source.path + (request.destination.map { "\n→ " + $0.path } ?? "")
        let trash = request.action == .trash
        panel.addButton(withTitle: trash ? String(localized: "Move to Trash") : String(localized: "Confirm")).hasDestructiveAction = trash
        panel.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        return panel.runModal() == .alertFirstButtonReturn
    }
}
