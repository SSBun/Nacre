import AppKit

final class LibrarySource: NSObject {
    enum Destination: Equatable {
        case all, favorites, recent, folder(String), heading
    }

    let title: String
    let destination: Destination
    let symbol: String
    let children: [LibrarySource]

    init(_ title: String, _ destination: Destination, symbol: String = "", children: [LibrarySource] = []) {
        self.title = title
        self.destination = destination
        self.symbol = symbol
        self.children = children
    }

    convenience init(entry: WorkspaceEntry) {
        self.init(entry.name, .folder(entry.path), symbol: "folder", children: (entry.children ?? []).filter(\.isDirectory).map(LibrarySource.init))
    }
}

@MainActor
final class LibrarySidebar: NSViewController {
    var onSelect: ((LibrarySource.Destination) -> Void)?
    var onRemove: ((String) -> Void)?
    var onAdd: (() -> Void)?
    var onRefresh: (() -> Void)?

    private let outline = SourceOutline()
    private var sources: [LibrarySource] = []
    private var active: LibrarySource.Destination = .all
    private var isUpdating = false
    private var loadedRoots: Set<String> = []
    private static let openFolderImage: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            let path = NSBezierPath()
            path.lineWidth = 1.15
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: 1.25, y: 12.75))
            path.line(to: NSPoint(x: 1.25, y: 4.25))
            path.line(to: NSPoint(x: 5.25, y: 4.25))
            path.line(to: NSPoint(x: 7, y: 5.9))
            path.line(to: NSPoint(x: 13, y: 5.9))
            path.line(to: NSPoint(x: 13, y: 8))
            path.move(to: NSPoint(x: 1.25, y: 12.75))
            path.line(to: NSPoint(x: 4, y: 8))
            path.line(to: NSPoint(x: 15, y: 8))
            path.line(to: NSPoint(x: 12.3, y: 12.75))
            path.close()
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()

    override func loadView() {
        view = SidebarSurface()
        let name = NSTextField(labelWithString: "NACRE")
        name.font = .systemFont(ofSize: 13, weight: .bold)
        name.textColor = LibraryInk.accent
        let caption = NSTextField(labelWithString: String(localized: "READING LIBRARY"))
        caption.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
        caption.textColor = .secondaryLabelColor
        let brand = NSStackView(views: [name, caption])
        brand.orientation = .vertical
        brand.alignment = .leading
        brand.spacing = 3
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        let add = NSButton(title: String(localized: "Add Folder…"), image: LibraryInk.image("folder.badge.plus") ?? NSImage(),
                           target: self, action: #selector(addFolder))
        add.bezelStyle = .rounded
        let refresh = NSButton(image: LibraryInk.image("arrow.clockwise") ?? NSImage(), target: self, action: #selector(refreshFolders))
        refresh.bezelStyle = .rounded
        refresh.setAccessibilityLabel(String(localized: "Refresh Folders"))
        refresh.toolTip = String(localized: "Refresh Folders")
        let buttons = NSStackView(views: [add, refresh])
        buttons.alignment = .centerY
        buttons.spacing = 7
        for child in [brand, scroll, buttons] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 17),
            brand.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            scroll.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -10),
            buttons.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 13),
            buttons.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -10),
            buttons.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -13)
        ])
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Sources"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.backgroundColor = .clear
        outline.style = .sourceList
        outline.rowHeight = 27
        outline.indentationPerLevel = 13
        outline.delegate = self
        outline.dataSource = self
        outline.onMenu = { [weak self] row in self?.menu(for: row) }
        outline.setAccessibilityLabel(String(localized: "Library Sources"))
    }

    func setOpaque(_ isOpaque: Bool) {
        (view as? SidebarSurface)?.isOpaqueBackground = isOpaque
    }

    func update(roots: [String], listings: [String: WorkspaceListing], selection: LibrarySource.Destination) {
        _ = view
        var expanded = Set<String>()
        for row in 0..<outline.numberOfRows {
            guard let item = outline.item(atRow: row) as? LibrarySource, outline.isItemExpanded(item),
                  case .folder(let path) = item.destination else { continue }
            expanded.insert(path)
        }
        let nodes = roots.map { path in
            let name = URL(fileURLWithPath: path).lastPathComponent
            return LibrarySource(name.isEmpty ? path : name, .folder(path), symbol: "folder",
                                 children: (listings[path]?.entries ?? []).filter(\.isDirectory).map(LibrarySource.init))
        }
        sources = [
            LibrarySource(String(localized: "Library"), .heading, children: [
                LibrarySource(String(localized: "All Documents"), .all, symbol: "square.stack"),
                LibrarySource(String(localized: "Favorites"), .favorites, symbol: "star"),
                LibrarySource(String(localized: "Recent Reading"), .recent, symbol: "clock")
            ]),
            LibrarySource(String(localized: "Folders"), .heading, children: nodes)
        ]
        isUpdating = true
        defer { isUpdating = false }
        outline.reloadData()
        for source in sources { outline.expandItem(source) }
        for root in roots where listings[root] != nil && !loadedRoots.contains(root) { expanded.insert(root) }
        loadedRoots = Set(roots.filter { listings[$0] != nil })
        if case .folder(let path) = selection {
            let ancestors = visiblePath(to: path, in: sources) ?? []
            expanded.formUnion(ancestors.dropLast())
        }
        expand(roots: sources, paths: expanded)
        if let index = (0..<outline.numberOfRows).first(where: {
            (outline.item(atRow: $0) as? LibrarySource)?.destination == selection
        }) { outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        else { outline.deselectAll(nil) }
        active = selection
    }

    private func visiblePath(to path: String, in nodes: [LibrarySource]) -> [String]? {
        for node in nodes {
            if node.destination == .folder(path) { return [path] }
            if let child = visiblePath(to: path, in: node.children) {
                if case .folder(let prefix) = node.destination { return [prefix] + child }
                return child
            }
        }
        return nil
    }

    private func expand(roots: [LibrarySource], paths: Set<String>) {
        for node in roots {
            if case .folder(let path) = node.destination, paths.contains(path) { outline.expandItem(node) }
            expand(roots: node.children, paths: paths)
        }
    }

    private func menu(for row: Int) -> NSMenu? {
        guard let node = outline.item(atRow: row) as? LibrarySource, case .folder(let path) = node.destination else { return nil }
        let menu = NSMenu()
        let refresh = menu.addItem(withTitle: String(localized: "Refresh Folders"), action: #selector(refreshFolders), keyEquivalent: "")
        refresh.target = self
        if sources.last?.children.contains(where: { $0.destination == .folder(path) }) == true {
            let remove = menu.addItem(withTitle: String(localized: "Remove from Library"), action: #selector(removeFolder(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = path
        }
        return menu
    }

    @objc private func addFolder() { onAdd?() }
    @objc private func refreshFolders() { onRefresh?() }
    @objc private func removeFolder(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { onRemove?(path) }
    }
}

extension LibrarySidebar: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? LibrarySource)?.children.count ?? sources.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? LibrarySource)?.children ?? sources)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? LibrarySource)?.children.isEmpty == false
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? LibrarySource)?.destination == .heading
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? LibrarySource)?.destination != .heading
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? LibrarySource else { return nil }
        let label = NSTextField(labelWithString: node.title)
        label.lineBreakMode = .byTruncatingTail
        if node.destination == .heading {
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return label
        }
        let content = SourceRowView(label: label)
        content.icon.image = LibraryInk.image(node.symbol)
        if case .folder(let path) = node.destination {
            content.toolTip = path
            if outlineView.isItemExpanded(node) { content.icon.image = Self.openFolderImage }
        }
        return content
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        updateFolderIcon(for: notification)
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        updateFolderIcon(for: notification)
    }

    private func updateFolderIcon(for notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? LibrarySource,
              case .folder = node.destination else { return }
        let row = outline.row(forItem: node)
        guard row >= 0,
              let view = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? SourceRowView else { return }
        view.icon.image = outline.isItemExpanded(node) ? Self.openFolderImage : LibraryInk.image(node.symbol)
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating, let item = outline.item(atRow: outline.selectedRow) as? LibrarySource else { return }
        active = item.destination
        onSelect?(active)
    }
}

private final class SidebarSurface: NSView {
    var isOpaqueBackground = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        if isOpaqueBackground {
            NSColor.windowBackgroundColor.setFill()
            dirtyRect.fill()
        }
        super.draw(dirtyRect)
    }
}

private final class SourceRowView: NSStackView {
    let icon = NSImageView()

    init(label: NSTextField) {
        super.init(frame: .zero)
        icon.contentTintColor = LibraryInk.accent
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 16).isActive = true
        spacing = 7
        alignment = .centerY
        addArrangedSubview(icon)
        addArrangedSubview(label)
    }

    required init?(coder: NSCoder) { nil }
}

private final class SourceOutline: NSOutlineView {
    var onMenu: ((Int) -> NSMenu?)?

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        let frame = super.frameOfOutlineCell(atRow: row)
        guard case .folder = (item(atRow: row) as? LibrarySource)?.destination, frame.height > 8 else { return frame }
        // AppKit draws the disclosure glyph relative to the button's top edge.
        return frame.insetBy(dx: 0, dy: 4)
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?(row(at: convert(event.locationInWindow, from: nil))) }
}
