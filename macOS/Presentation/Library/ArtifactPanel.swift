import AppKit
import NacreDomain

@MainActor
final class ArtifactPanel: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var onQuery: ((Int, String) -> Void)?
    var onOpen: ((Int) -> Void)?
    var onSkim: ((Int) -> Void)?
    var onDismissItem: ((Int) -> Void)?
    var onClose: (() -> Void)?

    private var rows = [ArtifactRow]()
    private let search = NSSearchField()
    private let table = NSTableView()
    private let tabs = NSSegmentedControl(labels: [
        String(localized: "Home"), String(localized: "Inbox"),
        String(localized: "Updated"), String(localized: "Skim")
    ], trackingMode: .selectOne, target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private var actions = [NSButton]()

    override func loadView() {
        let size = NSSize(width: 740, height: 480)
        view = NSView(frame: NSRect(origin: .zero, size: size))
        preferredContentSize = size
        tabs.target = self
        tabs.action = #selector(switchTab)
        tabs.selectedSegment = 0
        search.placeholderString = String(localized: "Search all")
        search.delegate = self
        search.sendsSearchStringImmediately = true

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        table.headerView = nil
        table.rowHeight = 60
        table.usesAlternatingRowBackgroundColors = true
        table.addTableColumn(NSTableColumn(identifier: .init("artifact")))
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openRow)
        scroll.documentView = table

        func button(_ title: String, _ action: Selector) -> NSButton {
            NSButton(title: title, target: self, action: action)
        }
        let primary = button(String(localized: "Open"), #selector(openRow))
        primary.keyEquivalent = "\r"
        let close = button(String(localized: "Close"), #selector(closePanel))
        close.keyEquivalent = "\u{1b}"
        actions = [button(String(localized: "Mark Reviewed"), #selector(review)),
                   button(String(localized: "Skim"), #selector(skim)), primary]
        updateActions()
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [tabs, search])
        let footer = NSStackView(views: [status, close] + actions)
        search.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for item in [header, scroll, footer] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
            item.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18).isActive = true
            item.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18).isActive = true
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18)
        ])
    }

    func show(_ rows: [ArtifactRow], status: String) {
        _ = view
        table.deselectAll(nil)
        self.rows = rows
        self.status.stringValue = status
        if let column = table.tableColumns.first { column.width = table.bounds.width }
        table.reloadData()
        if !rows.isEmpty {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        updateActions()
    }

    func select(_ segment: Int) {
        _ = view
        tabs.selectedSegment = segment
        search.stringValue = ""
        table.deselectAll(nil)
    }

    @objc private func switchTab() {
        select(tabs.selectedSegment)
        onQuery?(tabs.selectedSegment, "")
    }

    func controlTextDidChange(_ notification: Notification) {
        table.deselectAll(nil)
        onQuery?(tabs.selectedSegment, search.stringValue)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let item = rows[row]
        let title = NSTextField(labelWithString: item.title)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        let detail = NSTextField(wrappingLabelWithString: item.detail)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.maximumNumberOfLines = 2
        let cell = NSStackView(views: [title, detail])
        cell.orientation = .vertical
        cell.alignment = .leading
        cell.spacing = 2
        for label in [title, detail] {
            label.widthAnchor.constraint(equalTo: cell.widthAnchor).isActive = true
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateActions() }

    private func updateActions() {
        for button in actions { button.isEnabled = rows.indices.contains(table.selectedRow) }
    }

    private func performRow(_ action: ((Int) -> Void)?) {
        let index = table.selectedRow
        if rows.indices.contains(index) { action?(index) }
    }

    @objc private func openRow() { performRow(onOpen) }
    @objc private func skim() { performRow(onSkim) }
    @objc private func review() { performRow(onDismissItem) }
    @objc private func closePanel() { onClose?() }
}
