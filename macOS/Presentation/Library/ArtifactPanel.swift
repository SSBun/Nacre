import AppKit
import NacreDomain

@MainActor
private final class ArtifactTable: NSTableView {
    var navigate: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let previous = selectedRow
        super.keyDown(with: event)
        if selectedRow != previous { navigate?() }
    }
}

@MainActor
final class ArtifactPanel: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var embedded = false
    private let category = NSTextField(labelWithString: "")
    var hasFocus: Bool { table.window?.firstResponder === table }
    func focusSearch() { search.window?.makeFirstResponder(search) }

    var onCategory: ((Int) -> Void)?
    func applyCategory(_ scope: Int) {
        returnToList = nil
        select(scope)
        onCategory?(scope)
    }

    var onQuery: ((Int, String) -> Void)?
    var onOpen: ((Int) -> Void)?
    var onSkim: ((Int) -> Void)?
    var onDismissItem: ((Int) -> Void)?
    var onClose: (() -> Void)?

    private var rows = [ArtifactRow]()
    let search = NSSearchField()
    let filterButton = NSButton()
    var filters = ArtifactFilters()
    var roots: [String] = []
    private let notice = NSTextField(wrappingLabelWithString: "")
    private let table = ArtifactTable()
    private var returnToList: (Int, String, ArtifactFilters)?
    private static var tabTitles: [String] {
        [String(localized: "Home"), String(localized: "Inbox"), String(localized: "Updated"), String(localized: "Skim")]
    }
    let tabs = NSSegmentedControl(labels: ArtifactPanel.tabTitles, trackingMode: .selectOne, target: nil, action: nil)
    private weak var closeButton: NSButton?

    func refreshLanguage() {
        for (index, title) in Self.tabTitles.enumerated() { tabs.setLabel(title, forSegment: index) }
        if tabs.selectedSegment >= 0 { category.stringValue = tabs.label(forSegment: tabs.selectedSegment) ?? "" }
        search.placeholderString = String(localized: "Search all")
        updateFilterIcon()
        guard let closeButton else { return }
        let titles = [String(localized: "Close"), String(localized: "Mark Reviewed"), String(localized: "Skim"), String(localized: "Open")]
        for (button, title) in zip([closeButton] + actions, titles) {
            button.title = title
            button.toolTip = title
            button.setAccessibilityLabel(title)
        }
    }
    private let status = NSTextField(labelWithString: "")
    private var actions = [NSButton]()

    override func loadView() {
        let size = NSSize(width: 740, height: 480)
        view = NSView(frame: NSRect(origin: .zero, size: size))
        if !embedded { preferredContentSize = size }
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
        table.usesAlternatingRowBackgroundColors = !embedded
        if embedded {
            scroll.borderType = .noBorder
            table.style = .inset
            table.rowHeight = 74
            table.action = #selector(openRow)
            table.navigate = { [weak self] in self?.openRow() }
        }
        table.addTableColumn(NSTableColumn(identifier: .init("artifact")))
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.delegate = self
        table.dataSource = self
        table.target = self
        if !embedded { table.doubleAction = #selector(openRow) }
        scroll.documentView = table

        func button(_ title: String, _ action: Selector) -> NSButton {
            NSButton(title: title, target: self, action: action)
        }
        let primary = button(String(localized: "Open"), #selector(openRow))
        primary.keyEquivalent = "\r"
        let close = button(String(localized: "Close"), #selector(closePanel))
        closeButton = close
        close.keyEquivalent = "\u{1b}"
        actions = [button(String(localized: "Mark Reviewed"), #selector(review)),
                   button(String(localized: "Skim"), #selector(skim)), primary]
        updateActions()
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        filterButton.isBordered = false
        filterButton.target = self
        filterButton.action = #selector(chooseFilter)
        filterButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        filterButton.heightAnchor.constraint(equalToConstant: 24).isActive = true
        filterButton.imageScaling = .scaleProportionallyUpOrDown
        updateFilterIcon()
        let bar = NSStackView(views: [search, filterButton])
        bar.spacing = 4
        let header = NSStackView(views: embedded ? [bar] : [tabs, bar])
        if embedded {
            category.font = .systemFont(ofSize: 13, weight: .semibold)
            category.lineBreakMode = .byTruncatingTail
            category.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            header.orientation = .vertical
            header.alignment = .leading
            header.insertArrangedSubview(category, at: 0)
            bar.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
            for (button, symbol) in zip([close] + actions, ["xmark", "checkmark.circle", "text.alignleft", "arrow.right"]) {
                button.toolTip = button.title
                button.setAccessibilityLabel(button.title)
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: button.title)
                button.imagePosition = .imageOnly
                button.bezelStyle = .accessoryBarAction
                button.keyEquivalent = ""
            }
        }
        let footer = NSStackView(views: [status, close] + actions)
        search.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for item in [header, scroll, footer] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
            let edge = view.safeAreaLayoutGuide
            let inset: CGFloat = embedded && item === scroll ? 0 : 12
            item.leadingAnchor.constraint(equalTo: edge.leadingAnchor, constant: inset).isActive = true
            item.trailingAnchor.constraint(equalTo: edge.trailingAnchor, constant: -inset).isActive = true
        }
        if embedded {
            notice.translatesAutoresizingMaskIntoConstraints = false
            notice.textColor = .secondaryLabelColor
            notice.alignment = .center
            view.addSubview(notice)
            NSLayoutConstraint.activate([
                notice.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
                notice.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 14),
                notice.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -14)
            ])
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18)
        ])
    }

    var selectedIndex: Int { table.selectedRow }
    func show(_ rows: [ArtifactRow], status: String, selection: Int? = 0) {
        _ = view
        table.deselectAll(nil)
        self.rows = rows
        notice.stringValue = status
        notice.isHidden = !rows.isEmpty
        self.status.toolTip = status
        self.status.stringValue = embedded && rows.isEmpty ? "" : status
        if !embedded, let column = table.tableColumns.first { column.width = table.bounds.width }
        table.reloadData()
        if let selected = selection, rows.indices.contains(selected) {
            table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
            table.scrollRowToVisible(selected)
        }
        updateActions()
    }

    func select(_ segment: Int) {
        _ = view
        if embedded, segment == 3, tabs.selectedSegment != 3 {
            returnToList = (tabs.selectedSegment, search.stringValue, filters)
        }
        tabs.selectedSegment = segment
        category.stringValue = tabs.label(forSegment: segment) ?? ""
        search.stringValue = ""
        table.deselectAll(nil)
    }

    @objc private func switchTab() {
        select(tabs.selectedSegment)
        onQuery?(tabs.selectedSegment, "")
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard embedded, !textView.hasMarkedText(), !rows.isEmpty else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
            table.window?.makeFirstResponder(table)
            openRow()
            return true
        default: return false
        }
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
        let terms = search.stringValue.split(whereSeparator: \.isWhitespace)
        if !terms.isEmpty {
            for label in [title, detail] {
                let value = NSMutableAttributedString(attributedString: label.attributedStringValue)
                let text = value.string as NSString
                for term in terms {
                    var start = 0
                    while start < text.length {
                        let range = text.range(of: String(term), options: .caseInsensitive,
                                               range: NSRange(location: start, length: text.length - start))
                        guard range.location != NSNotFound, range.length > 0 else { break }
                        value.addAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.44), range: range)
                        start = NSMaxRange(range)
                    }
                }
                label.attributedStringValue = value
            }
        }
        if let preview = item.preview {
            Task { [weak detail] in
                let text = await preview()
                if !text.isEmpty { detail?.stringValue = text }
            }
        }
        let cell = NSStackView(views: [title, detail])
        cell.orientation = .vertical
        cell.alignment = .leading
        cell.spacing = embedded ? 4 : 2
        for label in [title, detail] {
            label.widthAnchor.constraint(equalTo: cell.widthAnchor).isActive = true
        }
        guard embedded else { return cell }
        let container = NSView()
        cell.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(cell)
        NSLayoutConstraint.activate([
            cell.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            cell.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            cell.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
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
    @objc private func closePanel() {
        if let (segment, text, priorFilters) = returnToList {
            filters = priorFilters
            updateFilterIcon()
            returnToList = nil
            select(segment)
            search.stringValue = text
            onQuery?(segment, text)
        } else { onClose?() }
    }
}
