import AppKit
import NacreDomain
import struct NacreDomain.LibraryItem
import NacreApplication

final class LibrarySource: NSObject {
    typealias Destination = LibraryDestination

    let title: String
    let destination: Destination
    let symbol: String
    var children: [LibrarySource]
    var section: String?
    var invalidated = false
    var needsLoading = false

    init(_ title: String, _ destination: Destination, symbol: String = "", children: [LibrarySource] = []) {
        self.title = title
        self.destination = destination
        self.symbol = symbol
        self.children = children
    }

    convenience init(folder path: String) {
        let name = URL(fileURLWithPath: path).lastPathComponent
        self.init(name.isEmpty ? path : name, .folder(path), symbol: "folder",
                  children: [LibrarySource(String(localized: "Loading files…"), .status)])
        needsLoading = true
    }

    convenience init(entry: WorkspaceEntry) {
        if entry.isDirectory {
            self.init(folder: entry.path)
        } else {
            let icon: String
            switch entry.fileKind {
            case "excalidraw": icon = "pencil.and.outline"
            case "image": icon = "photo"
            case "link": icon = "link"
            case "markdown": icon = "doc.richtext"
            case "html", "json": icon = "doc.text"
            case "pdf": icon = "doc.text.image"
            default: icon = "doc"
            }
            self.init(entry.name, .file(entry.path), symbol: icon)
        }
    }
}

