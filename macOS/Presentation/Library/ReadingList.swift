import AppKit
import NacreApplication
import NacreDomain
import struct NacreDomain.LibraryItem

/// A compact selection list that shares the gallery's query and section order.
@MainActor
final class ReadingList: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: ((LibraryDocument) -> Void)?
    var onMenu: ((LibraryDocument) -> NSMenu)?
    var loadPreview: ((LibraryDocument) async -> String)?
    func ownsDrag(_ source: Any?) -> Bool { source as? NSTableView === table }
    private let table = ReadingTable()
    private let scroll = NSScrollView()
    private let heading = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private let notice = NSTextField(wrappingLabelWithString: "")
    private var rows: [Row] = []
    private var restoring = false
    private var scope: LibraryDestination?
    private var query = ""

    private enum Row: Equatable {
        case section(String)
        case document(LibraryDocument)
    }

    var hasFocus: Bool { view.window?.firstResponder === table }
    var hasDocuments: Bool { !rows.isEmpty }

    override func loadView() {
        view = NSView()
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.lineBreakMode = .byTruncatingMiddle
        heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        count.textColor = .secondaryLabelColor
        notice.font = .systemFont(ofSize: 11)
        notice.textColor = .secondaryLabelColor
        notice.maximumNumberOfLines = 2
        let header = NSStackView(views: [heading, NSView(), count])
        header.alignment = .centerY
        let labels = NSStackView(views: [header, notice])
        labels.orientation = .vertical
        labels.alignment = .width
        labels.spacing = 4
        let column = NSTableColumn(identifier: .init("readingDocument"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.intercellSpacing = NSSize(width: 0, height: 4)
        table.focusRingType = .none
        table.setAccessibilityLabel(String(localized: "Document List"))
        table.setDraggingSourceOperationMask(.copy, forLocal: true)
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(activateRow)
        table.onReturn = { [weak self] in self?.activateRow() }
        table.onMenu = { [weak self] row in
            guard let self, let document = document(at: row) else { return nil }
            return onMenu?(document)
        }
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        table.backgroundColor = .clear
        for child in [labels, scroll] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            labels.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            labels.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            labels.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: labels.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func present(_ result: LibraryResult, location: LibraryDestination, selection: LibraryItem?, incremental: Bool = false) {
        let reset = scope != location || query != result.query
        let origin = scroll.contentView.bounds.origin
        let previous = document(at: table.selectedRow)?.item
        scope = location
        query = result.query
        heading.stringValue = result.title
        let total = result.sections.reduce(0) { $0 + $1.documents.count }
        count.stringValue = result.busy ? "…" : total.formatted()
        notice.stringValue = result.notice ?? ""
        notice.isHidden = notice.stringValue.isEmpty
        restoring = true
        let old = rows
        rows = result.sections.flatMap { section in
            let items = section.documents.map(Row.document)
            return section.title.isEmpty ? items : [.section(section.title)] + items
        }
        if incremental && !reset && old.count == rows.count {
            let changed = IndexSet(rows.indices.filter { rows[$0] != old[$0] })
            if !changed.isEmpty { table.reloadData(forRowIndexes: changed, columnIndexes: [0]) }
        } else { table.reloadData() }
        select(selection ?? (reset ? nil : previous), reveal: false)
        restoring = false
        scroll.contentView.scroll(to: reset ? .zero : origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func select(_ item: LibraryItem?, reveal: Bool = true) {
        let wasRestoring = restoring
        restoring = true
        defer { restoring = wasRestoring }
        guard let item, let row = rows.indices.first(where: { document(at: $0)?.item == item }) else {
            table.deselectAll(nil)
            return
        }
        if table.selectedRow != row { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        if reveal { table.scrollRowToVisible(row) }
    }

    func focus(openFirst: Bool = false) {
        view.window?.makeFirstResponder(table)
        guard openFirst, let row = rows.indices.first(where: { document(at: $0) != nil }) else { return }
        if table.selectedRow == -1 { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        table.scrollRowToVisible(table.selectedRow)
        activateRow()
    }

    func updateRecord(_ path: String, _ record: ReadingRecord) {
        guard isViewLoaded, let row = rows.indices.first(where: { document(at: $0)?.item.path == path }),
              var item = document(at: row) else { return }
        item.record = record
        rows[row] = .document(item)
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
    }

    private func document(at row: Int) -> LibraryDocument? {
        guard rows.indices.contains(row), case .document(let document) = rows[row] else { return nil }
        return document
    }

    @objc private func activateRow() {
        guard !restoring, let document = document(at: table.selectedRow) else { return }
        onOpen?(document)
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let item = document(at: row)?.item, let data = try? JSONEncoder().encode(item) else { return nil }
        let writer = NSPasteboardItem()
        writer.setData(data, forType: NSPasteboard.PasteboardType("com.ssbun.nacre.source"))
        return writer
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { document(at: row) == nil }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { document(at: row) != nil }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { document(at: row) == nil ? 26 : 50 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard document(at: row) != nil else { return nil }
        let id = NSUserInterfaceItemIdentifier("ReadingRow")
        let view = tableView.makeView(withIdentifier: id, owner: self) as? ReadingRow ?? ReadingRow()
        view.identifier = id
        return view
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !restoring, document(at: table.selectedRow)?.item.isDirectory == false { activateRow() }
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .section(let title):
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return label
        case .document(let document):
            let cell = table.makeView(withIdentifier: ReadingCell.id, owner: self) as? ReadingCell ?? ReadingCell()
            cell.configure(document, preview: loadPreview)
            return cell
        }
    }
}

private final class ReadingTable: NSTableView {
    var onReturn: (() -> Void)?
    var onMenu: ((Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if [36, 76].contains(event.keyCode) { onReturn?() }
        else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?(row(at: convert(event.locationInWindow, from: nil)))
    }
}

private final class ReadingRow: NSTableRowView {
    private var hoverArea: NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        hovered = window.map { $0.isKeyWindow && visibleRect.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func drawBackground(in dirtyRect: NSRect) {
        if hovered && !isSelected && window?.isKeyWindow == true { fill(.quaternaryLabelColor) }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        fill(isEmphasized ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
    }

    private func fill(_ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 2), xRadius: 8, yRadius: 8).fill()
    }
}

private final class ReadingCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("ReadingCell")
    private let title = NSTextField(labelWithString: "")
    private let summary = NSTextField(labelWithString: "")
    private let metadata = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private var task: Task<Void, Never>?

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.id
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        textField = title
        summary.font = .systemFont(ofSize: 12)
        icon.imageScaling = .scaleProportionallyUpOrDown
        metadata.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        for field in [summary, metadata] { field.lineBreakMode = .byTruncatingTail }
        for child in [icon, title, summary, metadata] {
            child.translatesAutoresizingMaskIntoConstraints = false
            child.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(child)
        }
        metadata.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 19),
            icon.heightAnchor.constraint(equalToConstant: 19),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            title.trailingAnchor.constraint(equalTo: metadata.leadingAnchor, constant: -8),
            summary.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            summary.trailingAnchor.constraint(equalTo: metadata.trailingAnchor),
            summary.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            metadata.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            metadata.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor)
        ])
        updateColors()
    }

    required init?(coder: NSCoder) { nil }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { updateColors() } }

    private func updateColors() {
        let selected = backgroundStyle == .emphasized
        title.textColor = selected ? .alternateSelectedControlTextColor : .labelColor
        summary.textColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
        metadata.textColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
        icon.contentTintColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
    }

    func configure(_ document: LibraryDocument, preview: ((LibraryDocument) async -> String)?) {
        task?.cancel()
        title.stringValue = document.item.title
        icon.image = LibraryInk.image(document.symbol)
        if let bytes = document.byteCount, document.kind != "markdown" {
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            summary.stringValue = "\(document.shortType) · \(size)"
        } else {
            summary.stringValue = document.directoryName
        }
        metadata.stringValue = document.modified.map { date in
            let calendar = Calendar.current
            if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
            if calendar.isDate(date, equalTo: Date(), toGranularity: .year) { return date.formatted(.dateTime.month(.abbreviated).day()) }
            return date.formatted(date: .numeric, time: .omitted)
        } ?? ""
        toolTip = document.readingDetail
        if let badge = document.readingBadge {
            metadata.stringValue = badge
            if let chapter = document.record?.chapter {
                summary.stringValue = chapter
                return
            }
        }
        guard let preview, document.kind == "markdown" else { return }
        task = Task { [weak self] in
            let text = await preview(document)
            guard !Task.isCancelled, !text.isEmpty else { return }
            let inline = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
            let plain = inline.map { String($0.characters) } ?? text
            self?.summary.stringValue = plain.isEmpty ? text : plain
        }
    }
}
