import AppKit

/// Edits only on Return. Losing focus or pressing Escape restores the original name.
final class SidebarNameField: NSTextField, NSTextFieldDelegate {
    private var original = ""
    private var submit: ((String) -> Void)?

    func beginRename(_ name: String, submit: @escaping (String) -> Void) {
        guard self.submit == nil, let window else { return }
        original = stringValue
        self.submit = submit
        stringValue = name
        isEditable = true
        isSelectable = true
        isBezeled = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        delegate = self
        guard window.makeFirstResponder(self) else { finish(commit: false); return }
        currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)) || command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        let name = textView.string
        delegate = nil
        abortEditing()
        stringValue = name
        if let outline = enclosingScrollView?.documentView as? NSOutlineView { window?.makeFirstResponder(outline) }
        finish(commit: command == #selector(NSResponder.insertNewline(_:)))
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        let movement = notification.userInfo?["NSTextMovement"] as? NSNumber
        finish(commit: movement?.intValue == NSTextMovement.return.rawValue)
    }

    private func finish(commit: Bool) {
        guard let submit else { return }
        self.submit = nil
        delegate = nil
        let proposed = stringValue
        stringValue = original
        isEditable = false
        isSelectable = false
        isBezeled = false
        drawsBackground = false
        if commit, proposed != original { submit(proposed) }
    }
}
