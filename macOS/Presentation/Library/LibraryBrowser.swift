import AppKit
import QuartzCore
import NacreDomain
import struct NacreDomain.LibraryItem
import NacreApplication

extension LibraryDocument {
    var symbol: String {
        switch kind {
        case "folder": return "folder"
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "json": return "curlybraces"
        case "html": return "globe"
        default: return "doc.plaintext"
        }
    }
}

enum LibraryInk {
    static let accent = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.49, green: 0.86, blue: 0.83, alpha: 1)
            : NSColor(srgbRed: 0.04, green: 0.39, blue: 0.40, alpha: 1)
    }

    static func image(_ symbol: String) -> NSImage? { NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
}

@MainActor
final class LibraryBrowser: NSViewController {
    var onOpen: ((LibraryDocument) -> Void)?
    var onMenu: ((LibraryDocument) -> NSMenu)?
    var onChooseFile: (() -> Void)?
    var onHeadingPlacementChange: (() -> Void)?
    private let previewCache = GalleryPreviewCache()
    var loadPreview: ((LibraryDocument) async -> String)?
    private(set) var showsCompactHeading = false

    var libraryHeading: (title: String, subtitle: String) {
        (compactTitle.stringValue, compactCount.stringValue)
    }

    private let compactTitle = NSTextField(labelWithString: "")
    private let compactCount = NSTextField(labelWithString: "")
    private lazy var compactHeading = NSStackView(views: [compactTitle, compactCount, NSView()])
    private let notice = NSTextField(wrappingLabelWithString: "")
    private let emptyTitle = NSTextField(labelWithString: "")
    private let emptyDetail = NSTextField(wrappingLabelWithString: "")
    private let emptyIcon = NSImageView()
    private let openButton = NSButton(title: String(localized: "Open Document…"), target: nil, action: nil)
    private let collection = DocumentCollectionView()
    private let table = DocumentTableView()
    private let gridScroll = LibraryScrollView()
    private let listScroll = LibraryScrollView()
    private let empty = NSStackView()
    private var groups: [LibrarySection] = []
    private var rows: [ListEntry] = []
    private var gallery = true
    private var preferredItem: LibraryItem?
    private var layoutWidth: CGFloat = 0
    private var restoringSelection = false

    private enum ListEntry: Equatable {
        case section(String)
        case document(LibraryDocument)
    }

