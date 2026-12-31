import AppKit
import NacreDomain
import NacreApplication

@MainActor
final class DocumentTagsPanel: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let sidebar: LibrarySidebar
    private let path: String
    private let search = NSSearchField()
    private let table = NSTableView()
    private let empty = NSTextField(labelWithString: "")
    private var matches: [LibraryTag] = []
    var close: (() -> Void)?

    init(sidebar: LibrarySidebar, path: String) {
        self.sidebar = sidebar
        self.path = path
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 282, height: 292))
        search.placeholderString = String(localized: "Search Tags")
        search.setAccessibilityLabel(String(localized: "Search Tags"))
        search.delegate = self
        table.addTableColumn(NSTableColumn(identifier: .init("tag")))
        table.headerView = nil
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = 30
        table.style = .inset
        table.backgroundColor = .clear
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(toggle)
        table.setAccessibilityLabel(String(localized: "Tags"))
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        empty.textColor = .secondaryLabelColor
        let create = NSButton(title: String(localized: "New Tag…"), target: self, action: #selector(newTag))
        let manage = NSPopUpButton(frame: .zero, pullsDown: true)
        manage.addItem(withTitle: String(localized: "Manage Tags…"))
        for tag in sidebar.organization.tags {
            let item = NSMenuItem(title: tag.name, action: nil, keyEquivalent: "")
            item.image = LibraryPalette.dot(tag.color)
            item.submenu = sidebar.manageTag(tag.id)
            manage.menu?.addItem(item)
        }
        manage.isEnabled = !sidebar.organization.tags.isEmpty
        let actions = NSStackView(views: [create, NSView(), manage])
        for child in [search, scroll, actions] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(child)
            child.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 12).isActive = true
            child.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -12).isActive = true
        }
        empty.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(empty)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: host.topAnchor, constant: 12),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -8),
            actions.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -12),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
        view = host
        refresh()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(search)
    }

    private func refresh() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = sidebar.organization.tags.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        empty.stringValue = query.isEmpty ? String(localized: "No tags yet") : String(localized: "No matches")
        empty.isHidden = !matches.isEmpty
        table.reloadData()
        if !matches.isEmpty { select(0) }
    }

    private func select(_ index: Int) {
        guard matches.indices.contains(index) else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    @objc private func newTag() {
        close?()
        sidebar.editTag(path: path, suggestedName: search.stringValue)
    }

    @objc private func toggle() {
        let row = table.selectedRow
        guard matches.indices.contains(row) else { return }
        let tag = matches[row]
        sidebar.assign([path], to: tag.id, remove: tag.paths.contains(path))
        refresh()
        select(row)
    }

    func controlTextDidChange(_ notification: Notification) { refresh() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(moveDown(_:)): select(table.selectedRow + 1)
        case #selector(moveUp(_:)): select(table.selectedRow - 1)
        case #selector(insertNewline(_:)): matches.isEmpty ? newTag() : toggle()
        case #selector(cancelOperation(_:)): close?()
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let tag = matches[row]
        let name = NSTextField(labelWithString: tag.name)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let cell = NSStackView(views: [NSImageView(image: LibraryPalette.dot(tag.color)), name, NSView()])
        cell.toolTip = tag.name
        if tag.paths.contains(path), let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: String(localized: "Assigned")) {
            cell.addArrangedSubview(NSImageView(image: check))
        }
        return cell
    }
}
