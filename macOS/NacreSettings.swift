import AppKit

@MainActor
final class NacreSettings: NSWindowController {
    private let store: LibraryStore
    private let onChange: () -> Void
    private let fonts = NSPopUpButton()
    private let appearance = NSPopUpButton()
    private let width = NSPopUpButton()
    private let size = NSTextField(string: "")
    private let leading = NSTextField(string: "")
    private let restore = NSButton(checkboxWithTitle: String(localized: "Restore open documents at launch"), target: nil, action: nil)
    private let reduced = NSButton(checkboxWithTitle: String(localized: "Use an opaque sidebar"), target: nil, action: nil)

    init(store: LibraryStore, onChange: @escaping () -> Void) {
        self.store = store
        self.onChange = onChange
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = String(localized: "Nacre Settings")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
        setup(window)
        refreshControls()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        refreshControls()
        super.showWindow(sender)
    }

    private func setup(_ window: NSWindow) {
        let description = NSTextField(wrappingLabelWithString: String(localized: "Reading preferences apply to the document content."))
        description.textColor = .secondaryLabelColor
        let rows: [(String, NSView)] = [
            (String(localized: "Appearance"), appearance), (String(localized: "Reading Font"), fonts),
            (String(localized: "Font Size (14–28)"), size), (String(localized: "Line Height (1.40–2.40)"), leading),
            (String(localized: "Reading Width"), width)
        ]
        let grid = NSGridView(views: rows.map { [NSTextField(labelWithString: $0.0), $0.1] })
        grid.rowSpacing = 11
        grid.columnSpacing = 18
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        let stack = NSStackView(views: [description, grid, restore, reduced])
        stack.orientation = .vertical
        stack.spacing = 17
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        window.contentView = content
        content.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
                                     stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
                                     stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24)])
        size.widthAnchor.constraint(equalToConstant: 80).isActive = true
        leading.widthAnchor.constraint(equalToConstant: 80).isActive = true
        fonts.widthAnchor.constraint(lessThanOrEqualToConstant: 236).isActive = true
        configure(appearance, [(String(localized: "Follow System"), "system"), (String(localized: "Light"), "light"), (String(localized: "Dark"), "dark")])
        configure(width, [(String(localized: "Reading Column"), "fixed"), (String(localized: "Full Width"), "full")])
        configure(fonts, [(String(localized: "Theme Default"), "theme"), (String(localized: "System"), "system"),
                          (String(localized: "Serif"), "serif")] + NSFontManager.shared.availableFontFamilies.map { ($0, "installed:\($0)") })
        for control in [fonts, appearance, width, size, leading, restore, reduced] {
            control.target = self
            control.action = #selector(save(_:))
        }
        for (name, control) in rows { control.setAccessibilityLabel(name) }
        size.delegate = self
        leading.delegate = self
    }

    private func configure(_ popup: NSPopUpButton, _ options: [(String, String)]) {
        for option in options {
            let item = NSMenuItem(title: option.0, action: nil, keyEquivalent: "")
            item.representedObject = option.1
            popup.menu?.addItem(item)
        }
    }

    private func refreshControls() {
        let prefs = store.state.preferences
        for (button, key) in [(fonts, prefs.font), (appearance, prefs.appearance), (width, prefs.readingWidth)] {
            if let item = button.itemArray.first(where: { $0.representedObject as? String == key }) { button.select(item) }
        }
        size.stringValue = prefs.fontSize.formatted(.number.precision(.fractionLength(0...1)))
        leading.stringValue = prefs.lineHeight.formatted(.number.precision(.fractionLength(2)))
        restore.state = prefs.restoreSession ? .on : .off
        reduced.state = prefs.reduceTransparency ? .on : .off
    }

    @objc private func save(_ sender: NSControl) {
        store.update { state in
            let value = (sender as? NSPopUpButton)?.selectedItem?.representedObject as? String
            switch sender {
            case fonts: state.preferences.font = value ?? state.preferences.font
            case appearance: state.preferences.appearance = value ?? state.preferences.appearance
            case width: state.preferences.readingWidth = value ?? state.preferences.readingWidth
            case size: state.preferences.fontSize = localizedNumber(size.stringValue) ?? state.preferences.fontSize
            case leading: state.preferences.lineHeight = localizedNumber(leading.stringValue) ?? state.preferences.lineHeight
            case restore: state.preferences.restoreSession = restore.state == .on
            case reduced: state.preferences.reduceTransparency = reduced.state == .on
            default: break
            }
            state.preferences.normalize()
        }
        refreshControls()
        onChange()
    }

    private func localizedNumber(_ value: String) -> Double? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.number(from: value)?.doubleValue ?? Double(value)
    }
}

extension NacreSettings: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ notification: Notification) {
        if let input = notification.object as? NSTextField { save(input) }
    }
}