    override func loadView() {
        view = NSView()
        compactTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        compactTitle.lineBreakMode = .byTruncatingTail
        compactTitle.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        compactTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        compactCount.font = .systemFont(ofSize: 11)
        compactCount.textColor = .secondaryLabelColor
        compactCount.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        compactHeading.alignment = .firstBaseline
        compactHeading.spacing = 8
        compactHeading.isHidden = true
        notice.font = .systemFont(ofSize: 11)
        notice.textColor = .secondaryLabelColor
        let messages = NSStackView(views: [compactHeading, notice])
        messages.orientation = .vertical
        messages.alignment = .width
        for child in [messages, gridScroll, listScroll, empty] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            messages.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 26),
            messages.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -26),
            messages.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.78)
        ])
        for scroll in [gridScroll, listScroll] {
            scroll.borderType = .noBorder
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: messages.bottomAnchor, constant: 4),
                scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }
        configureGrid()
        configureList()
        configureEmpty()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let compact = view.bounds.width < 410
        if compact != showsCompactHeading {
            showsCompactHeading = compact
            compactHeading.isHidden = !compact
            onHeadingPlacementChange?()
        }
        let width = gridScroll.contentSize.width
        guard width > 0, width != layoutWidth else { return }
        layoutWidth = width
        collection.collectionViewLayout?.invalidateLayout()
    }

    private func configureGrid() {
        let layout = NSCollectionViewFlowLayout()
        layout.sectionInset = NSEdgeInsets(top: 7, left: 25, bottom: 16, right: 25)
        layout.minimumInteritemSpacing = 13
        layout.minimumLineSpacing = 12
        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.backgroundColors = [.clear]
        collection.register(DocumentCard.self, forItemWithIdentifier: DocumentCard.identifier)
        collection.register(SectionLabel.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                            withIdentifier: SectionLabel.identifier)
        collection.dataSource = self
        collection.delegate = self
        collection.setAccessibilityLabel(String(localized: "Document Gallery"))
        collection.onOpen = { [weak self] index in
            guard let self, let index, let document = self.document(at: index) else { return }
            self.onOpen?(document)
        }
        collection.onMenu = { [weak self] index in
            guard let self, let doc = self.document(at: index) else { return nil }
            return self.onMenu?(doc)
        }
        gridScroll.documentView = collection
    }

    private func configureList() {
        for (id, text, width) in [("title", "Document", 280.0), ("format", "Format", 85.0), ("date", "Modified", 140.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = NSLocalizedString(text, comment: "Document table column")
            column.width = width
            column.minWidth = id == "title" ? 150 : 60
            column.resizingMask = id == "title" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 30
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openTableRow)
        table.onReturn = { [weak self] in self?.openTableRow() }
        table.onMenu = { [weak self] row in
            guard let self, let doc = self.document(at: row) else { return nil }
            return self.onMenu?(doc)
        }
        table.setAccessibilityLabel(String(localized: "Document List"))
        listScroll.documentView = table
    }

    private func configureEmpty() {
        emptyIcon.symbolConfiguration = .init(pointSize: 38, weight: .regular)
        emptyIcon.contentTintColor = .tertiaryLabelColor
        emptyTitle.font = .systemFont(ofSize: 18, weight: .semibold)
        emptyDetail.alignment = .center
        emptyDetail.textColor = .secondaryLabelColor
        openButton.target = self
        openButton.action = #selector(chooseFile)
        for child in [emptyIcon, emptyTitle, emptyDetail, openButton] { empty.addArrangedSubview(child) }
        empty.setCustomSpacing(14, after: emptyIcon)
        empty.setCustomSpacing(16, after: emptyDetail)
        empty.orientation = .vertical
        empty.alignment = .centerX
        empty.spacing = 8
    }

    func present(title: String, sections: [LibrarySection], gallery: Bool, query: String,
                 busy: Bool, notice: String?, location: LibraryDestination, hasFolders: Bool, incremental: Bool = false,
                 changedPaths: Set<String> = []) {
        _ = view
        // File replacements can preserve size and mtime. Invalidate only the affected
        // paths during incremental updates, and all versions on a full refresh.
        previewCache.invalidate(incremental ? changedPaths : nil)
        let previous = selectedItem
        let resetScroll = self.gallery != gallery || compactTitle.stringValue != title
        let oldGroups = groups
        let oldRows = rows
        groups = sections
        rows = sections.flatMap { section in
            let items = section.documents.map(ListEntry.document)
            return section.title.isEmpty ? items : [.section(section.title)] + items
        }
        self.gallery = gallery
        compactTitle.stringValue = title
        let count = sections.reduce(0) { $0 + $1.documents.count }
        compactCount.stringValue = busy ? String(localized: "SCANNING FOLDERS")
            : count == 1 ? String(localized: "1 DOCUMENT") : String(localized: "\(count) DOCUMENTS")
        self.notice.stringValue = notice ?? ""
        self.notice.isHidden = notice?.isEmpty != false
        if count == 0 {
            let welcome = location == .all && !hasFolders && query.isEmpty && !busy
            let symbol: String
            let detail: String
            if !query.isEmpty {
                symbol = "magnifyingglass"
                detail = String(localized: "Try a different filename or change the folder selection.")
            } else {
                switch location {
                case .favorites:
                    symbol = "star"
                    detail = String(localized: "Star a document to find it here.")
                case .later:
                    symbol = "bookmark"
                    detail = String(localized: "Save a document to Read Later to find it here.")
                case .recent:
                    symbol = "clock"
                    detail = String(localized: "Documents you open will appear here.")
                default:
                    symbol = welcome ? "books.vertical" : "folder"
                    detail = welcome ? String(localized: "Open a document or drag a folder into this window.") : ""
                }
            }
            emptyIcon.image = LibraryInk.image(busy ? "folder" : symbol)
            emptyTitle.stringValue = busy ? String(localized: "Reading folders…") : !query.isEmpty
                ? String(localized: "No matching documents") : welcome
                ? String(localized: "Your library is empty") : String(localized: "No documents here")
            emptyDetail.stringValue = detail
            emptyDetail.isHidden = busy || detail.isEmpty
            openButton.isHidden = !welcome
        }
        empty.isHidden = count > 0
        gridScroll.isHidden = count == 0 || !gallery
        listScroll.isHidden = count == 0 || gallery
        restoringSelection = true
        if incremental, !resetScroll, oldGroups.count == sections.count, oldRows.count == rows.count,
           zip(oldGroups, sections).allSatisfy({ $0.title == $1.title && $0.documents.count == $1.documents.count }) {
            var changed = Set<IndexPath>()
            for section in sections.indices {
                let documents = sections[section].documents
                for i in documents.indices where documents[i] != oldGroups[section].documents[i] ||
                    changedPaths.contains(documents[i].item.path) {
                    changed.insert(IndexPath(item: i, section: section))
                }
            }
            if !changed.isEmpty { collection.reloadItems(at: changed) }
            let indices = IndexSet(rows.indices.filter { rows[$0] != oldRows[$0] })
            if !indices.isEmpty { table.reloadData(forRowIndexes: indices, columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns)) }
        } else {
            collection.reloadData()
            table.reloadData()
        }
        restoreSelection(previous ?? preferredItem)
        restoringSelection = false
        if resetScroll {
            gridScroll.contentView.scroll(to: .zero)
            let listClip = listScroll.contentView
            listClip.scroll(to: NSPoint(x: 0, y: -listClip.contentInsets.top))
            listScroll.reflectScrolledClipView(listClip)
        }
    }

    func focusDocuments() { view.window?.makeFirstResponder(gallery ? collection : table) }

    func prefer(_ item: LibraryItem) {
        preferredItem = item
        restoreSelection(item)
    }

    private var selectedItem: LibraryItem? {
        if gallery { return collection.selectionIndexPaths.first.flatMap { document(at: $0)?.item } }
        return document(at: table.selectedRow)?.item
    }

    private func restoreSelection(_ item: LibraryItem?) {
        table.deselectAll(nil)
        collection.selectionIndexPaths = []
        guard let item else { return }
        if gallery {
            for (section, group) in groups.enumerated() {
                if let index = group.documents.firstIndex(where: { $0.item == item }) {
                    collection.selectionIndexPaths = [IndexPath(item: index, section: section)]
                    return
                }
            }
        } else if let index = rows.indices.first(where: { document(at: $0)?.item == item }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    private func document(at path: IndexPath) -> LibraryDocument? {
        guard groups.indices.contains(path.section), groups[path.section].documents.indices.contains(path.item) else { return nil }
        return groups[path.section].documents[path.item]
    }

    private func document(at row: Int) -> LibraryDocument? {
        guard rows.indices.contains(row), case .document(let document) = rows[row] else { return nil }
        return document
    }

    @objc private func openTableRow() {
        if let document = document(at: table.selectedRow) { onOpen?(document) }
    }

    @objc private func chooseFile() { onChooseFile?() }
}

extension LibraryBrowser: NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { groups.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        groups[section].documents.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: DocumentCard.identifier, for: indexPath)
        if let card = item as? DocumentCard, let document = document(at: indexPath) {
            card.configure(document, cache: previewCache, loadPreview: loadPreview) { [weak self] in self?.onOpen?(document) }
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: SectionLabel.identifier, for: indexPath)
        (view as? SectionLabel)?.label.stringValue = groups[indexPath.section].title
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, layout: NSCollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> NSSize {
        groups[section].title.isEmpty ? .zero : NSSize(width: max(1, gridScroll.contentSize.width), height: 33)
    }

    func collectionView(_ collectionView: NSCollectionView, layout: NSCollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> NSSize {
        let available = max(105, gridScroll.contentSize.width - 52)
        let count = max(1, Int((available + 13) / 153))
        let width = floor((available - CGFloat(count - 1) * 13) / CGFloat(count))
        let a4Height = width * 297 / 210
        return NSSize(width: width, height: a4Height)
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        if !restoringSelection { preferredItem = selectedItem }
    }
}

extension LibraryBrowser: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { document(at: row) == nil }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { document(at: row) != nil }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        if case .section(let name) = rows[row] {
            let field = NSTextField(labelWithString: name)
            field.font = .systemFont(ofSize: 12, weight: .semibold)
            field.textColor = LibraryInk.accent
            return field
        }
        guard let document = document(at: row), let key = column?.identifier.rawValue else { return nil }
        if key == "title" {
            let image = NSImageView(image: LibraryInk.image(document.symbol) ?? NSImage())
            image.contentTintColor = LibraryInk.accent
            let label = NSTextField(labelWithString: document.item.title)
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = document.readingDetail
            let cell = NSStackView(views: [image, label])
            if let badge = document.readingBadge {
                let progress = NSTextField(labelWithString: badge)
                progress.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                progress.textColor = LibraryInk.accent
                progress.toolTip = document.readingDetail
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                cell.addArrangedSubview(progress)
            }
            cell.alignment = .centerY
            cell.spacing = 8
            return cell
        }
        let value = key == "format" ? document.shortType : document.modified?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        let field = NSTextField(labelWithString: value)
        field.textColor = .secondaryLabelColor
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !restoringSelection { preferredItem = selectedItem }
    }
}