@MainActor
final class LibrarySidebar: NSViewController {
    var onSelect: ((LibrarySource.Destination) -> Void)?
    var onRename: ((LibraryItem, String) -> Void)?
    private var folderIcons = UserDefaults.standard.dictionary(forKey: "Nacre.sidebar.folderIcons") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(folderIcons, forKey: "Nacre.sidebar.folderIcons") }
    }
    var onTransfer: ((LibraryItem, URL, Bool) -> Void)?
    var onTagsChanged: (() -> Void)?
    var acceptsReadingDrag: ((Any?) -> Bool)?
    private let tagType = NSPasteboard.PasteboardType("com.ssbun.nacre.tag")
    var onMenu: ((LibraryItem) -> NSMenu)?
    var onSave: ((LibraryOrganization) -> Void)?
    var onOrder: (([String]) -> Void)?
    var onFavorite: ((LibraryItem) -> Void)?
    var onImport: (([URL]) -> Void)?
    var organization = LibraryOrganization()
    private var lastRevealed: String?
    private var pendingReveal: String?
    private let dragType = NSPasteboard.PasteboardType("com.ssbun.nacre.source")
    enum FooterAction { case newBoard, openBoard, newDocument, newFolder, addFolder, openDocument, toggleHidden, settings }
    var onFooterAction: ((FooterAction) -> Void)?
    private let scanProgress = NSProgressIndicator()
    var onRemove: ((String) -> Void)?
    private var hasListItems = false

    func setHasListItems(_ value: Bool) {
        guard value != hasListItems else { return }
        hasListItems = value
        if roots.isEmpty, enclosingFolder == nil, organization.pins.isEmpty, !sources.isEmpty {
            refreshTree()
        }
    }
    var onRefresh: (() -> Void)?
    var loadFolder: ((String, Bool) async throws -> [WorkspaceEntry])?

    private let outline = SourceOutline()
    private var sidebarLayout = SidebarLayout()
    private var hiddenReading = Set(UserDefaults.standard.stringArray(forKey: "Nacre.sidebar.hiddenReading") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenReading), forKey: "Nacre.sidebar.hiddenReading") }
    }
    private var readingItems: [LibrarySource] {
        [LibrarySource(String(localized: "Favorites"), .favorites, symbol: "star"),
         LibrarySource(String(localized: "Recent Reading"), .recent, symbol: "clock"),
         LibrarySource(String(localized: "Read Later"), .later, symbol: "bookmark")]
    }
    private var folderGroup: LibrarySource? { sources.first { $0.section == "folders" } }
    private var sources: [LibrarySource] = []
    private var roots: [String] = []
    private var enclosingFolder: String?
    private var contextRoot: LibrarySource?
    private var foldersOnly = false
    private var showHidden = false
    private var active: LibrarySource.Destination = .all
    private var isUpdating = false
    private var expandedPaths = Set<String>()
    private var generation = 0
    private var loads: [ObjectIdentifier: Task<Void, Never>] = [:]

    var hasKeyboardFocus: Bool { outline.window?.firstResponder === outline }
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
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        let create = SidebarButton(title: String(localized: "New"), target: self, action: #selector(showCreateMenu(_:)))
        create.image = LibraryInk.image("plus")
        create.symbol = "plus"
        create.imagePosition = .imageLeading
        create.bezelStyle = .rounded
        create.controlSize = .large
        create.bezelColor = .systemTeal
        create.font = .systemFont(ofSize: 14, weight: .semibold)
        create.setAccessibilityLabel(String(localized: "Create or Add"))
        let add = footerButton("slider.horizontal.3", title: String(localized: "Customize Sidebar"), action: #selector(showLayoutMenu(_:)))
        let more = footerButton("ellipsis", title: String(localized: "Library Actions"), action: #selector(showLibraryMenu(_:)))
        scanProgress.style = .spinning
        scanProgress.controlSize = .small
        scanProgress.isHidden = true
        scanProgress.setAccessibilityLabel(String(localized: "Scanning folders…"))
        scanProgress.toolTip = String(localized: "Scanning folders…")
        for child in [scroll, create, add, scanProgress, more] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            create.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            create.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            create.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            create.heightAnchor.constraint(equalToConstant: 38),
            scroll.topAnchor.constraint(equalTo: create.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: add.topAnchor, constant: -4),
            add.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            add.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
            more.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            more.centerYAnchor.constraint(equalTo: add.centerYAnchor),
            scanProgress.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanProgress.centerYAnchor.constraint(equalTo: add.centerYAnchor)
        ])
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Sources"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.backgroundColor = .clear
        outline.wantsLayer = true
        outline.style = .sourceList
        outline.selectionHighlightStyle = .none
        outline.rowHeight = SidebarMetrics.row
        outline.indentationPerLevel = SidebarMetrics.indent
        outline.allowsMultipleSelection = true
        outline.renameSelection = { [weak self] in self?.beginRename() ?? false }
        outline.delegate = self
        outline.dataSource = self
        outline.target = self
        outline.action = #selector(animateClickedIcon(_:))
        outline.onMenu = { [weak self] row in self?.menu(for: row) }
        outline.registerForDraggedTypes([SidebarLayout.dragType, dragType, tagType, .fileURL])
        outline.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        outline.setAccessibilityLabel(String(localized: "Library Sources"))
    }

    /// Uses the clicked row so keyboard selection and tree restoration stay quiet.
    @objc private func animateClickedIcon(_ sender: NSOutlineView) {
        let index = sender.clickedRow
        guard index >= 0, index < sender.numberOfRows,
              let row = sender.rowView(atRow: index, makeIfNecessary: false) as? SourceHoverRow,
              row.animatesOnClick,
              let content = sender.view(atColumn: 0, row: index, makeIfNecessary: false) as? SourceRowView else { return }
        animateSidebarIcon(content.icon)
    }

    func setScanning(_ scanning: Bool) {
        guard scanProgress.isHidden == scanning else { return }
        scanProgress.isHidden = !scanning
        if scanning { scanProgress.startAnimation(nil) }
        else { scanProgress.stopAnimation(nil) }
    }

    private func footerButton(_ symbol: String, title: String, action: Selector) -> NSButton {
        let button = SidebarButton(image: LibraryInk.image(symbol) ?? NSImage(), target: self, action: action)
        button.symbol = symbol
        button.bezelStyle = .accessoryBarAction
        button.showsBorderOnlyWhileMouseInside = true
        button.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 32).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private func present(_ menu: NSMenu, above button: NSButton) {
        let origin = NSPoint(x: button.frame.minX, y: button.frame.maxY + menu.size.height + 4)
        menu.popUp(positioning: nil, at: origin, in: view)
    }

    private func appendWhiteboardActions(to menu: NSMenu) {
        menu.command(String(localized: "New Whiteboard")) { [weak self] in self?.onFooterAction?(.newBoard) }.image = LibraryInk.image("pencil.and.outline")
        menu.command(String(localized: "Open Whiteboard…")) { [weak self] in self?.onFooterAction?(.openBoard) }.image = LibraryInk.image("folder")
    }

    @objc private func showCreateMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.command(String(localized: "New Document…")) { [weak self] in self?.onFooterAction?(.newDocument) }.image = LibraryInk.image("doc.badge.plus")
        menu.command(String(localized: "New Folder…")) { [weak self] in self?.onFooterAction?(.newFolder) }.image = LibraryInk.image("folder.badge.plus")
        menu.command(String(localized: "New Tag…")) { [weak self] in self?.editTag() }.image = LibraryInk.image("tag")
        menu.addItem(.separator())
        menu.command(String(localized: "Add Folder…")) { [weak self] in self?.onFooterAction?(.addFolder) }.image = LibraryInk.image("folder")
        menu.command(String(localized: "Open Document…")) { [weak self] in self?.onFooterAction?(.openDocument) }.image = LibraryInk.image("doc")
        appendWhiteboardActions(to: menu)
        let preview = menu.submenu(String(localized: "Preview"))
        for (name, icon) in [(String(localized: "New Mind Map"), "point.3.connected.trianglepath.dotted"), ("Canvas", "rectangle.3.group")] {
            preview.addItem(withTitle: name, action: nil, keyEquivalent: "").image = LibraryInk.image(icon)
        }
        menu.command(String(localized: "Import…")) { [weak self] in self?.chooseImports() }.image = LibraryInk.image("square.and.arrow.down")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
    }

    private func chooseImports() {
        guard let window = view.window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.onImport?(panel.urls) }
        }
    }

    @objc private func showLayoutMenu(_ sender: NSButton) {
        present(layoutMenu(), above: sender)
    }

    private func layoutMenu() -> NSMenu {
        let menu = NSMenu()
        for section in sidebarLayout.order {
            menu.command(section.title) { [weak self] in
                self?.sidebarLayout.toggle(section)
                self?.refreshTree()
            }.state = sidebarLayout.hidden.contains(section) ? .off : .on
        }
        menu.addItem(.separator())
        menu.command(String(localized: "Restore Default Layout")) { [weak self] in
            self?.sidebarLayout.reset()
            self?.hiddenReading.removeAll()
            if let self {
                self.organization.collapsed.subtract(SidebarSection.allCases.map(\.rawValue))
                self.onSave?(self.organization)
            }
            self?.refreshTree()
        }
        return menu
    }

    private func sectionMenu(_ section: SidebarSection) -> NSMenu {
        let menu = NSMenu()
        switch section {
        case .tags: menu.command(String(localized: "New Tag…")) { [weak self] in self?.editTag() }
        case .folders:
            menu.command(String(localized: "Add Folder…")) { [weak self] in self?.onFooterAction?(.addFolder) }
            menu.command(String(localized: "Refresh Folders")) { [weak self] in self?.refreshFolders() }
        case .reading:
            let shortcuts = menu.submenu(String(localized: "Reading Shortcuts"))
            for item in readingItems {
                shortcuts.command(item.title) { [weak self] in
                    guard let self else { return }
                    if !hiddenReading.insert(item.symbol).inserted { hiddenReading.remove(item.symbol) }
                    refreshTree()
                }.state = hiddenReading.contains(item.symbol) ? .off : .on
            }
        case .pins:
            for item in organization.pins {
                menu.command(String(localized: "Unpin from Sidebar") + " · " + item.title) { [weak self] in self?.pin(item, remove: true) }
            }
        case .library: menu.command(String(localized: "New Document…")) { [weak self] in self?.onFooterAction?(.newDocument) }
        case .creative:
            appendWhiteboardActions(to: menu)
            for title in [String(localized: "New Mind Map"), "Canvas"] {
                menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            }
        default: break
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let visible = sources.compactMap { $0.section.flatMap(SidebarSection.init(rawValue:)) }
        if let index = visible.firstIndex(of: section) {
            for delta in [-1, 1] where visible.indices.contains(index + delta) {
                let next = delta < 0 ? index - 1 : index + 2
                menu.command(delta < 0 ? String(localized: "Move Up") : String(localized: "Move Down")) { [weak self] in
                    self?.sidebarLayout.move(section, before: next < visible.count ? visible[next] : nil)
                    self?.refreshTree()
                }
            }
        }
        menu.command(String(localized: "Hide Section")) { [weak self] in
            self?.sidebarLayout.toggle(section)
            self?.refreshTree()
        }
        menu.addItem(withTitle: String(localized: "Customize Sidebar"), action: nil, keyEquivalent: "").submenu = layoutMenu()
        return menu
    }

    @objc private func showLibraryMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let folders = menu.submenu(String(localized: "Manage Folders"))
        folders.command(String(localized: "Add Folder…")) { [weak self] in self?.onFooterAction?(.addFolder) }
        if !roots.isEmpty { folders.addItem(.separator()) }
        for path in roots {
            let child = folders.submenu((path as NSString).abbreviatingWithTildeInPath)
            appendFolderActions(to: child, path: path)
        }
        let tags = menu.submenu(String(localized: "Manage Tags"))
        tags.command(String(localized: "New Tag…")) { [weak self] in self?.editTag() }
        if !organization.tags.isEmpty { tags.addItem(.separator()) }
        for tag in organization.tags {
            let entry = tags.addItem(withTitle: tag.name, action: nil, keyEquivalent: "")
            entry.image = LibraryPalette.dot(tag.color)
            entry.submenu = manageTag(tag.id)
        }
        menu.addItem(.separator())
        menu.command(String(localized: "Refresh Library")) { [weak self] in self?.refreshFolders() }
        menu.command(String(localized: "Show Hidden Items")) { [weak self] in self?.onFooterAction?(.toggleHidden) }.state = showHidden ? .on : .off
        menu.addItem(.separator())
        menu.command(String(localized: "Settings…")) { [weak self] in self?.onFooterAction?(.settings) }
        present(menu, above: sender)
    }

    func setOpaque(_ isOpaque: Bool) {
        (view as? SidebarSurface)?.isOpaqueBackground = isOpaque
    }

    /// Updates the tree inputs and highlights the currently displayed source.
    func update(roots: [String], enclosingFolder: String?, showHidden: Bool, foldersOnly: Bool, selection: LibrarySource.Destination) {
        _ = view
        if active != selection { pendingReveal = nil; lastRevealed = nil }
        active = selection
        guard sources.isEmpty || self.roots != roots || self.enclosingFolder != enclosingFolder || self.showHidden != showHidden || self.foldersOnly != foldersOnly else {
            selectCurrentRow()
            return
        }
        expandedPaths = expandedPaths.filter { path in
            roots.contains { root in path == root || path.hasPrefix(root == "/" ? root : root + "/") }
        }
        expandedPaths.formUnion(roots.filter { !self.roots.contains($0) })
        self.enclosingFolder = enclosingFolder
        self.roots = roots
        self.foldersOnly = foldersOnly
        self.showHidden = showHidden
        refreshTree()
    }

    /// Re-reads the expanded folders and retains the selection if the item still exists.
    func refreshTree() {
        generation += 1
        for load in loads.values { load.cancel() }
        loads.removeAll()
        sources = [
            LibrarySource(String(localized: "Library"), .heading, children: [
                LibrarySource(String(localized: "Home"), .artifacts(0), symbol: "house"),
                LibrarySource(String(localized: "Inbox"), .artifacts(1), symbol: "tray"),
                LibrarySource(String(localized: "Updated"), .artifacts(2), symbol: "arrow.triangle.2.circlepath"),
                LibrarySource(String(localized: "All Documents"), .all, symbol: "square.stack")
            ]),
            LibrarySource(String(localized: "Reading"), .heading, children: readingItems.filter { !hiddenReading.contains($0.symbol) }),
            LibrarySource(String(localized: "Creative Tools"), .heading, children: [
                LibrarySource(String(localized: "Mind Maps"), .status, symbol: "point.3.connected.trianglepath.dotted"),
                LibrarySource("Excalidraw", .whiteboards, symbol: "pencil.and.outline")
            ]),
            LibrarySource(String(localized: "Folders"), .heading, children: roots.map(LibrarySource.init(folder:)))
        ]
        sources.first?.section = "library"
        sources[1].section = "reading"
        sources[2].section = "creative"
        sources.last?.section = "folders"
        let pins = LibrarySource(String(localized: "Pinned"), .heading, children: organization.pins.map {
            LibrarySource($0.title, $0.isDirectory ? .folder($0.path) : .file($0.path), symbol: $0.isDirectory ? "folder" : "doc")
        })
        pins.section = "pins"
        // An empty section is a drop target for the outline and the reading list.
        if !pins.children.isEmpty || !roots.isEmpty || enclosingFolder != nil || hasListItems {
            sources.insert(pins, at: 1)
        }
        let tags = LibrarySource(String(localized: "Tags"), .heading, children: organization.tags.map {
            LibrarySource($0.name, .tag($0.id), symbol: "circle.fill")
        } + [LibrarySource(String(localized: "Untagged"), .untagged, symbol: "circle.dashed")])
        tags.section = "tags"
        sources.insert(tags, at: sources.count - 1)
        let keepExpanded = contextRoot.map { node in
            node.destination == enclosingFolder.map(LibrarySource.Destination.folder)
                && outline.isItemExpanded(node) && !node.needsLoading
        } ?? false
        contextRoot = enclosingFolder.map(LibrarySource.init(folder:))
        if let contextRoot {
            sources.insert(LibrarySource(String(localized: "Enclosing Folder"), .heading, children: [contextRoot]), at: 1)
            sources[1].section = "context"
        }
        let available = sources
        sources = sidebarLayout.order.compactMap { section in
            guard !sidebarLayout.hidden.contains(section) else { return nil }
            return available.first { $0.section == section.rawValue }
        }
        isUpdating = true
        defer { isUpdating = false }
        outline.reloadData()
        for source in sources where !organization.collapsed.contains(source.section ?? "") { outline.expandItem(source) }
        if keepExpanded, let contextRoot, sources.contains(where: { $0.section == "context" }) { outline.expandItem(contextRoot) }
        if let folders = folderGroup, outline.isItemExpanded(folders) { expandRememberedFolders(folders.children) }
        selectCurrentRow()
    }

    /// Keep existing rows attached while a changed directory is being read.
    func refreshDirectories(_ paths: Set<String>, all: Bool = false) {
        func visit(_ node: LibrarySource) {
            guard case .folder(let path) = node.destination else { return }
            if all || paths.contains(path) {
                node.invalidated = true
                if outline.isItemExpanded(node), outline.row(forItem: node) >= 0 {
                    loadChildren(of: node, path: path)
                } else if node.children.isEmpty {
                    outline.reloadItem(node)
                }
            }
            for child in node.children where child.item?.isDirectory == true { visit(child) }
        }
        if let contextRoot, !contextRoot.needsLoading { visit(contextRoot) }
        folderGroup?.children.forEach(visit)
    }

    private func reconcile(_ node: LibrarySource, with incoming: [LibrarySource]) {
        let existing = Dictionary(uniqueKeysWithValues: node.children.compactMap { child in
            child.item.map { ($0, child) }
        })
        let next = incoming.map { child -> LibrarySource in
            guard let item = child.item, let prior = existing[item], prior.symbol == child.symbol,
                  prior.title.utf8.elementsEqual(child.title.utf8) else { return child }
            return prior
        }
        let old = node.children
        guard !next.elementsEqual(old, by: { $0 === $1 }) else { return }
        let visible = outline.visibleRect
        let top = outline.rows(in: visible).location
        let anchor = top != NSNotFound && top < outline.numberOfRows ? outline.item(atRow: top) as? LibrarySource : nil
        let offset = anchor != nil ? visible.minY - outline.rect(ofRow: top).minY : 0
        let selected = outline.item(atRow: outline.selectedRow) as? LibrarySource
        let before = isUpdating
        isUpdating = true
        defer { isUpdating = before }
        if outline.isItemExpanded(node), !old.isEmpty, !next.isEmpty {
            let difference = next.map(ObjectIdentifier.init).difference(from: old.map(ObjectIdentifier.init))
            let removed = IndexSet(difference.removals.compactMap { if case .remove(let index, _, _) = $0 { return index }; return nil })
            let inserted = IndexSet(difference.insertions.compactMap { if case .insert(let index, _, _) = $0 { return index }; return nil })
            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            outline.beginUpdates()
            node.children = next
            if !removed.isEmpty { outline.removeItems(at: removed, inParent: node, withAnimation: []) }
            if !inserted.isEmpty { outline.insertItems(at: inserted, inParent: node, withAnimation: []) }
            outline.endUpdates()
            NSAnimationContext.endGrouping()
            outline.layoutSubtreeIfNeeded()
            expandRememberedFolders(inserted.map { next[$0] })
        } else {
            node.children = next
            outline.reloadItem(node, reloadChildren: true)
        }
        if let selected, outline.row(forItem: selected) >= 0 {
            let row = outline.row(forItem: selected)
            if outline.selectedRow != row { outline.selectRowIndexes([row], byExtendingSelection: false) }
        } else { selectCurrentRow() }
        if let anchor, outline.row(forItem: anchor) >= 0 {
            let y = outline.rect(ofRow: outline.row(forItem: anchor)).minY + offset
            if abs(y - outline.visibleRect.minY) > 0.5, let scroll = outline.enclosingScrollView {
                scroll.contentView.scroll(to: NSPoint(x: visible.minX, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
    }

    func apply(_ change: LibraryRelocation) {
        var icons = folderIcons.filter { !change.includes($0.key) }
        for (path, icon) in folderIcons where change.includes(path) {
            if let destination = change.path(path) { icons[destination] = icon }
        }
        folderIcons = icons
        if let pins = sources.first(where: { $0.section == "pins" }) {
            reconcile(pins, with: organization.pins.map {
                LibrarySource($0.title, $0.isDirectory ? .folder($0.path) : .file($0.path), symbol: $0.isDirectory ? "folder" : "doc")
            })
        }
        expandedPaths = Set(expandedPaths.compactMap(change.path))
        pendingReveal = nil
        lastRevealed = nil
    }

    func reveal(_ path: String, explicit: Bool = false) {
        if explicit, sidebarLayout.hidden.contains(.folders), roots.contains(where: { LibraryQuery.isInside(path, $0) }) {
            sidebarLayout.toggle(.folders)
            refreshTree()
        }
        guard let folders = folderGroup, roots.contains(where: { LibraryQuery.isInside(path, $0) }) else {
            if explicit, let contextRoot, let group = sources.first(where: { $0.section == "context" }) {
                outline.expandItem(group)
                outline.expandItem(contextRoot)
            }
            return
        }
        guard explicit || lastRevealed != path else { return }
        lastRevealed = path
        if explicit { outline.expandItem(folders) }
        guard outline.isItemExpanded(folders) else { return }
        pendingReveal = path
        active = .file(path)
        selectCurrentRow()
    }

    private func selectCurrentRow() {
        if let path = pendingReveal, let folders = folderGroup {
            var nodes = folders.children
            while let folder = nodes.first(where: { node in
                if case .folder(let root) = node.destination { return LibraryQuery.isInside(path, root) }
                return false
            }) {
                outline.expandItem(folder)
                if folder.needsLoading { return }
                nodes = folder.children
            }
            pendingReveal = nil
            if let node = nodes.first(where: { $0.destination == .file(path) }), outline.row(forItem: node) >= 0 {
                let row = outline.row(forItem: node)
                let previous = isUpdating
                isUpdating = true
                outline.selectRowIndexes([row], byExtendingSelection: false)
                outline.scrollRowToVisible(row)
                isUpdating = previous
                return
            }
        }
        if (outline.item(atRow: outline.selectedRow) as? LibrarySource)?.destination == active { return }
        let wasUpdating = isUpdating
        isUpdating = true
        defer { isUpdating = wasUpdating }
        if let index = (0..<outline.numberOfRows).first(where: {
            (outline.item(atRow: $0) as? LibrarySource)?.destination == active
        }) { outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        else { outline.deselectAll(nil) }
    }

    private func expandRememberedFolders(_ nodes: [LibrarySource]) {
        for node in nodes {
            guard case .folder(let path) = node.destination, expandedPaths.contains(path) else { continue }
            outline.expandItem(node)
            loadChildren(of: node, path: path)
        }
    }

    private func loadChildren(of node: LibrarySource, path: String) {
        let id = ObjectIdentifier(node)
        guard node.needsLoading || node.invalidated, loads[id] == nil, let loadFolder else { return }
        let initial = node.needsLoading
        node.invalidated = false
        let generation = self.generation
        let foldersOnly = self.foldersOnly
        let siblingsOnly = node === contextRoot
        let showHidden = self.showHidden
        loads[id] = Task { [weak self, weak node] in
            let children: [LibrarySource]
            do {
                let entries = try await loadFolder(path, showHidden)
                if siblingsOnly {
                    // The temporary section lists siblings only. Library folders own recursive navigation.
                    children = entries.filter { !$0.isDirectory }.map(LibrarySource.init(entry:))
                } else {
                    children = entries.filter { !foldersOnly || $0.isDirectory }.map(LibrarySource.init(entry:))
                }
            } catch is CancellationError {
                guard let self, let node, self.generation == generation else { return }
                self.loads.removeValue(forKey: id)
                self.outline.collapseItem(node)
                return
            } catch {
                children = [LibrarySource(error.localizedDescription, .status)]
            }
            guard let self, !Task.isCancelled, self.generation == generation else { return }
            self.loads.removeValue(forKey: id)
            guard let node else { return }
            guard self.outline.row(forItem: node) >= 0 else { node.invalidated = true; return }
            defer {
                if node.invalidated && self.outline.isItemExpanded(node) { self.loadChildren(of: node, path: path) }
            }
            let expanded = self.outline.isItemExpanded(node)
            let rows = children.isEmpty
                ? [LibrarySource(String(localized: "No visible files"), .status)] : children
            if !initial {
                if expanded { self.reconcile(node, with: rows) }
                else { node.invalidated = true }
                return
            }
            node.children = rows
            node.needsLoading = false
            self.isUpdating = true
            defer { self.isUpdating = false }
            self.outline.reloadItem(node, reloadChildren: true)
            if expanded {
                self.outline.expandItem(node)
                self.expandRememberedFolders(children)
            }
            self.selectCurrentRow()
        }
    }

    private func beginRename() -> Bool {
        let row = outline.selectedRow
        guard outline.numberOfSelectedRows == 1, row >= 0,
              let node = outline.item(atRow: row) as? LibrarySource, let item = node.item,
              let content = outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? SourceRowView,
              let field = content.arrangedSubviews.compactMap({ $0 as? SidebarNameField }).first else { return false }
        field.beginRename(item.url.lastPathComponent) { [weak self, weak node] name in
            guard let self, let node, outline.row(forItem: node) >= 0, node.item?.path == item.path else { return }
            onRename?(item, name)
        }
        return true
    }

    private func setPinned(_ items: [LibraryItem], pinned: Bool) {
        let paths = Set(items.map(\.path))
        organization.pins.removeAll { paths.contains($0.path) }
        if pinned {
            organization.pins.insert(contentsOf: items, at: 0)
            organization.collapsed.remove("pins")
            if sidebarLayout.hidden.contains(.pins) { sidebarLayout.toggle(.pins) }
        }
        onSave?(organization)
        refreshTree()
    }

    private func batchMenu(_ items: [LibraryItem]) -> NSMenu {
        let menu = NSMenu()
        let paths = Set(items.map(\.path))
        menu.command(String(localized: "Copy Paths")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(items.map(\.path).joined(separator: "\n"), forType: .string)
        }
        menu.command(String(localized: "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
        menu.command(String(localized: "Pin to Sidebar")) { [weak self] in self?.setPinned(items, pinned: true) }
        if organization.pins.contains(where: { paths.contains($0.path) }) {
            menu.command(String(localized: "Unpin from Sidebar")) { [weak self] in self?.setPinned(items, pinned: false) }
        }
        if !items.contains(where: \.isDirectory), !organization.tags.isEmpty {
            let tags = menu.submenu(String(localized: "Tags"))
            for tag in organization.tags {
                let remove = paths.isSubset(of: tag.paths)
                tags.command(tag.name) { [weak self] in self?.assign(paths, to: tag.id, remove: remove) }.state = remove ? .on : .off
            }
        }
        return menu
    }

    private func menu(for row: Int) -> NSMenu? {
        guard row >= 0, let node = outline.item(atRow: row) as? LibrarySource else { return nil }
        if outline.isRowSelected(row), outline.numberOfSelectedRows > 1 {
            var seen = Set<String>()
            let items = outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? LibrarySource)?.item }.filter { seen.insert($0.path).inserted }
            return items.isEmpty ? nil : batchMenu(items)
        }
        if case .tag(let id) = node.destination { return manageTag(id) }
        if let section = node.section.flatMap(SidebarSection.init(rawValue:)) { return sectionMenu(section) }
        guard let item = node.item else { return nil }
        let menu = onMenu?(item) ?? NSMenu()
        let path = item.path
        if organization.pins.contains(where: { $0.path == path }) {
            menu.command(String(localized: "Unpin from Sidebar")) { [weak self] in self?.pin(item, remove: true) }
        } else {
            menu.command(String(localized: "Pin to Sidebar")) { [weak self] in self?.pin(item) }
        }
        guard item.isDirectory else { return menu }
        appendFolderActions(to: menu, path: path)
        return menu
    }

    private func appendFolderActions(to menu: NSMenu, path: String) {
        if let position = roots.firstIndex(of: path) {
            for delta in [-1, 1] where roots.indices.contains(position + delta) {
                menu.command(delta < 0 ? String(localized: "Move Up") : String(localized: "Move Down")) { [weak self] in
                    guard let self, roots.indices.contains(position + delta), roots.firstIndex(of: path) == position else { return }
                    var reordered = roots
                    reordered.swapAt(position, position + delta)
                    onOrder?(reordered)
                }
            }
        }
        let icons = menu.submenu(String(localized: "Folder Icon"))
        for (name, symbol) in [(String(localized: "Default"), "folder"), (String(localized: "Favorites"), "star"), (String(localized: "Reading"), "book"), (String(localized: "Work"), "briefcase"), (String(localized: "Code"), "chevron.left.forwardslash.chevron.right")] {
            let entry = icons.command(name) { [weak self] in
                self?.folderIcons[path] = symbol == "folder" ? nil : symbol
                self?.refreshTree()
            }
            entry.image = LibraryInk.image(symbol)
            entry.state = (folderIcons[path] ?? "folder") == symbol ? .on : .off
        }
        let colors = menu.submenu(String(localized: "Folder Color"))
        colors.command(String(localized: "Default")) { [weak self] in self?.setColor(nil, path) }
        for index in LibraryPalette.colors.indices {
            colors.command(LibraryPalette.names[index]) { [weak self] in self?.setColor(index, path) }.image = LibraryPalette.dot(index)
        }
        let refresh = menu.addItem(withTitle: String(localized: "Refresh Folders"), action: #selector(refreshFolders), keyEquivalent: "")
        refresh.target = self
        if folderGroup?.children.contains(where: { $0.destination == .folder(path) }) == true {
            let remove = menu.addItem(withTitle: String(localized: "Remove from Library"), action: #selector(removeFolder(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = path
        }
    }

    func pin(_ item: LibraryItem, remove: Bool = false, index: Int? = nil) {
        organization.pins.removeAll { $0.path == item.path }
        if !remove {
            if sidebarLayout.hidden.contains(.pins) { sidebarLayout.toggle(.pins) }
            organization.pins.insert(LibraryItem(path: item.path, directory: item.isDirectory), at: min(index ?? 0, organization.pins.count))
            organization.collapsed.remove("pins")
        }
        onSave?(organization)
        refreshTree()
    }

    private func setColor(_ color: Int?, _ path: String) {
        organization.colors[path] = color
        onSave?(organization)
        refreshTree()
    }

    @objc private func refreshFolders() {
        refreshTree()
        onRefresh?()
    }
    @objc private func removeFolder(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { onRemove?(path) }
    }
}

extension LibrarySidebar: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        if case .tag(let id) = (item as? LibrarySource)?.destination {
            let writer = NSPasteboardItem()
            writer.setString(id.uuidString, forType: tagType)
            return writer
        }
        guard let value = (item as? LibrarySource)?.item, let data = try? JSONEncoder().encode(value) else { return nil }
        let writer = NSPasteboardItem()
        writer.setData(data, forType: dragType)
        return writer
    }

    private func dragged(_ info: NSDraggingInfo) -> LibraryItem? {
        guard info.draggingPasteboard.pasteboardItems?.count == 1,
              info.draggingSource as? NSOutlineView === outline || acceptsReadingDrag?(info.draggingSource) == true,
              let data = info.draggingPasteboard.data(forType: dragType) else { return nil }
        return try? JSONDecoder().decode(LibraryItem.self, from: data)
    }

    private func multipleDraggedItems(_ info: NSDraggingInfo) -> [LibraryItem]? {
        guard info.draggingSource as? NSOutlineView === outline,
              let records = info.draggingPasteboard.pasteboardItems, records.count > 1 else { return nil }
        let values = records.compactMap { $0.data(forType: dragType) }.compactMap { try? JSONDecoder().decode(LibraryItem.self, from: $0) }
        var seen = Set<String>()
        return values.count == records.count ? values.filter { seen.insert($0.path).inserted } : []
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        if let header = info.draggingSource as? SidebarHeader, header.isDescendant(of: outline), header.section != nil {
            let y = outline.convert(info.draggingLocation, from: nil).y
            let target = sources.firstIndex { source in
                outline.rect(ofRow: outline.row(forItem: source)).midY > y
            } ?? sources.count
            outline.setDropItem(nil, dropChildIndex: target)
            return .move
        }
        guard let node = item as? LibrarySource else { return [] }
        if let batch = multipleDraggedItems(info) {
            guard !batch.isEmpty else { return [] }
            if node.section == "pins" { return .copy }
            if case .tag = node.destination, !batch.contains(where: \.isDirectory) { return .copy }
            return []
        }
        if node.section == "tags", info.draggingSource as? NSOutlineView === outline,
           info.draggingPasteboard.string(forType: tagType) != nil { return .move }
        if case .tag = node.destination, dragged(info)?.isDirectory == false { return .copy }
        guard let value = dragged(info) else {
            return node.section == "folders" && info.draggingPasteboard.availableType(from: [.fileURL]) != nil ? .copy : []
        }
        if node.section == "pins" || node.destination == .favorites { return .copy }
        if case .folder(let path) = node.destination, index == NSOutlineViewDropOnItemIndex,
           !LibraryQuery.isInside(path, value.path), path != value.url.deletingLastPathComponent().path {
            return NSEvent.modifierFlags.contains(.option) ? .copy : .move
        }
        if node.section == "folders", roots.contains(value.path) { return .move }
        return []
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        if let header = info.draggingSource as? SidebarHeader, let section = header.section,
           header.window === outline.window, item == nil, (0...sources.count).contains(index) {
            let target = index < sources.count ? sources[index].section.flatMap(SidebarSection.init(rawValue:)) : nil
            sidebarLayout.move(section, before: target)
            refreshTree()
            return true
        }
        guard let node = item as? LibrarySource else { return false }
        if let batch = multipleDraggedItems(info) {
            guard !batch.isEmpty else { return false }
            if node.section == "pins" { setPinned(batch, pinned: true); return true }
            if case .tag(let id) = node.destination, !batch.contains(where: \.isDirectory) {
                assign(Set(batch.map(\.path)), to: id)
                return true
            }
            return false
        }
        if node.section == "tags", info.draggingSource as? NSOutlineView === outline,
           let id = info.draggingPasteboard.string(forType: tagType),
           let old = organization.tags.firstIndex(where: { $0.id.uuidString == id }) {
            var tags = organization.tags
            let tag = tags.remove(at: old)
            tags.insert(tag, at: max(0, min(index - (old < index ? 1 : 0), tags.count)))
            saveTags(tags)
            return true
        }
        if case .tag(let id) = node.destination, let file = dragged(info), !file.isDirectory {
            assign([file.path], to: id)
            return true
        }
        guard let value = dragged(info) else {
            guard node.section == "folders", let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return false }
            let directories = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            guard !directories.isEmpty else { return false }
            onImport?(directories)
            return true
        }
        if case .folder(let path) = node.destination, index == NSOutlineViewDropOnItemIndex {
            onTransfer?(value, URL(fileURLWithPath: path), NSEvent.modifierFlags.contains(.option))
            return true
        }
        if node.section == "pins" {
            let old = organization.pins.firstIndex { $0.path == value.path } ?? Int.max
            pin(value, index: max(0, index - (old < index ? 1 : 0)))
        } else if node.destination == .favorites { onFavorite?(value) }
        else if node.section == "folders", let old = roots.firstIndex(of: value.path) {
            var ordered = roots
            ordered.remove(at: old)
            ordered.insert(value.path, at: max(0, min(index - (old < index ? 1 : 0), ordered.count)))
            onOrder?(ordered)
        } else { return false }
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? LibrarySource)?.children.count ?? sources.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? LibrarySource)?.children ?? sources)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? LibrarySource else { return false }
        return node.invalidated || !node.children.isEmpty
    }

    /// Reserves extra space above each navigation block without adding spacer rows.
    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let node = item as? LibrarySource, node.destination == .heading else { return outlineView.rowHeight }
        return node === sources.first ? 28 : SidebarMetrics.heading
    }

    // Standard outline rows keep the native disclosure button visible without hover.
    func outlineView(_ outlineView: NSOutlineView, selectionIndexesForProposedSelection indexes: IndexSet) -> IndexSet {
        guard indexes.count > 1 else { return indexes }
        let files = indexes.filter { (outlineView.item(atRow: $0) as? LibrarySource)?.item != nil }
        if outlineView.clickedRow >= 0, !files.contains(outlineView.clickedRow), indexes.contains(outlineView.clickedRow) {
            return IndexSet(integer: outlineView.clickedRow)
        }
        return IndexSet(files)
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let node = item as? LibrarySource else { return false }
        return node.destination != .heading && node.destination != .status
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        guard let node = item as? LibrarySource else { return nil }
        let id = NSUserInterfaceItemIdentifier("SourceHoverRow")
        let row = outlineView.makeView(withIdentifier: id, owner: self) as? SourceHoverRow ?? SourceHoverRow()
        row.identifier = id
        row.onGuideChange = { [weak outline] in outline?.scheduleGuides() }
        row.showsHighlight = node.destination != .heading && node.destination != .status
        switch node.destination {
        case .file, .folder:
            row.animatesOnClick = (outlineView.parent(forItem: node) as? LibrarySource)?.section != "pins"
        default:
            row.animatesOnClick = false
        }
        return row
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? LibrarySource else { return nil }
        let label = SidebarNameField(labelWithString: node.title)
        label.lineBreakMode = .byTruncatingTail
        if node.destination == .heading {
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            let header = SidebarHeader(views: [label])
            header.section = node.section.flatMap(SidebarSection.init(rawValue:))
            if let section = header.section {
                header.showMenu = { [weak self] in self?.sectionMenu(section) }
            }
            header.spacing = 4
            header.alignment = .centerY
            if node.children.isEmpty, node.section == "pins" || node.section == "folders" {
                let symbol = node.section == "pins" ? "pin" : "folder"
                let hint = SidebarSymbolView(image: LibraryInk.image(symbol) ?? NSImage())
                hint.symbol = symbol
                hint.contentTintColor = .secondaryLabelColor
                hint.setAccessibilityElement(false)
                header.addArrangedSubview(hint)
            }
            header.addArrangedSubview(NSView())
            header.installActions()
            return header
        }
        if node.destination == .status && node.symbol.isEmpty {
            label.textColor = .secondaryLabelColor
            return label
        }
        let content = SourceRowView(label: label, symbol: node.symbol)
        content.icon.image = LibraryInk.image(node.symbol)
        switch node.destination {
        case .whiteboards:
            content.icon.contentTintColor = .systemOrange
            content.toolTip = "Excalidraw"
        case .status:
            label.textColor = .secondaryLabelColor
            content.icon.contentTintColor = .systemIndigo
            content.toolTip = String(localized: "Preview")
            content.setAccessibilityEnabled(false)
        case .favorites: content.icon.contentTintColor = .systemOrange
        case .later: content.icon.contentTintColor = .systemTeal
        case .artifacts(0): content.icon.contentTintColor = .controlAccentColor
        case .folder(let path):
            content.toolTip = path
            if let color = organization.colors[path], LibraryPalette.colors.indices.contains(color) {
                content.icon.contentTintColor = LibraryPalette.colors[color]
            }
            if let custom = folderIcons[path] {
                content.icon.symbol = custom
                content.icon.image = LibraryInk.image(custom)
            } else if outlineView.isItemExpanded(node) {
                content.icon.symbol = "folder.open"
                content.icon.image = Self.openFolderImage
            }
        case .tag(let id):
            if let tag = organization.tags.first(where: { $0.id == id }) {
                content.icon.contentTintColor = LibraryPalette.colors[tag.color]
                let count = NSTextField(labelWithString: String(tag.paths.count))
                count.textColor = .secondaryLabelColor
                count.font = .systemFont(ofSize: 11)
                label.setContentHuggingPriority(.defaultLow, for: .horizontal)
                content.addArrangedSubview(count)
            }
        case .file(let path):
            let tags = organization.tags.filter { $0.paths.contains(path) }
            content.toolTip = ([path] + tags.map(\.name)).joined(separator: "\n")
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            for tag in tags.prefix(2) {
                let dot = NSImageView(image: LibraryPalette.dot(tag.color))
                dot.setAccessibilityLabel(tag.name)
                content.addArrangedSubview(dot)
            }
            if tags.count > 2 { content.addArrangedSubview(NSTextField(labelWithString: "+\(tags.count - 2)")) }
        default: break
        }
        return content
    }

    private func resumeInvalidatedChildren(of node: LibrarySource) {
        for child in node.children {
            guard case .folder(let path) = child.destination, outline.isItemExpanded(child) else { continue }
            if child.invalidated || child.needsLoading { loadChildren(of: child, path: path) }
            resumeInvalidatedChildren(of: child)
        }
    }

    func outlineViewItemWillExpand(_ notification: Notification) {
        outline.scheduleGuides(animated: !isUpdating)
        animateSectionChange(notification)
    }

    func outlineViewItemWillCollapse(_ notification: Notification) {
        outline.scheduleGuides(animated: !isUpdating)
        animateSectionChange(notification)
    }

    /// Blends the old and new layouts only for visible section changes.
    private func animateSectionChange(_ notification: Notification) {
        guard !isUpdating, outline.window?.isVisible == true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let node = notification.userInfo?["NSObject"] as? LibrarySource,
              node.section != nil else { return }
        let transition = CATransition()
        transition.type = .fade
        transition.duration = SidebarMotion.section
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        outline.layer?.add(transition, forKey: "sectionChange")
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? LibrarySource else { return }
        if let key = node.section {
            if !isUpdating {
                organization.collapsed.remove(key)
                onSave?(organization)
                if key == "folders" { expandRememberedFolders(node.children) }
                resumeInvalidatedChildren(of: node)
            }
            return
        }
        guard case .folder(let path) = node.destination else { return }
        if node !== contextRoot { expandedPaths.insert(path) }
        loadChildren(of: node, path: path)
        resumeInvalidatedChildren(of: node)
        if pendingReveal == nil { selectCurrentRow() }
        updateFolderIcon(for: node)
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? LibrarySource else { return }
        if !isUpdating, let key = node.section {
            pendingReveal = nil
            organization.collapsed.insert(key)
            onSave?(organization)
        }
        guard case .folder(let path) = node.destination else { return }
        if !isUpdating { pendingReveal = nil; expandedPaths.remove(path) }
        updateFolderIcon(for: node)
    }

    private func updateFolderIcon(for node: LibrarySource) {
        let row = outline.row(forItem: node)
        guard row >= 0,
              let view = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? SourceRowView else { return }
        if case .folder(let path) = node.destination, folderIcons[path] != nil { return }
        let expanded = outline.isItemExpanded(node)
        view.icon.playback.stop()
        view.icon.symbol = expanded ? "folder.open" : node.symbol
        view.icon.image = expanded ? Self.openFolderImage : LibraryInk.image(node.symbol)
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        outline.scheduleGuides(animated: true)
        guard !isUpdating, outline.numberOfSelectedRows == 1, let item = outline.item(atRow: outline.selectedRow) as? LibrarySource else { return }
        if item === contextRoot {
            if outline.isItemExpanded(item) { outline.collapseItem(item) }
            else { outline.expandItem(item) }
            selectCurrentRow()
            return
        }
        pendingReveal = nil
        lastRevealed = nil
        active = item.destination
        onSelect?(active)
    }
}

