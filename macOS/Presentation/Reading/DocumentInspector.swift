import AppKit
import UniformTypeIdentifiers
import NacreDomain
import NacreApplication

@MainActor
final class DocumentInspector: NSViewController {
    var onSelectHeading: ((String) -> Void)?
    var onChangeTab: (() -> Void)?
    var onSelectFileInfo: (() -> Void)?

    private let tabs = NSSegmentedControl(labels: [String(localized: "Contents"), String(localized: "File Info")],
                                          trackingMode: .selectOne, target: nil, action: nil)
    private let outline = NSTableView()
    private let outlineScroll = NSScrollView()
    private let infoScroll = NSScrollView()
    private let outlineStatus = NSTextField(wrappingLabelWithString: String(localized: "No document outline available."))
    private let infoStatus = NSTextField(wrappingLabelWithString: String(localized: "Open a document to see its file info."))
    private var headings: [DocumentHeading] = []
    private var infoValues: [NSTextField] = []
    private var hasFileInfo = false

    var showsFileInfo: Bool { tabs.selectedSegment == 1 }

    override func loadView() {
        view = NSView()
        tabs.target = self
        tabs.action = #selector(changeTab)
        tabs.segmentStyle = .rounded
        tabs.selectedSegment = 0
        tabs.setAccessibilityLabel(String(localized: "Document Sidebar"))
        configureOutline()
        configureFileInfo()

        for scroll in [outlineScroll, infoScroll] {
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.automaticallyAdjustsContentInsets = false
        }
        for status in [outlineStatus, infoStatus] {
            status.alignment = .center
            status.textColor = .secondaryLabelColor
        }
        for child in [tabs, outlineScroll, infoScroll, outlineStatus, infoStatus] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            tabs.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])
        for scroll in [outlineScroll, infoScroll] {
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 10),
                scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }
        for status in [outlineStatus, infoStatus] {
            NSLayoutConstraint.activate([
                status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                status.centerYAnchor.constraint(equalTo: outlineScroll.centerYAnchor),
                status.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -32)
            ])
        }
        updateVisibleContent()
    }

    /// Replaces the outline with headings for the current document.
    func showHeadings(_ headings: [DocumentHeading]) {
        self.headings = headings
        guard isViewLoaded else { return }
        outline.deselectAll(nil)
        outline.reloadData()
        if !headings.isEmpty { outline.scrollRowToVisible(0) }
        updateVisibleContent()
    }

    /// Shows file attributes or a status for the active file.
    func showFileInfo(_ info: DocumentFileInfo? = nil, status: String = "") {
        _ = view
        hasFileInfo = info != nil
        infoStatus.stringValue = status
        if let info {
            let type = UTType(filenameExtension: info.url.pathExtension)?.localizedDescription
                ?? String(localized: "File")
            let values = [info.url.lastPathComponent, type,
                          ByteCountFormatter.string(fromByteCount: info.size, countStyle: .file),
                          info.modified.formatted(date: .abbreviated, time: .shortened), info.url.path]
            for (field, value) in zip(infoValues, values) { field.stringValue = value }
            infoScroll.contentView.scroll(to: .zero)
            infoScroll.reflectScrolledClipView(infoScroll.contentView)
        }
        updateVisibleContent()
    }

    @objc private func changeTab() {
        updateVisibleContent()
        onChangeTab?()
        if showsFileInfo { onSelectFileInfo?() }
    }

    private func updateVisibleContent() {
        outlineScroll.isHidden = showsFileInfo || headings.isEmpty
        outlineStatus.isHidden = showsFileInfo || !headings.isEmpty
        infoScroll.isHidden = !showsFileInfo || !hasFileInfo
        infoStatus.isHidden = !showsFileInfo || hasFileInfo
    }

    private func configureOutline() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Heading"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.headerView = nil
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.style = .inset
        outline.backgroundColor = .clear
        outline.rowHeight = 27
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(activateHeading)
        outline.setAccessibilityLabel(String(localized: "Document Outline"))
        outlineScroll.documentView = outline
    }

    private let tagNames = NSTextField(wrappingLabelWithString: "")
    private let tagButton = NSButton(title: String(localized: "Tags…"), target: nil, action: nil)
    var tagMenu: (() -> NSMenu?)?

    func displayTags(_ names: [String]) {
        tagNames.stringValue = names.joined(separator: ", ")
        tagNames.isHidden = names.isEmpty
    }

    @objc private func chooseTags() {
        tagMenu?()?.popUp(positioning: nil, at: NSPoint(x: 0, y: tagButton.bounds.height), in: tagButton)
    }

    private var captionLabels: [NSTextField] = []
    private var captions: [String] {
        [String(localized: "Name"), String(localized: "Kind"), String(localized: "Size"),
         String(localized: "Modified"), String(localized: "Path")]
    }

    func refreshLanguage() {
        tabs.setLabel(String(localized: "Contents"), forSegment: 0)
        tabs.setLabel(String(localized: "File Info"), forSegment: 1)
        tabs.setAccessibilityLabel(String(localized: "Document Sidebar"))
        outline.setAccessibilityLabel(String(localized: "Document Outline"))
        outlineStatus.stringValue = String(localized: "No document outline available.")
        tagButton.title = String(localized: "Tags…")
        for (label, caption) in zip(captionLabels, captions) { label.stringValue = caption }
    }

    private func configureFileInfo() {
        let canvas = InspectorDocumentView()
        let form = NSStackView()
        form.orientation = .vertical
        form.spacing = 13
        form.alignment = .leading
        infoScroll.documentView = canvas
        canvas.translatesAutoresizingMaskIntoConstraints = false
        form.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(form)
        let clip = infoScroll.contentView
        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: clip.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            canvas.widthAnchor.constraint(equalTo: clip.widthAnchor),
            form.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 10),
            form.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 17),
            form.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -17),
            form.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16)
        ])
        for caption in captions {
            let label = NSTextField(labelWithString: caption)
            captionLabels.append(label)
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            let value = NSTextField(wrappingLabelWithString: "")
            value.isSelectable = true
            value.lineBreakMode = .byCharWrapping
            value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let field = NSStackView(views: [label, value])
            field.orientation = .vertical
            field.alignment = .leading
            field.spacing = 3
            form.addArrangedSubview(field)
            NSLayoutConstraint.activate([
                field.widthAnchor.constraint(equalTo: form.widthAnchor),
                value.widthAnchor.constraint(equalTo: field.widthAnchor)
            ])
            infoValues.append(value)
        }
        tagButton.target = self
        tagButton.action = #selector(chooseTags)
        tagNames.lineBreakMode = .byCharWrapping
        tagNames.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        form.addArrangedSubview(tagNames)
        tagNames.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true
        form.addArrangedSubview(tagButton)
    }

    @objc private func activateHeading() {
        if headings.indices.contains(outline.clickedRow) { onSelectHeading?(headings[outline.clickedRow].id) }
    }
}

// MARK: - NSTableView

extension DocumentInspector: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { headings.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let heading = headings[row]
        let identifier = NSUserInterfaceItemIdentifier("HeadingCell")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        let indentation = CGFloat(max(0, min(heading.level, 6) - 1)) * 12
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = indentation
        paragraph.lineBreakMode = .byTruncatingTail
        cell.textField?.attributedStringValue = NSAttributedString(string: heading.title, attributes: [.paragraphStyle: paragraph])
        cell.toolTip = heading.title
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = outline.selectedRow
        if outline.clickedRow == -1, headings.indices.contains(row) { onSelectHeading?(headings[row].id) }
    }
}

private final class InspectorDocumentView: NSView {
    override var isFlipped: Bool { true }
}
