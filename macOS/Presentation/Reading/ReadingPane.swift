import AppKit
import NacreDomain

@MainActor
final class ReadingPane: NSViewController {
    var onFind: ((String, Bool) -> Void)?
    var findStatus = "" {
        didSet {
            findFeedback.stringValue = findStatus
            findFeedback.isHidden = findStatus.isEmpty
        }
    }

    private let findField = NSSearchField()
    private let findFeedback = NSTextField(labelWithString: "")
    private lazy var findPanel = makeFindPanel()
    private weak var readerView: NSView?
    private var editor: NSViewController?
    private weak var previousResponder: NSResponder?
    private var dismissMonitor: Any?

    deinit {
        if let dismissMonitor { NSEvent.removeMonitor(dismissMonitor) }
    }

    override func loadView() { view = NSView() }

    func install(_ reader: NSView) {
        readerView = reader
        reader.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(reader)
        view.addSubview(findPanel, positioned: .above, relativeTo: reader)
        let preferredWidth = findPanel.widthAnchor.constraint(equalToConstant: 330)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            reader.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            reader.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            reader.topAnchor.constraint(equalTo: view.topAnchor),
            reader.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            findPanel.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            findPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            findPanel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            preferredWidth
        ])
    }

    /// Shows an editor in the document area and retains the existing reader for preview.
    func showEditor(_ editor: NSViewController?) {
        guard self.editor !== editor else { return }
        closeFind()
        self.editor?.view.removeFromSuperview()
        self.editor?.removeFromParent()
        self.editor = editor
        readerView?.isHidden = editor != nil
        guard let editor else { return }
        addChild(editor)
        let surface = editor.view
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface, positioned: .below, relativeTo: findPanel)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.topAnchor.constraint(equalTo: view.topAnchor),
            surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func openFind() {
        guard let window = view.window else { return }
        if findPanel.isHidden {
            previousResponder = window.firstResponder
            findPanel.isHidden = false
            dismissMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                if let panelWindow = self.findPanel.window,
                   event.window !== panelWindow || !self.findPanel.bounds.contains(self.findPanel.convert(event.locationInWindow, from: nil)) {
                    self.closeFind()
                }
                return event
            }
        }
        window.makeFirstResponder(findField)
    }

    @objc func closeFind() {
        guard !findPanel.isHidden else { return }
        if let dismissMonitor {
            NSEvent.removeMonitor(dismissMonitor)
            self.dismissMonitor = nil
        }
        findPanel.isHidden = true
        view.window?.makeFirstResponder(previousResponder)
        previousResponder = nil
        findField.stringValue = ""
        findStatus = ""
        onFind?("", false)
    }

    func findNext(_ backwards: Bool) { onFind?(findField.stringValue, backwards) }

    private var findButtons: [(NSButton, String.LocalizationValue)] = []

    func refreshLanguage() {
        findField.placeholderString = String(localized: "Find in document")
        findField.setAccessibilityLabel(String(localized: "Find in Document"))
        for (button, key) in findButtons {
            button.toolTip = String(localized: key)
            button.setAccessibilityLabel(button.toolTip)
        }
    }

    private func makeFindPanel() -> NSVisualEffectView {
        findField.target = self
        findField.action = #selector(searchDocument)
        findField.delegate = self
        findField.sendsSearchStringImmediately = false
        findField.sendsWholeSearchString = true
        findField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        findFeedback.font = .systemFont(ofSize: 11)
        findFeedback.textColor = .secondaryLabelColor
        findFeedback.lineBreakMode = .byTruncatingTail
        findFeedback.isHidden = true
        let buttons = NSStackView(views: [
            findField,
            button("chevron.up", "Previous Match", #selector(previousMatch)),
            button("chevron.down", "Next Match", #selector(nextMatch)),
            button("xmark", "Close Find", #selector(closeFind))
        ])
        refreshLanguage()
        buttons.alignment = .centerY
        buttons.spacing = 6
        let stack = NSStackView(views: [buttons, findFeedback])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let panel = NSVisualEffectView()
        panel.material = .popover
        panel.blendingMode = .withinWindow
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 12
        panel.layer?.masksToBounds = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.isHidden = true
        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: panel.topAnchor),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor)
        ])
        return panel
    }

    @objc private func searchDocument() { findNext(false) }
    @objc private func previousMatch() { findNext(true) }
    @objc private func nextMatch() { findNext(false) }

    private func button(_ icon: String, _ title: String.LocalizationValue, _ action: Selector) -> NSButton {
        let control = NSButton()
        control.image = LibraryInk.image(icon)
        control.imagePosition = .imageOnly
        control.target = self
        control.action = action
        control.bezelStyle = .rounded
        control.controlSize = .small
        control.widthAnchor.constraint(equalToConstant: 28).isActive = true
        findButtons.append((control, title))
        return control
    }
}

extension ReadingPane: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { closeFind(); return true }
        return false
    }
}
