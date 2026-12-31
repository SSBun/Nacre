import AppKit
import NacreDomain
import NacreApplication

@MainActor
final class QuickOpenPanel: NSViewController, NSSearchFieldDelegate, NSTableViewDelegate, NSTableViewDataSource {
    let search = NSSearchField()
    private let list = NSTableView()
    private let hint = NSTextField(labelWithString: "")
    private let index: QuickOpenIndex
    private var matches: [QuickOpenIndex.Match] = []
    var onFinish: ((QuickOpenIndex.Destination?) -> Void)?

    init(_ index: QuickOpenIndex) {
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 360))
        search.placeholderString = String(localized: "Search files or type # for headings")
        search.controlSize = .large
        search.font = .systemFont(ofSize: 17)
        search.delegate = self
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        list.headerView = nil
        list.backgroundColor = .clear
        list.rowHeight = 42
        list.style = .inset
        list.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: .init("match"))
        column.resizingMask = .autoresizingMask
        list.addTableColumn(column)
        list.delegate = self
        list.dataSource = self
        list.target = self
        list.action = #selector(choose)
        scroll.documentView = list
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        for child in [search, scroll, hint] as [NSView] {
            host.addSubview(child)
            child.translatesAutoresizingMaskIntoConstraints = false
            child.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14).isActive = true
            child.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -14).isActive = true
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: host.topAnchor, constant: 14),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10),
            hint.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            hint.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -10)
        ])
        view = host
        refresh()
    }

    private func refresh() {
        matches = index.matches(search.stringValue)
        list.reloadData()
        hint.stringValue = matches.isEmpty ? String(localized: "No matches") : String(localized: "↑↓ Select    ↩ Open    Esc Cancel")
        if !matches.isEmpty { select(0) }
    }

    private func select(_ proposed: Int) {
        guard !matches.isEmpty else { return }
        let row = min(matches.count - 1, max(0, proposed))
        list.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        list.scrollRowToVisible(row)
    }

    @objc private func choose() {
        guard matches.indices.contains(list.selectedRow) else { return }
        onFinish?(matches[list.selectedRow].destination)
    }

    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
    func controlTextDidChange(_ notification: Notification) { refresh() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(moveDown(_:)): select(list.selectedRow + 1)
        case #selector(moveUp(_:)): select(list.selectedRow - 1)
        case #selector(insertNewline(_:)): choose()
        case #selector(cancelOperation(_:)): onFinish?(nil)
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard matches.indices.contains(row) else { return nil }
        let match = matches[row]
        let title = NSTextField(labelWithString: match.title)
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        let detail = NSTextField(labelWithString: match.detail)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        let stack = NSStackView(views: [title, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        for label in [title, detail] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor).isActive = true
        }
        stack.toolTip = match.detail
        return stack
    }
}