private final class LibraryScrollView: NSScrollView {
    private let topFade = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView.wantsLayer = true
        topFade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
        topFade.startPoint = CGPoint(x: 0.5, y: 0)
        topFade.endPoint = CGPoint(x: 0.5, y: 1)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        updateScrollEdge()
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        if clipView === contentView { updateScrollEdge() }
    }

    private func updateScrollEdge() {
        guard let documentView, let layer = contentView.layer else { return }
        let height = layer.bounds.height
        let visible = documentVisibleRect
        let offset = documentView.isFlipped ? visible.minY - documentView.bounds.minY : documentView.bounds.maxY - visible.maxY
        let fade = min(offset, 16, height)
        guard fade > 0.5 else {
            if layer.mask != nil { layer.mask = nil }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topFade.frame = layer.bounds
        topFade.locations = [0, NSNumber(value: Double(fade / height)), 1]
        if layer.mask == nil { layer.mask = topFade }
        CATransaction.commit()
    }
}

private final class DocumentCollectionView: NSCollectionView {
    var onOpen: ((IndexPath?) -> Void)?
    var onMenu: ((IndexPath) -> NSMenu?)?

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2 { onOpen?(indexPathForItem(at: convert(event.locationInWindow, from: nil))) }
    }

    override func keyDown(with event: NSEvent) {
        if [36, 76].contains(event.keyCode), !selectionIndexPaths.isEmpty { onOpen?(selectionIndexPaths.first) }
        else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil)).flatMap { onMenu?($0) }
    }
}