private final class SidebarSurface: NSView {
    private let material = NSVisualEffectView()
    private let fade = CAGradientLayer()
    var isOpaqueBackground = false { didSet { updateMaterial() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        material.material = .sidebar
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.autoresizingMask = [.width, .height]
        material.frame = bounds
        material.setAccessibilityElement(false)
        addSubview(material)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.locations = [0, 0.55, 1]
        material.layer?.addSublayer(fade)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateMaterial),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        updateMaterial()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = material.bounds
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateMaterial()
    }

    @objc private func updateMaterial() {
        material.isHidden = isOpaqueBackground || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let base = dark ? NSColor(srgbRed: 0.13, green: 0.15, blue: 0.16, alpha: 1) : .windowBackgroundColor
            fade.colors = [0.08, 0.42, 0.94].map { base.withAlphaComponent($0).cgColor }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if material.isHidden {
            NSColor.windowBackgroundColor.setFill()
            dirtyRect.fill()
        }
        super.draw(dirtyRect)
    }
}

/// Plays a single effect without changing the icon's frame or hit area.
@MainActor
private func animateSidebarIcon(_ view: NSView) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    if let icon = view as? SidebarSymbolView {
        icon.playback.play(icon, image: \.image, symbol: icon.symbol)
    } else if let button = view as? SidebarButton {
        button.playback.play(button, image: \.image, symbol: button.symbol)
    } else if view is NSButton {
        view.wantsLayer = true
        let nudge = CAKeyframeAnimation(keyPath: "transform.translation.x")
        nudge.calculationMode = .discrete
        nudge.values = [0, 0.5, 1, 1.5, 2, 1.5, 1, 0.5, 0]
        nudge.duration = 0.27
        view.layer?.add(nudge, forKey: "disclosureHint")
    }
}

