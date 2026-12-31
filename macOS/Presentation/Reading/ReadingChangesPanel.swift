import AppKit
import NacreDomain
import NacreApplication

@MainActor
final class ReadingChangesPanel: NSObject {
    enum Action { case close, jump(ReadingChanges.Change), acknowledge }

    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 412),
                                styleMask: [.titled], backing: .buffered, defer: false)
    private let picker = NSPopUpButton()
    private let scroll = NSTextView.scrollableTextView()
    private let jump = NSButton(title: String(localized: "Show in Document"), target: nil, action: nil)
    private let changes: [ReadingChanges.Change]
    private var result = Action.close

    init(_ comparison: ReadingChanges) {
        changes = comparison.changes
        super.init()
        panel.title = String(localized: "Changes Since Last Read")
        let title = NSTextField(labelWithString: (comparison.path as NSString).lastPathComponent)
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        title.frame = NSRect(x: 20, y: 371, width: 500, height: 23)
        picker.frame = NSRect(x: 16, y: 333, width: 508, height: 30)
        picker.target = self
        picker.action = #selector(selectChange)
        picker.setAccessibilityLabel(String(localized: "Changes Since Last Read"))
        for (i, change) in changes.enumerated() {
            let kind = change.removed ? String(localized: "Removed") :
                (change.before.isEmpty ? String(localized: "Added") : String(localized: "Changed"))
            picker.addItem(withTitle: "\(i + 1) / \(changes.count)    ·    \(kind)    ·    \(change.section.title.prefix(80))")
        }
        scroll.frame = NSRect(x: 20, y: 64, width: 500, height: 260)
        scroll.borderType = .bezelBorder
        let close = NSButton(title: String(localized: "Close"), target: self, action: #selector(dismiss))
        close.keyEquivalent = "\u{1b}"
        let read = NSButton(title: String(localized: "Mark All as Read"), target: self, action: #selector(mark))
        read.toolTip = String(localized: "Use this document version for future comparisons.")
        jump.target = self
        jump.action = #selector(reveal)
        for button in [close, read, jump] { button.sizeToFit() }
        close.setFrameOrigin(NSPoint(x: 14, y: 15))
        read.setFrameOrigin(NSPoint(x: 526 - read.frame.width, y: 15))
        jump.setFrameOrigin(NSPoint(x: read.frame.minX - jump.frame.width - 4, y: 15))
        for view in [title, picker, scroll, close, read, jump] as [NSView] { panel.contentView?.addSubview(view) }
        selectChange()
    }

    func present(in window: NSWindow, completion: @escaping (Action) -> Void) {
        window.beginSheet(panel) { [self] _ in completion(result) }
    }

    @objc private func selectChange() {
        guard let text = scroll.documentView as? NSTextView else { return }
        let change = changes[picker.indexOfSelectedItem]
        jump.isEnabled = !change.removed && (change.section.page != nil || change.section.heading != nil || !change.after.isEmpty)
        text.isEditable = false
        text.textContainerInset = NSSize(width: 12, height: 12)
        let output = NSMutableAttributedString()
        func append(_ label: String, _ value: String, _ color: NSColor) {
            output.append(NSAttributedString(string: label + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: color
            ]))
            output.append(NSAttributedString(string: value + "\n\n", attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor,
                .backgroundColor: color.withAlphaComponent(0.10)
            ]))
        }
        if !change.before.isEmpty { append(String(localized: "− Previous"), change.before, .systemRed) }
        if !change.removed { append(String(localized: "+ Current"), change.after, .systemGreen) }
        text.textStorage?.setAttributedString(output)
        text.scrollToBeginningOfDocument(nil)
    }

    @objc private func dismiss() { panel.sheetParent?.endSheet(panel) }
    @objc private func mark() { result = .acknowledge; dismiss() }
    @objc private func reveal() { result = .jump(changes[picker.indexOfSelectedItem]); dismiss() }
}