private final class DocumentTableView: NSTableView {
    var onReturn: (() -> Void)?
    var onMenu: ((Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if [36, 76].contains(event.keyCode), selectedRow >= 0 { onReturn?() }
        else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?(row(at: convert(event.locationInWindow, from: nil))) }
}

private final class SectionLabel: NSView {
    static let identifier = NSUserInterfaceItemIdentifier("LibrarySection")
    let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabelColor
        addSubview(label)
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26),
                                     label.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    required init?(coder: NSCoder) { nil }
}

private final class GalleryPreviewCache {
    let images = NSCache<NSString, CGImage>()
    let renderer = GalleryRenderer()
    private var generation: UInt64 = 0
    private var versions: [String: UInt64] = [:]

    func invalidate(_ paths: Set<String>?) {
        if let paths {
            for path in paths { versions[path, default: 0] &+= 1 }
        } else {
            generation &+= 1
            versions.removeAll()
            images.removeAllObjects()
        }
    }

    func revision(for path: String) -> String { "\(generation):\(versions[path] ?? 0):\(path)" }

    init() {
        images.totalCostLimit = 48 * 1024 * 1024
        images.countLimit = 512
    }
}

private final class DocumentCard: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryDocument")
    private let icon = NSImageView()
    private let format = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let excerpt = PreviewSurface()
    private var previewTask: Task<Void, Never>?
    private var previewKey: NSString?

    override var isSelected: Bool { didSet { updateBorder() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { updateBorder() } }

    override func loadView() {
        let surface = CardSurface()
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 9
        surface.layer?.borderWidth = 1
        surface.onAppearance = { [weak self] in self?.updateBorder() }
        surface.setAccessibilityElement(true)
        surface.setAccessibilityRole(.cell)
        view = surface
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.contentTintColor = LibraryInk.accent
        format.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        format.textColor = LibraryInk.accent
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingMiddle
        date.font = .systemFont(ofSize: 11)
        date.textColor = .secondaryLabelColor
        date.lineBreakMode = .byTruncatingTail
        excerpt.wantsLayer = true
        excerpt.layerContentsRedrawPolicy = .never
        let spacer = NSView()
        let header = NSStackView(views: [icon, spacer, format])
        header.alignment = .centerY
        let footer = NSStackView(views: [titleLabel, date])
        footer.orientation = .vertical
        footer.alignment = .leading
        footer.spacing = 2
        for component in [header, excerpt, footer] {
            component.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(component)
            NSLayoutConstraint.activate([component.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 10),
                                         component.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -10)])
        }
        NSLayoutConstraint.activate([header.topAnchor.constraint(equalTo: surface.topAnchor, constant: 10),
                                     excerpt.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 7),
                                     excerpt.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -8),
                                     footer.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -10)])
        updateBorder()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        resetPreview()
        (view as? CardSurface)?.onOpen = nil
    }

    private func resetPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewKey = nil
        excerpt.refresh = nil
        excerpt.layer?.contents = nil
    }

    func configure(_ document: LibraryDocument, cache: GalleryPreviewCache,
                   loadPreview: ((LibraryDocument) async -> String)?, onOpen: @escaping () -> Void) {
        _ = view
        resetPreview()
        icon.image = LibraryInk.image(document.symbol)
        format.stringValue = document.shortType
        titleLabel.stringValue = document.item.title
        date.stringValue = document.modified?.formatted(date: .abbreviated, time: .omitted) ?? document.directoryName
        if let badge = document.readingBadge { date.stringValue = badge }
        view.toolTip = document.readingDetail
        view.setAccessibilityLabel(document.item.title)
        (view as? CardSurface)?.onOpen = onOpen
        guard let loadPreview, ["markdown", "json"].contains(document.kind) else { return }
        let markdown = document.kind == "markdown"
        let revision = "\(document.modified?.timeIntervalSinceReferenceDate.bitPattern ?? 0):\(document.byteCount ?? -1):\(cache.revision(for: document.item.path))"
        excerpt.refresh = { [weak self] in
            guard let self else { return }
            guard let window = excerpt.window, excerpt.bounds.width > 0, excerpt.bounds.height > 0 else {
                previewTask?.cancel()
                previewKey = nil
                return
            }
            let size = excerpt.bounds.size
            let scale = window.backingScaleFactor
            let dark = excerpt.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let key = "\(size.width):\(size.height):\(scale):\(dark):\(revision)" as NSString
            guard previewKey != key else { return }
            previewTask?.cancel()
            previewKey = key
            if document.modified != nil, let image = cache.images.object(forKey: key) {
                excerpt.layer?.contents = image
                return
            }
            excerpt.layer?.contents = nil
            previewTask = Task { [weak self] in
                // Skip transient cells during rapid scrolling and live resizing.
                do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
                let source = await loadPreview(document)
                guard !Task.isCancelled, !source.isEmpty,
                      let image = await cache.renderer.render(source, markdown: markdown, size: size, scale: scale, dark: dark),
                      !Task.isCancelled, let self, previewKey == key else { return }
                if document.modified != nil {
                    cache.images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
                }
                excerpt.layer?.contents = image
            }
        }
        excerpt.refresh?()
    }

    private func updateBorder() {
        guard isViewLoaded else { return }
        view.setAccessibilitySelected(isSelected)
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            let selected = isSelected || highlightState == .forSelection
            view.layer?.backgroundColor = (selected ? LibraryInk.accent.withAlphaComponent(0.14) : NSColor.controlBackgroundColor).cgColor
            view.layer?.borderColor = (selected ? LibraryInk.accent : NSColor.separatorColor).cgColor
        }
    }
}