/// Tracks the full footer button, including the padding around its image.
private final class SidebarButton: NSButton {
    let playback = SidebarIconPlayback()
    var symbol = ""
    private lazy var hoverArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                                owner: self, userInfo: nil)

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, !trackingAreas.contains(hoverArea) { addTrackingArea(hoverArea) }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        animateSidebarIcon(self)
    }
}

private final class SourceHoverRow: NSTableRowView {
    var onGuideChange: (() -> Void)?

    var showsHighlight = true
    var animatesOnClick = false
    private let highlight = CALayer()
    private var hovered = false {
        didSet { if hovered != oldValue { onGuideChange?() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        highlight.cornerRadius = SidebarMetrics.radius
        highlight.opacity = 0
        layer?.insertSublayer(highlight, at: 0)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        highlight.frame = bounds.insetBy(dx: 5, dy: 1)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlight(animated: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hovered = window.map { $0.isKeyWindow && visibleRect.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
        updateHighlight(animated: false)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        hovered = false
        updateHighlight(animated: false)
    }

    override var isSelected: Bool { didSet { updateHighlight(animated: false) } }
    override func mouseEntered(with event: NSEvent) {
        hovered = true
        updateHighlight(animated: true)
        guard !animatesOnClick else { return }
        for child in subviews {
            if let stack = child as? NSStackView {
                stack.arrangedSubviews.forEach { animateSidebarIcon($0) }
            } else if child is NSButton {
                animateSidebarIcon(child)
            }
        }
    }
    override func mouseExited(with event: NSEvent) { hovered = false; updateHighlight(animated: true) }

    private func updateHighlight(animated: Bool) {
        let opacity: Float = isSelected ? 1 : (showsHighlight && hovered ? 0.45 : 0)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            highlight.backgroundColor = SidebarPalette.selection.cgColor
        }
        if isSelected || window == nil { highlight.removeAnimation(forKey: "opacity") }
        guard highlight.opacity != opacity else { return }
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = highlight.presentation()?.opacity ?? highlight.opacity
            fade.toValue = opacity
            fade.duration = SidebarMotion.hover
            highlight.add(fade, forKey: "opacity")
        } else {
            highlight.removeAnimation(forKey: "opacity")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.opacity = opacity
        CATransaction.commit()
    }
}

/// Expanded folders replace their symbol with a custom drawing.
private final class SidebarSymbolView: NSImageView {
    let playback = SidebarIconPlayback()
    var symbol = ""
}

private final class SourceRowView: NSStackView {
    let icon = SidebarSymbolView()

    static func iconSize(for symbol: String) -> CGFloat {
        switch symbol {
        case "bookmark": 17
        case "point.3.connected.trianglepath.dotted": 22
        default: SidebarMetrics.icon
        }
    }

    init(label: NSTextField, symbol: String) {
        super.init(frame: .zero)
        icon.symbol = symbol
        icon.contentTintColor = .labelColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        // Compensate for the tall bookmark and the sparse triangular glyph.
        let size = Self.iconSize(for: symbol)
        let inset = (19 - size) / 2
        icon.widthAnchor.constraint(equalToConstant: size).isActive = true
        icon.heightAnchor.constraint(equalToConstant: size).isActive = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.font = .systemFont(ofSize: 13, weight: .regular)
        spacing = 11
        alignment = .centerY
        addArrangedSubview(icon)
        setCustomSpacing(11 + inset, after: icon)
        addArrangedSubview(label)
    }

    required init?(coder: NSCoder) { nil }
}

private final class SourceOutline: NSOutlineView {
    var onMenu: ((Int) -> NSMenu?)?

    var renameSelection: (() -> Bool)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
           renameSelection?() == true { return }
        super.keyDown(with: event)
    }

    private let guides = FolderGuides()
    private var guidesPending = false
    private var animateStructure = false

    override func layout() {
        super.layout()
        scheduleGuides()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        scheduleGuides()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        scheduleGuides()
    }

    // AppKit updates row geometry and tracking areas in separate callbacks.
    func scheduleGuides(animated: Bool = false) {
        animateStructure = animateStructure || animated
        guard !guidesPending else { return }
        guidesPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.guidesPending = false
            let animated = self.animateStructure
            self.animateStructure = false
            self.guides.refresh(in: self, animateStructure: animated)
        }
    }

    private var disclosureInset: CGFloat { bounds.width < 200 ? 12 : 20 }

    private func contentOrigin(forRow row: Int) -> CGFloat {
        let node = item(atRow: row) as? LibrarySource
        let leading: CGFloat = switch node?.destination {
        case .folder, .file: 28
        case .status where node?.symbol.isEmpty == true: 28
        default: 20
        }
        return leading + CGFloat(max(0, level(forRow: row) - 1)) * indentationPerLevel
    }

    /// Aligns headings with top-level icons while retaining each folder's indentation.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        guard column == 0, row >= 0, let node = item(atRow: row) as? LibrarySource else { return frame }
        frame.origin.x = contentOrigin(forRow: row) + (19 - SourceRowView.iconSize(for: node.symbol)) / 2
        frame.size.width = max(0, bounds.width - frame.minX - (node.section == nil ? 16 : disclosureInset + 15))
        return frame
    }

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        var frame = super.frameOfOutlineCell(atRow: row)
        guard row >= 0, frame.width > 0, let node = item(atRow: row) as? LibrarySource else { return frame }
        if node.section != nil {
            frame.origin.x = bounds.width - disclosureInset - frame.width
            return frame
        }
        frame.origin.x = contentOrigin(forRow: row) - frame.width
        guard case .folder = node.destination, frame.height > 8 else { return frame }
        // AppKit draws the disclosure glyph relative to the button's top edge.
        return frame.insetBy(dx: 0, dy: max(0, (frame.height - 19) / 2))
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?(row(at: convert(event.locationInWindow, from: nil))) }
}