private final class PreviewSurface: NSView {
    var refresh: (() -> Void)?

    override func layout() { super.layout(); refresh?() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh?() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refresh?() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh?() }
}

// Serialize cold renders off the main actor so a fast fling cannot saturate the CPU.
private actor GalleryRenderer {
    func render(_ source: String, markdown: Bool, size: CGSize, scale: CGFloat, dark: Bool) -> CGImage? {
        guard !Task.isCancelled,
              let context = CGContext(data: nil, width: Int(ceil(size.width * scale)), height: Int(ceil(size.height * scale)),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        let color = CGColor(gray: dark ? 1 : 0, alpha: 0.88)
        let output = NSMutableAttributedString()
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = markdown ? 4 : 0
        paragraph.lineSpacing = 1
        var inCode = false
        for raw in source.split(whereSeparator: \.isNewline).prefix(32) {
            guard !Task.isCancelled else { return nil }
            var line = String(raw.prefix(1024))
            if markdown && (line.hasPrefix("```") || line.hasPrefix("~~~")) {
                inCode.toggle()
                continue
            }
            let prose = markdown && !inCode
            let hashes = line.prefix { $0 == "#" }.count
            let heading = prose && (1...6).contains(hashes) && line.dropFirst(hashes).first == " "
            if heading { line.removeFirst(hashes + 1) }
            if prose {
                if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
                if let parsed = try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                    line = String(parsed.characters)
                }
            }
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let font: NSFont = heading ? .boldSystemFont(ofSize: 11) :
                (prose ? .systemFont(ofSize: 9) : .monospacedSystemFont(ofSize: 9, weight: .regular))
            output.append(NSAttributedString(string: (output.length == 0 ? "" : "\n") + line,
                                             attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color, .paragraphStyle: paragraph]))
        }
        guard !Task.isCancelled, output.length > 0 else { return nil }
        let setter = CTFramesetterCreateWithAttributedString(output)
        let path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), context)
        return context.makeImage()
    }
}

private final class CardSurface: NSView {
    var onAppearance: (() -> Void)?
    var onOpen: (() -> Void)?

    override func accessibilityPerformPress() -> Bool {
        guard let onOpen else { return false }
        onOpen()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearance?()
    }
}
