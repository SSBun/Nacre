import AppKit
import UniformTypeIdentifiers
import NacreDomain
import struct NacreDomain.LibraryItem
import NacreApplication

private final class LibrarySplitView: NSSplitView {
    weak var listItem: NSSplitViewItem?
    weak var detailItem: NSSplitViewItem?
    weak var inspectorItem: NSSplitViewItem?

    override func drawDivider(in rect: NSRect) {
        // A collapsed pane can retain its old frame. Only draw actual boundaries
        // of the detail view, never a divider inside its transparent gallery.
        guard let detail = detailItem?.viewController.view, detail.window != nil else { return }
        let frame = detail.convert(detail.bounds, to: self)
        let listEdge = listItem?.isCollapsed == false && abs(rect.maxX - frame.minX) < 0.5
        let inspectorEdge = inspectorItem?.isCollapsed == false && abs(rect.minX - frame.maxX) < 0.5
        if listEdge || inspectorEdge { super.drawDivider(in: rect) }
    }
}

@MainActor
package final class LibraryWindow: NSWindowController {
    private let files: any LibraryFileAccess
    private let diagnostics: any DiagnosticSettings
    private let store: any LibraryRepository
    private let split = NSSplitViewController()
    package var onOpenSettings: (() -> Void)?
    private let sidebar = LibrarySidebar()
    private let browser = LibraryBrowser()
    package var onOpenReadingSettings: (() -> Void)?
    private var canAdjustAppearance: Bool {
        showingReader && activeEditor == nil && currentItem.map { ["markdown", "html"].contains(DocumentData.kind(of: $0.url)) } == true
    }

    @objc package func showReadingAppearance() {
        guard canAdjustAppearance else { return }
        onOpenReadingSettings?()
    }

    private lazy var journal = ReadingJournal(store: store)
    private var readingClock: Timer?
    private var countingTime: Bool {
        window?.isKeyWindow == true && window?.occlusionState.contains(.visible) == true &&
            NSApp.isActive && showingReader && activeEditor == nil &&
            [CGEventType.keyDown, .leftMouseDown, .scrollWheel, .mouseMoved].contains {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < 180
            }
    }

    package func flushReadingTime() { journal.tick(active: false) }
    package func windowDidResignKey(_ notification: Notification) { flushReadingTime() }
    package func windowDidBecomeKey(_ notification: Notification) {
        readingClock?.fireDate = Date(timeIntervalSinceNow: 2)
        journal.tick(active: countingTime)
    }

    private func finishReading() {
        comparison?.cancel()
        comparison = nil
        hasReadingChanges = false
        readingClock?.invalidate()
        readingClock = nil
        journal.end()
    }

    private let focusMode = FocusMode()
    private let readingList = ReadingList()
    private var artifactList: ArtifactPanel?
    private var artifactSession: ArtifactWorkspace?
    private var artifactCategory = 0
    private var whiteboardMode = 0
    private var modeIndex: Int {
        if artifactList != nil { return 2 }
        if library.query.location == .whiteboards { return whiteboardMode }
        return store.state.columns == true ? 2 : (store.state.gallery ? 0 : 1)
    }
    private var usesColumns: Bool { modeIndex == 2 }
    private let reader: DocumentReader
    private let reading = ReadingPane()
    private let inspector = DocumentInspector()
    private let surfaces = LibrarySurface()
    private let content = NSViewController()
    private lazy var detailItem = NSSplitViewItem(viewController: content)
    private let listHost = NSViewController()
    private lazy var listItem = NSSplitViewItem(contentListWithViewController: listHost)
    private var inlineList = false
    private var arranging = false
    private var layoutReady = false
    private var wantsSidebar = !UserDefaults.standard.bool(forKey: "NacreSidebarHidden")
    private var wantsInspector = UserDefaults.standard.bool(forKey: "NacreInspectorVisible")
    private var showFiles: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: "NacreColumnFiles") == nil || defaults.bool(forKey: "NacreColumnFiles")
    }

    private lazy var sidebarItem: NSSplitViewItem = {
        let item = NSSplitViewItem(sidebarWithViewController: sidebar)
        item.minimumThickness = 180
        item.maximumThickness = 320
        item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        // Preserve the sidebar width on window resize while allowing divider drags.
        item.holdingPriority = .init(rawValue: 254)
        item.canCollapseFromWindowResize = true
        item.canCollapse = true
        return item
    }()
    private lazy var inspectorItem: NSSplitViewItem = {
        let item = NSSplitViewItem(inspectorWithViewController: inspector)
        item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        item.minimumThickness = 240
        item.maximumThickness = 360
        item.canCollapseFromWindowResize = true
        item.isCollapsed = true
        return item
    }()
    private let search = NSSearchToolbarItem(itemIdentifier: .search)
    private let columnSearch = NSSearchField(frame: NSRect(x: 0, y: 0, width: 128, height: 24))
    private var fileInfoTask: Task<Void, Never>?
    private let mode = NSSegmentedControl(images: [LibraryInk.image("square.grid.2x2") ?? NSImage(), LibraryInk.image("list.bullet") ?? NSImage(),
                                                 LibraryInk.image("rectangle.split.3x1") ?? NSImage()],
                                         trackingMode: .selectOne, target: nil, action: nil)
    private let library: LibraryCoordinator
    private lazy var workspace = WorkspaceCoordinator(
        files: files, store: store, diagnostics: diagnostics, presentation: self,
        prepareLiveEdit: { $0.usesReader = true },
        makeBuffer: { [diagnostics] in MarkdownEditor(source: $0.source, diagnosticDocument: $0.path, diagnostics: diagnostics) }
    )
    private let fileMenu = LibraryFileMenu()
    private let tagsPanel = NSPopover()
    private var applyingToolbar = false
    private static let shortcuts: [NSToolbarItem.Identifier] = [.favoriteFile, .readLater, .documentTags, .locateFile, .trashFile]
    private static let shortcutKey = "NacreDocumentToolbarOrder"
    private var shortcutOrder: [NSToolbarItem.Identifier] = {
        guard let saved = UserDefaults.standard.stringArray(forKey: LibraryWindow.shortcutKey) else { return LibraryWindow.shortcuts }
        var seen = Set<String>()
        return saved.filter { seen.insert($0).inserted }.map { NSToolbarItem.Identifier($0) }.filter(LibraryWindow.shortcuts.contains)
    }()
    private let observation = LibraryObservation()
    private var observedParent: String?
    private var trackingItems: Task<Void, Never>?
    private var changingFiles = false
    private var openPanel: NSOpenPanel?
    private var requests: [String: Task<Bool, Error>] = [:]
    private var queuedPermission: Task<Void, Never>?
    private var findTicket = 0
    private var interacted = false

    private let snapshots: any ReadingSnapshotStoring
    private let changeExtractor: any ArtifactExtracting
    private var comparison: Task<ReadingChanges, Error>?
    private let artifactStore: any ArtifactStoring
    private let artifactIndex: ArtifactIndex
    private var artifactTarget: (ticket: Int, path: String, section: ArtifactSection, query: String)?

    package init(store: any LibraryRepository, files: any LibraryFileAccess, reader: DocumentReader, diagnostics: any DiagnosticSettings,
                 artifacts: any ArtifactStoring & ReadingSnapshotStoring, extractor: any ArtifactExtracting) {
        snapshots = artifacts
        changeExtractor = extractor
        artifactStore = artifacts
        artifactIndex = ArtifactIndex(files: files, extractor: extractor, store: artifacts)
        self.diagnostics = diagnostics
        self.library = LibraryCoordinator(store: store, scanner: files, previews: files)
        self.reader = reader
        self.store = store
        self.files = files
        let frame = NSRect(x: 0, y: 0, width: 1110, height: 722)
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Nacre"
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: 560, height: 390)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        let columns = LibrarySplitView()
        columns.arrangesAllSubviews = false
        columns.isVertical = true
        columns.dividerStyle = .thin
        columns.listItem = listItem
        columns.detailItem = detailItem
        columns.inspectorItem = inspectorItem
        split.splitView = columns
        window.contentViewController = split
        window.toolbarStyle = .unified

        window.initialFirstResponder = nil
        split.addSplitViewItem(sidebarItem)
        let listSurface = LibraryDropView()
        listSurface.onDrop = { [weak self] urls in self?.receive(urls) }
        listHost.view = listSurface
        mountList(in: listHost)
        listItem.minimumThickness = 240
        listItem.maximumThickness = 420
        listItem.holdingPriority = .init(rawValue: 252)
        listItem.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        listItem.canCollapse = true
        listItem.canCollapseFromWindowResize = true
        listItem.isCollapsed = !usesColumns
        split.addSplitViewItem(listItem)
        content.view = surfaces
        detailItem.minimumThickness = 360
        detailItem.canCollapse = false
        detailItem.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        split.addSplitViewItem(detailItem)
        split.addSplitViewItem(inspectorItem)
        split.splitView.autosaveName = "NacreNativeColumns"
        content.addChild(browser)
        content.addChild(reading)
        reading.addChild(reader)
        reading.install(reader.view)
        surfaces.install(browser.view, reading.view)
        surfaces.onDrop = { [weak self] urls in self?.receive(urls) }
        focusMode.install(in: reading, window: window)
        installActions()
        let toolbar = NSToolbar(identifier: "Nacre.AppKit.Library")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.setContentSize(frame.size)
        if !window.setFrameUsingName("NacreLibraryWindow") { window.center() }
        window.setFrameAutosaveName("NacreLibraryWindow")
        split.splitView.layoutSubtreeIfNeeded()
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames NacreNativeColumns") == nil {
            split.splitView.setPosition(220, ofDividerAt: 0)
            if !listItem.isCollapsed { split.splitView.setPosition(521, ofDividerAt: 1) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(recordDividerDrag),
                                               name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
        layoutReady = true
        applyPreferences()
        if !showingReader { inspectorItem.isCollapsed = true }
        refreshFolders()
        if store.state.migrated { restoreStoredSession() }
    }

    required init?(coder: NSCoder) { nil }

    private var ticket: Int { workspace.session.ticket }
    private var showingReader: Bool { workspace.showingReader }
    private var currentItem: LibraryItem? { workspace.currentItem }
    private var boardDrafts: [String: WhiteboardEditor] = [:]
    private var board: WhiteboardEditor?
    private var canSearchDocument: Bool { board == nil && (activeEditor != nil || reader.supportsSearch) }
    private var isMarkdown: Bool { currentItem.map { DocumentData.kind(of: $0.url) == "markdown" } == true }
    private var currentDraft: MarkdownDraft<MarkdownEditor>? { workspace.currentDraft }
    private var activeEditor: MarkdownEditor? { workspace.activeEditor }
    private var canEditMarkdown: Bool { workspace.canEditMarkdown }
    private var canSaveMarkdown: Bool { showingReader && currentDraft?.isDirty == true }
    package var hasUnsavedMarkdown: Bool { workspace.drafts.hasChanges }

    package func restoreLegacyState(using load: @escaping @MainActor () async throws -> LegacyLibrary) {
        guard !store.state.migrated else { return }
        Task {
            do {
                let legacy = try await load()
                if interacted, !workspace.tabs.items.isEmpty { workspace.saveSession() }
                store.migrate(legacy)
                applyPreferences()
                if !interacted { restoreStoredSession() }
                else {
                    workspace.tabs.mergeMigratedTabs(store.state.tabs)
                    reflectState()
                }
            } catch {
                NSLog("Nacre could not import previous reading state: %@", error.localizedDescription)
            }
        }
    }

    private func installActions() {
        fileMenu.report = { [weak self] in self?.showAlert($0) }
        fileMenu.submit = { [weak self] in self?.performFileRequest($0) }
        sidebar.onRename = { [weak self] item, name in
            do {
                let request = try LibraryFileRequest(.move, item: item, parent: item.url.deletingLastPathComponent(), name: name)
                self?.performFileRequest(request)
            } catch { self?.showAlert(error.localizedDescription) }
        }
        sidebar.onTransfer = { [weak self] item, folder, copy in
            self?.fileMenu.transfer(item, to: folder, copy: copy)
        }
        observation.canRefresh = { [weak self] in
            guard let self else { return false }
            return !changingFiles && window?.attachedSheet == nil && NSEvent.pressedMouseButtons == 0
        }
        observation.changed = { [weak self] in self?.refreshChanges($0) }
        sidebar.loadFolder = { [weak self, library] path, showHidden in
            guard let self else { throw CancellationError() }
            if path == self.enclosingFolder {
                guard try await self.allowPath(path, valid: {
                    !Task.isCancelled && self.enclosingFolder == path
                }) else { throw CancellationError() }
                self.observedParent = path
                self.updateObservation()
            }
            return try await library.children(in: path, showHidden: showHidden)
        }
        sidebar.organization = store.state.organization
        sidebar.onSave = { [weak self] value in
            guard let self else { return }
            store.update { $0.organization = value }
            trackOrganizedItems()
            updateToolbar()
        }
        sidebar.acceptsReadingDrag = { [weak self] source in self?.readingList.ownsDrag(source) == true }
        sidebar.onTagsChanged = { [weak self] in
            guard let self else { return }
            if case .tag(let id) = library.query.location, !sidebar.organization.tags.contains(where: { $0.id == id }) {
                library.query.location = .all
            }
            reflectState()
            refreshInspectorTags()
        }
        inspector.tagMenu = { [weak self] in
            guard let self, let path = currentItem?.path else { return nil }
            return sidebar.tagMenu(for: path)
        }
        sidebar.onOrder = { [weak self] paths in
            self?.store.saveRoots(paths)
            self?.refreshFolders()
        }
        sidebar.onImport = { [weak self] in self?.receive($0) }
        sidebar.onFavorite = { [weak self] item in
            guard let self, !store.state.favorites.contains(item) else { return }
            store.toggleFavorite(item)
            reflectState()
        }
        sidebar.onMenu = { [weak self] in self?.documentMenu($0, fromSidebar: true) ?? NSMenu() }
        sidebar.onSelect = { [weak self] in self?.selectLocation($0) }
        sidebar.onRemove = { [weak self] path in
            guard let self else { return }
            self.store.removeRoot(path)
            if case .folder(let current) = self.library.query.location, LibraryQuery.isInside(current, path) { self.library.query.location = .all }
            self.reflectSidebar()
            self.refreshFolders()
        }
        sidebar.onRefresh = { [weak self] in self?.refreshFolders() }
        sidebar.onFooterAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .newBoard: chooseWhiteboard(create: true)
            case .openBoard: chooseWhiteboard(create: false)
            case .newDocument: createFromSidebar(markdown: true)
            case .newFolder: createFromSidebar(markdown: false)
            case .addFolder: chooseFolder()
            case .openDocument: chooseFile()
            case .toggleHidden: toggleHiddenFiles()
            case .settings: onOpenSettings?()
            }
        }
        readingList.loadPreview = { [library] document in await library.preview(for: document) }
        focusMode.exit = { [weak self] in self?.toggleFocusMode() }
        focusMode.list.loadPreview = readingList.loadPreview
        focusMode.list.onOpen = { [weak self] document in
            guard let self, document.item != currentItem else { return }
            openFromBrowser(document.item)
        }
        journal.didSave = { [weak self] path, record in
            self?.readingList.updateRecord(path, record)
            self?.focusMode.list.updateRecord(path, record)
        }
        reader.onProgress = { [weak self] state in
            guard let self else { return }
            focusMode.update(state)
            journal.update(state, outline: reader.outline)
        }
        readingList.onMenu = { [weak self] document in self?.documentMenu(document.item) ?? NSMenu() }
        readingList.onOpen = { [weak self] document in
            guard let self, usesColumns else { return }
            if showingReader, currentItem == document.item { return }
            openFromBrowser(document.item)
        }
        browser.onChooseFile = { [weak self] in self?.chooseFile() }
        browser.onHeadingPlacementChange = { [weak self] in self?.updateWindowHeading() }
        browser.onOpen = { [weak self] document in self?.openFromBrowser(document.item) }
        browser.onMenu = { [weak self] document in self?.documentMenu(document.item) ?? NSMenu() }
        reader.onFollowLink = { [weak self] source, target in try await self?.followLink(source: source, reference: target) }
        reader.onReadImage = { [weak self] source, target, active in
            guard let self else { throw ReaderError(localized: "This window is closed.") }
            return try await self.readLinkedImage(source: source, target: target, active: active)
        }
        reader.onFailure = { [weak self] in self?.updateToolbar() }
        reader.onOutline = { [weak self] headings in self?.inspector.showHeadings(headings) }
        inspector.onSelectHeading = { [weak self] heading in self?.reader.scrollTo(heading) }
        inspector.onChangeTab = { [weak self] in self?.updateChapterVisibility() }
        inspector.onSelectFileInfo = { [weak self] in self?.refreshInspectorFileInfo() }
        reader.onPosition = { [weak self] token, position in
            guard let self, token == self.ticket else { return }
            workspace.updatePosition(position, ticket: token)
            journal.update(position: position)
        }
        reading.onFind = { [weak self] query, previous in self?.find(query, previous: previous) }
    }

    // MARK: - Library State

    private func refreshChanges(_ changes: LibraryChanges) {
        if changes.rescan {
            sidebar.refreshDirectories([], all: true)
            refreshFolders()
            return
        }
        let roots = store.roots
        let hidden = store.state.showHidden
        func visible(_ path: String) -> Bool {
            if let observedParent, (path as NSString).deletingLastPathComponent == observedParent {
                return hidden || !(path as NSString).lastPathComponent.hasPrefix(".")
            }
            return roots.contains { root in
                LibraryQuery.isInside(path, root) && (hidden || !path.dropFirst(root.count).split(separator: "/").contains { $0.hasPrefix(".") })
            }
        }
        let structure = changes.structuralPaths.filter(visible)
        let parents = Set(structure.map { ($0 as NSString).deletingLastPathComponent })
        if !parents.isEmpty {
            sidebar.refreshDirectories(parents)
            trackOrganizedItems()
        }
        var affected = parents
        for path in changes.documents where visible(path) {
            affected.insert((path as NSString).deletingLastPathComponent)
        }
        guard !affected.isEmpty else { return }
        library.refresh(directories: affected) { [weak self] in
            guard let self else { return }
            let previous = toolbarItems
            updateBrowser(incremental: true, changedPaths: Set(changes.documents).union(structure))
            artifactSession?.refresh()
            if previous != toolbarItems { updateToolbar() }
        }
    }

    private func trackOrganizedItems() {
        trackingItems?.cancel()
        let organization = store.state.organization
        var paths = Set(organization.tags.flatMap(\.paths))
        paths.formUnion(organization.pins.map(\.path))
        paths.formUnion(organization.later.map(\.path))
        paths.formUnion(organization.colors.keys)
        let previous = store.state.organizationBookmarks ?? [:]
        guard !paths.isEmpty || !previous.isEmpty else { return }
        trackingItems = Task { [weak self, files] in
            let result = await files.track(paths, previous: previous)
            guard !Task.isCancelled, let self, !changingFiles else { return }
            if result.bookmarks != previous { store.update { $0.organizationBookmarks = result.bookmarks } }
            var moved = false
            for change in result.changes where !workspace.protects(change) {
                guard let destination = change.destination,
                      store.roots.contains(where: { LibraryQuery.isInside(destination, $0) }) else { continue }
                applyRelocation(change)
                moved = true
            }
            if moved { reflectState(); trackOrganizedItems() }
        }
    }

    private func updateObservation() {
        if observedParent != enclosingFolder { observedParent = nil }
        observation.watch(store.roots + [observedParent].compactMap { $0 }, files: files)
    }

    private func performFileRequest(_ request: LibraryFileRequest) {
        guard !changingFiles, let window, window.attachedSheet == nil else { return }
        changingFiles = true
        Task {
            defer { changingFiles = false; trackOrganizedItems() }
            do {
                if let target = request.destination, request.action == .move || request.action == .copy {
                    let parent = target.deletingLastPathComponent().path
                    if parent != request.source.deletingLastPathComponent().path {
                        guard try await allowPath(parent, valid: { window.isVisible }) else { return }
                    }
                }
                let identity = try await files.mutationIdentity(request)
                let change = LibraryRelocation(source: request.source.path, destination: request.destination?.path)
                guard window.isVisible, window.attachedSheet == nil, fileMenu.confirm(request) else { return }
                let destinationBusy = request.destination.map {
                    workspace.protects(LibraryRelocation(source: $0.path, destination: nil)) || boardDrafts[$0.path] != nil
                } ?? false
                if destinationBusy || ((request.relocates || request.action == .copy) && (workspace.protects(change) || boardDrafts.keys.contains(where: change.includes))) {
                    throw ReaderError(localized: "Save the affected drafts and wait for pending saves before continuing.")
                }
                let progress = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 58), styleMask: [.titled], backing: .buffered, defer: false)
                let label = NSTextField(labelWithString: String(localized: "Updating files…"))
                label.frame = NSRect(x: 20, y: 18, width: 260, height: 22)
                progress.contentView?.addSubview(label)
                let operation = Task {
                    defer { window.endSheet(progress) }
                    return try await files.perform(request, matching: identity)
                }
                _ = await window.beginSheet(progress)
                let warning = try await operation.value
                let oldRoots = store.roots
                if request.relocates { applyRelocation(change) }
                if store.roots != oldRoots { refreshFolders() }
                var changes = LibraryChanges()
                if request.relocates { changes.structuralPaths.insert(request.source.path) }
                if let path = request.destination?.path { changes.structuralPaths.insert(path) }
                refreshChanges(changes)
                if request.relocates { reflectState() }
                if let warning { showAlert(warning) }
                if request.action == .newMarkdown, let path = request.destination?.path {
                    openFromBrowser(LibraryItem(path: path), newTab: true)
                }
            } catch { showAlert(error.localizedDescription) }
        }
    }

    private func applyRelocation(_ change: LibraryRelocation) {
        if let item = currentItem, change.includes(item.path) { finishReading() }
        if case .folder(let path) = library.query.location {
            library.query.location = change.path(path).map(LibraryDestination.folder) ?? .all
        }
        var seen = Set<String>()
        let roots = store.roots.compactMap(change.path).filter { seen.insert($0).inserted }
        if roots != store.roots { store.saveRoots(roots) }
        store.update { change.apply(to: &$0) }
        sidebar.organization = store.state.organization
        sidebar.apply(change)
        workspace.apply(change)
        refreshInspectorTags()
    }

    private func refreshFolders() {
        updateObservation()
        if !changingFiles { trackOrganizedItems() }
        library.refresh { [weak self] in
            self?.reflectState()
            self?.artifactSession?.refresh()
        }
    }

    private var enclosingFolder: String? {
        guard showingReader, let item = currentItem, !item.isDirectory,
              !store.roots.contains(where: { LibraryQuery.isInside(item.path, $0) }) else { return nil }
        return item.url.deletingLastPathComponent().path
    }

    private func reflectSidebar() {
        updateObservation()
        let parent = enclosingFolder
        let selection: LibrarySource.Destination? = artifactList != nil ? .artifacts(artifactCategory) :
            (showingReader && (!usesColumns || showFiles || parent != nil) ? currentItem.map { .file($0.path) } : nil)
        sidebar.update(roots: store.roots, enclosingFolder: parent, showHidden: store.state.showHidden, foldersOnly: usesColumns && !showFiles,
                       selection: selection ?? library.query.location)
        if case .file(let path) = selection, parent == nil { sidebar.reveal(path) }
    }

    package func refreshLanguage() {
        sidebar.refreshTree()
        browser.refreshLanguage()
        artifactSession?.refreshLanguage()
        surfaces.refreshLanguage()
        reading.refreshLanguage()
        reader.refreshLanguage()
        inspector.refreshLanguage()
        refreshInspectorFileInfo()
        if let toolbar = window?.toolbar, !toolbar.customizationPaletteIsRunning {
            applyingToolbar = true
            for index in toolbar.items.indices.reversed() { toolbar.removeItem(at: index) }
            applyingToolbar = false
        }
        reflectState()
    }

    private func reflectState() {
        reflectSidebar()
        updateBrowser()
        updateToolbar()
    }

    package func configureGallery(factory: @escaping @MainActor (String) -> any DocumentRenderer<NSView>) {
        browser.thumbnails = GalleryThumbnails(files: files, factory: factory)
    }

    private func updateBrowser(incremental: Bool = false, changedPaths: Set<String> = []) {
        let result = library.result()
        if focusMode.active { focusMode.list.present(result, location: library.query.location, selection: currentItem, incremental: incremental) }
        if usesColumns {
            readingList.present(result, location: library.query.location, selection: showingReader ? currentItem : nil, incremental: incremental)
        }
        sidebar.setScanning(library.scanning)
        sidebar.setHasListItems(usesColumns && result.sections.contains { !$0.documents.isEmpty })
        if !usesColumns || result.sections.isEmpty {
            browser.present(title: result.title, sections: result.sections, gallery: modeIndex == 0, query: result.query,
                            busy: result.busy, notice: result.notice, location: library.query.location,
                            hasFolders: !store.roots.isEmpty, incremental: incremental, changedPaths: changedPaths)
        }
        arrangeColumns(reading: showingReader)
        updateWindowHeading()
    }

    private func closeArtifactList() {
        guard let panel = artifactList else { return }
        artifactSession?.stop()
        artifactSession = nil
        panel.view.removeFromSuperview()
        panel.removeFromParent()
        artifactList = nil
        mountList(in: inlineList ? content : listHost)
    }

    private func showArtifactList(_ category: Int) {
        if focusMode.active { toggleFocusMode() }
        interacted = true
        closeArtifactList()
        let panel = ArtifactPanel()
        panel.embedded = true
        artifactList = panel
        artifactCategory = category
        library.query.location = .all
        library.query.text = ""
        readingList.view.removeFromSuperview()
        readingList.removeFromParent()
        mountList(in: inlineList ? content : listHost)
        let session = ArtifactWorkspace(panel: panel, store: artifactStore, index: artifactIndex)
        artifactSession = session
        panel.onCategory = { [weak self] scope in
            self?.artifactCategory = scope
            self?.reflectSidebar()
        }
        panel.onClose = { [weak self] in self?.selectLocation(.all) }
        session.start(library: library, current: currentItem?.path) { [weak self] item, section, query in
            self?.openArtifact(item, section: section, query: query)
        }
        panel.select(category)
        panel.onQuery?(category, "")
        reflectState()
        if showingReader && listItem.isCollapsed { workspace.backToLibrary(focus: false) }
        panel.focusSearch()
    }

    private func selectLocation(_ destination: LibrarySource.Destination) {
        if case .artifacts(let category) = destination { showArtifactList(category); return }
        closeArtifactList()
        if case .file(let path) = destination {
            openFromBrowser(LibraryItem(path: path))
            return
        }
        interacted = true
        if destination == .whiteboards { whiteboardMode = 0 }
        library.query.location = destination
        workspace.backToLibrary(focus: false)
    }

    private func restoreStoredSession() {
        guard workspace.tabs.items.isEmpty, store.state.preferences.restoreSession else { return }
        let item = workspace.restore(store.state.tabs, activeIndex: store.state.activeIndex)
        if let item, item.isDirectory, store.roots.contains(where: { LibraryQuery.isInside(item.path, $0) }) {
            library.query.location = .folder(item.path)
        }
        if item?.isDirectory != false { reflectState() }
    }

    private var readingPreferences: ReaderPreferences {
        var preferences = store.state.preferences
        if focusMode.active { preferences.readingWidth = "fixed" }
        return preferences
    }

    @objc package func toggleFocusMode() {
        guard showingReader, activeEditor == nil else { return }
        if focusMode.active { focusMode.leave() }
        else {
            reading.closeFind()
            focusMode.enter()
            focusMode.list.present(library.result(), location: library.query.location, selection: currentItem)
            focusMode.update(reader.readingProgress)
        }
        reader.changePreferences(readingPreferences)
        arrangeColumns(reading: true, animateToggle: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        updateToolbar()
        reader.focusContent()
    }

    package func applyPreferences() {
        let preferences = readingPreferences
        switch preferences.appearance {
        case "light": window?.appearance = NSAppearance(named: .aqua)
        case "dark": window?.appearance = NSAppearance(named: .darkAqua)
        default: window?.appearance = nil
        }
        sidebar.setOpaque(preferences.reduceTransparency)
        browser.applyPreviewPreferences(preferences)
        reader.changePreferences(preferences)
    }

    // MARK: - Open and Navigate

    private func chooseWhiteboard(create: Bool) {
        guard let window, window.attachedSheet == nil else { return }
        let panel: NSSavePanel = create ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [WhiteboardEditor.type]
        if create { panel.nameFieldStringValue = "Untitled.excalidraw" }
        if case .folder(let path) = library.query.location { panel.directoryURL = URL(fileURLWithPath: path) }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            if create {
                let blank = #"{"type":"excalidraw","version":2,"source":"Nacre","elements":[],"appState":{},"files":{}}"#
                do { try Data(blank.utf8).write(to: url, options: .withoutOverwriting) }
                catch { self.showAlert(error.localizedDescription); return }
            }
            self.receive([url])
        }
    }

    package func confirmWhiteboards(afterSave: (() -> Void)? = nil) -> Bool {
        for editor in boardDrafts.values where !editor.confirmClose(afterSave: afterSave) { return false }
        return true
    }

    @objc package func chooseFile() { choose(directory: false) }
    @objc package func chooseFolder() { choose(directory: true) }

    private func createFromSidebar(markdown: Bool) {
        guard !changingFiles, let window, window.attachedSheet == nil, openPanel == nil else { return }
        if case .folder(let path) = library.query.location, !showingReader {
            fileMenu.create(in: LibraryItem(path: path, directory: true), markdown: markdown)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choose Folder")
        panel.message = String(localized: "Choose a location. Nacre will remember access to this folder even if you cancel creation.")
        panel.directoryURL = currentItem?.url.deletingLastPathComponent() ?? store.roots.first.map { URL(fileURLWithPath: $0) }
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self, weak panel] result in
            guard let self else { return }
            openPanel = nil
            guard result == .OK, let url = panel?.url else { return }
            guard let parent = url.libraryCanonicalURL else {
                showAlert(String(localized: "The item changed. Please try again."))
                return
            }
            Task {
                do {
                    let selection = try await self.files.select(parent.path, onlyIfCanonical: true, expectedDirectory: true)
                    guard let path = selection["path"], window.isVisible, window.attachedSheet == nil else { return }
                    self.fileMenu.create(in: LibraryItem(path: path, directory: true), markdown: markdown)
                } catch { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func choose(directory: Bool) {
        guard let window, openPanel == nil, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory
        if !directory { panel.allowedContentTypes = type(of: files).types }
        panel.prompt = directory ? String(localized: "Add Folder") : String(localized: "Open")
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self, weak panel] result in
            guard let self else { return }
            self.openPanel = nil
            if result == .OK, let panel { self.receive(panel.urls) }
        }
    }

    package func receive(_ urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard !paths.isEmpty else { return }
        interacted = true
        let command = ticket
        Task {
            var last: LibraryItem?
            var errors: [String] = []
            for path in paths {
                do {
                    let selection = try await files.select(path, onlyIfCanonical: false, expectedDirectory: nil)
                    guard let canonical = selection["path"] else { continue }
                    let item = LibraryItem(path: canonical, directory: selection["kind"] == "directory")
                    if item.isDirectory { store.addRoot(canonical) }
                    else { workspace.tabs.include(item, position: store.state.records?[item.path]?.position ?? .init()) }
                    last = item
                } catch { errors.append(error.localizedDescription) }
            }
            refreshFolders()
            if let last, ticket == command { openFromBrowser(last) }
            else { workspace.saveSession() }
            if let error = errors.first { showAlert(error) }
        }
    }

    private func openFromBrowser(_ item: LibraryItem, newTab: Bool = false) {
        interacted = true
        if item.isDirectory {
            Task {
                do {
                    guard try await allowPath(item.path, valid: { true }) else { return }
                    if !store.roots.contains(where: { LibraryQuery.isInside(item.path, $0) }) { store.addRoot(item.path) }
                    store.recordRecent(item)
                    selectLocation(.folder(item.path))
                    refreshFolders()
                } catch { showAlert(error.localizedDescription) }
            }
            return
        }
        let root: String? = if case .folder(let path) = library.query.location { path } else { nil }
        workspace.open(item, root: root, newTab: newTab)
    }

    private func activateTab(_ id: UUID) {
        interacted = true
        guard let tab = workspace.tabs.items.first(where: { $0.id == id }) else { return }
        if let item = tab.item, item.isDirectory { openFromBrowser(item); return }
        workspace.activate(tab)
    }

    @objc package func backToLibrary() { workspace.backToLibrary() }
    @objc package func goBack() { workspace.goBack() }
    @objc package func goForward() { workspace.goForward() }

    @objc package func newTab() {
        interacted = true
        workspace.newTab()
        focusLibrarySearch()
    }

    @objc package func closeTabOrWindow() {
        guard let tab = workspace.tabs.current else { window?.performClose(nil); return }
        if let path = tab.item?.path, let editor = boardDrafts[path], workspace.tabs.isLastReference(to: path, excluding: tab.id) {
            guard editor.confirmClose(afterSave: { [weak self] in self?.workspace.close(tab) }) else { return }
            boardDrafts[path] = nil
        }
        workspace.close(tab)
    }

    private var hasReadingChanges = false {
        didSet {
            guard oldValue != hasReadingChanges else { return }
            if let item = window?.toolbar?.items.first(where: { $0.itemIdentifier == .documentActions }) {
                configureChangesIndicator(item)
            }
        }
    }

    private func configureChangesIndicator(_ item: NSToolbarItem) {
        item.image = hasReadingChanges ? (LibraryInk.image("ellipsis.circle.badge") ?? LibraryInk.image("ellipsis.circle.fill")) : LibraryInk.image("ellipsis")
        item.toolTip = hasReadingChanges ? String(localized: "Changes Since Last Read…") + " (⇧⌘R)" : String(localized: "Document Actions")
    }

    private var canCompare: Bool {
        showingReader && comparison != nil && activeEditor == nil && currentDraft?.isDirty != true && window?.attachedSheet == nil
    }

    @objc package func showReadingChanges() {
        guard canCompare, let comparison, let window else { return }
        let serial = ticket
        Task {
            do {
                let report = try await comparison.value
                guard serial == ticket, canCompare, currentItem?.path == report.path else { return }
                if report.changes.isEmpty {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "No Changes Since Last Read")
                    alert.informativeText = String(localized: "The displayed text matches your reading snapshot. Reload to see external edits.")
                    await alert.beginSheetModal(for: window)
                    return
                }
                ReadingChangesPanel(report).present(in: window) { [weak self] action in
                    guard let self, self.ticket == serial, self.currentItem?.path == report.path,
                          self.comparison != nil else { return }
                    switch action {
                    case .close: break
                    case .jump(let change):
                        self.revealChange(change)
                    case .acknowledge:
                        self.markChangesRead(report, ticket: serial)
                    }
                }
            } catch {
                if serial == ticket, !comparison.isCancelled {
                    showAlert(String(localized: "Unable to compare this document. Reload it and check that it contains readable text."))
                }
            }
        }
    }

    private func revealChange(_ change: ReadingChanges.Change) {
        let section = change.section
        if let page = section.page {
            reader.performPageCommand(.show(page))
        } else if let index = section.heading, reader.outline.indices.contains(index), reader.outline[index].title == section.title {
            reader.scrollTo(reader.outline[index].id)
        } else if let item = currentItem {
            let kind = DocumentData.kind(of: URL(fileURLWithPath: item.path))
            Task { [ticket] in
                let query = await Task.detached { change.searchText(kind: kind) }.value
                guard ticket == self.ticket else { return }
                let status = await reader.find(query, backwards: false)
                guard ticket == self.ticket else { return }
                if status != String(localized: "Match found") {
                    showAlert(status.isEmpty ? String(localized: "No matches") : status)
                }
            }
        }
    }

    private func markChangesRead(_ report: ReadingChanges, ticket serial: Int) {
        comparison = nil
        Task {
            do {
                guard try await snapshots.acknowledge(path: report.path, replacing: report.baselineID, sections: report.current) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                if serial == ticket {
                    hasReadingChanges = false
                    comparison = Task { report.acknowledged }
                }
            } catch {
                guard serial == ticket else { return }
                comparison = Task { report }
                showAlert(String(localized: "Could not update the reading snapshot. Reload and try again."))
            }
        }
    }

    package func reloadDocument(ticket serial: Int) {
        guard serial == ticket, showingReader, currentItem != nil else { return }
        reload()
    }

    @objc package func reload() {
        sidebar.refreshTree()
        guard showingReader, currentItem != nil else {
            refreshFolders()
            return
        }
        let serial = ticket
        Task { if await workspace.reload(ticket: serial) { refreshFolders() } }
    }

    // MARK: - Permissions and Actions

    package func allowPath(_ path: String, valid: @escaping () -> Bool) async throws -> Bool {
        try await allowPath(path, imageSource: nil, valid: valid)
    }

    private func allowPath(_ path: String, imageSource: String?, valid: @escaping () -> Bool) async throws -> Bool {
        guard valid() else { return false }
        guard let target = try await files.accessRequest(path) else { return valid() }
        let key = target.url.path
        let requestKey = imageSource.map { $0 + "\0" + key } ?? key
        if let existing = requests[requestKey] { return try await existing.value && valid() }
        let previous = queuedPermission
        let request = Task { @MainActor in
            await previous?.value
            guard valid(), let window = self.window, window.isVisible, window.attachedSheet == nil else { return false }
            guard try await self.files.accessRequest(key) != nil else { return valid() }
            var folder: String?
            if let imageSource, !target.directory {
                let access = try await self.files.imageAccess(source: imageSource, path: key)
                if access.allowed { return valid() }
                folder = access.folder
            }
            guard valid(), window.isVisible, window.attachedSheet == nil else { return false }
            let alert = NSAlert()
            alert.messageText = target.directory ? String(localized: "Allow Folder Access?") : String(localized: "Allow File Access?")
            alert.informativeText = target.directory
                ? String(localized: "Nacre needs read-only access to this folder and its contents:\n\n\(key)")
                : String(localized: "Nacre needs read-only access to this file:\n\n\(key)")
            if let folder {
                alert.informativeText += "\n\n" + String(localized: "Choose “Allow Folder” to remember read-only access to images in this folder and its subfolders:\n\n\(folder)")
                alert.addButton(withTitle: String(localized: "Allow File Only"))
                alert.addButton(withTitle: String(localized: "Allow Folder"))
            } else {
                alert.addButton(withTitle: String(localized: "Allow Access"))
            }
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
            let response = await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
            guard valid() else { return false }
            if response == .alertFirstButtonReturn {
                _ = try await self.files.select(key, onlyIfCanonical: true, expectedDirectory: target.directory)
            } else if response == .alertSecondButtonReturn, let folder, let imageSource {
                try await self.files.allowImageFolder(folder, source: imageSource, path: key)
            } else {
                return false
            }
            if self.currentItem?.path == key { self.refreshInspectorFileInfo() }
            return true
        }
        requests[requestKey] = request
        queuedPermission = Task { _ = try? await request.value }
        defer { requests[requestKey] = nil }
        return try await request.value && valid()
    }

    private func readLinkedImage(source: String, target: String, active: @escaping () -> Bool) async throws -> String {
        let resolved = try await files.link(source: source, target: target)
        guard !resolved.directory, DocumentData.kind(of: resolved.url) == "image", active(),
              try await allowPath(resolved.url.path, imageSource: source, valid: active), active() else {
            throw ReaderError(localized: "Image access was unavailable.")
        }
        return try await files.readImage(source: source, path: resolved.url.path).imageURL
    }

    private func followLink(source: String, reference: String) async throws {
        let generation = ticket
        let escaped = reference.trimmed
        let normalized = escaped.hasPrefix("//") ? "https:" + escaped : escaped
        guard let url = URL(string: normalized, relativeTo: URL(fileURLWithPath: source))?.absoluteURL,
              let scheme = url.scheme?.lowercased() else { return }
        if ["http", "https", "mailto", "tel", "sms"].contains(scheme) {
            if ["http", "https"].contains(scheme), url.host?.isEmpty != false { return }
            guard url.user == nil, url.password == nil else { return }
            NSWorkspace.shared.open(url)
            return
        }
        guard url.isFileURL, url.host == nil || url.host == "localhost" || url.host == "" else { return }
        do {
            let target = try await files.link(source: source, target: url.path)
            guard ticket == generation, try await allowPath(target.url.path, valid: { [weak self] in self?.ticket == generation }),
                  ticket == generation else { return }
            let mark = url.fragment.flatMap { $0.isEmpty ? nil : ReadingBookmark(heading: $0, page: nil, label: $0) }
            openFromBrowser(LibraryItem(path: target.url.path, directory: target.directory, bookmark: mark))
        } catch { showAlert(error.localizedDescription) }
    }

    @objc package func artifactWorkspace() {
        guard let window, window.attachedSheet == nil else { return }
        let panel = ArtifactPanel()
        let session = ArtifactWorkspace(panel: panel, store: artifactStore, index: artifactIndex)
        let sheet = NSPanel(contentViewController: panel)
        sheet.title = String(localized: "Artifact Workspace")
        panel.onClose = { [weak window, weak sheet] in
            if let sheet { window?.endSheet(sheet) }
        }
        var result: (LibraryItem, ArtifactSection?, String)?
        session.start(library: library, current: currentItem?.path) { [weak panel] item, section, query in
            result = (item, section, query)
            panel?.onClose?()
        }
        window.beginSheet(sheet) { [weak self] _ in
            session.stop()
            self?.artifactSession?.refresh()
            guard let (item, section, query) = result else { return }
            self?.openArtifact(item, section: section, query: query)
        }
    }

    private func openArtifact(_ item: LibraryItem, section: ArtifactSection?, query: String) {
        if DocumentData.kind(of: item.url) == "excalidraw" { openFromBrowser(item); return }
        guard let root = store.roots.filter({ LibraryQuery.isInside(item.path, $0) }).max(by: { $0.count < $1.count }) else { return }
        interacted = true
        workspace.open(item, root: root, newTab: false, revisit: section != nil)
        artifactTarget = section.map { (self.ticket, item.path, $0, query) }
    }

    @objc package func quickOpen() {
        guard let window, window.attachedSheet == nil else { return }
        let token = ticket
        let headings = showingReader && activeEditor == nil ? reader.outline : []
        let picker = QuickOpenPanel(library.quickOpen(headings: headings))
        let sheet = NSPanel(contentRect: picker.view.bounds, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        sheet.titleVisibility = .hidden
        sheet.titlebarAppearsTransparent = true
        sheet.contentViewController = picker
        sheet.initialFirstResponder = picker.search
        let prior = window.firstResponder
        var result: QuickOpenIndex.Destination?
        picker.onFinish = { [weak window, weak sheet] match in
            guard let window, let sheet, window.attachedSheet === sheet else { return }
            result = match
            window.endSheet(sheet)
        }
        window.beginSheet(sheet) { [weak self, weak window, weak prior] _ in
            guard let self, let window else { return }
            switch result {
            case .document(let item):
                if DocumentData.kind(of: item.url) == "excalidraw" { openFromBrowser(item); return }
                let root = store.roots.filter { LibraryQuery.isInside(item.path, $0) }.max { $0.count < $1.count }
                interacted = true
                workspace.open(item, root: root, newTab: false)
            case .heading(let id):
                guard token == ticket, showingReader, activeEditor == nil else { return }
                reader.scrollTo(id)
                reader.focusContent()
            case nil:
                if token == ticket, let prior { window.makeFirstResponder(prior) }
            }
        }
        sheet.makeFirstResponder(picker.search)
    }

    @objc package func focusLibrarySearch() {
        interacted = true
        if showingReader && (!usesColumns || listItem.isCollapsed) {
            workspace.backToLibrary(focus: false)
        }
        if let artifactList { artifactList.focusSearch(); return }
        if usesColumns {
            window?.makeFirstResponder(columnSearch)
            columnSearch.selectText(nil)
        } else {
            search.beginSearchInteraction()
        }
    }

    @objc package func findInDocument() {
        if let activeEditor, !activeEditor.usesReader { activeEditor.find(.showFindInterface) }
        else if !showingReader { focusLibrarySearch() }
        else if canSearchDocument { reading.openFind() }
    }

    @objc package func findNext() { findInDocument(backwards: false) }
    @objc package func findPrevious() { findInDocument(backwards: true) }

    private func findInDocument(backwards: Bool) {
        guard showingReader, canSearchDocument else { return }
        if let activeEditor, !activeEditor.usesReader {
            activeEditor.find(backwards ? .previousMatch : .nextMatch)
        } else {
            reading.openFind()
            reading.findNext(backwards)
        }
    }

    private func find(_ query: String, previous: Bool) {
        findTicket += 1
        let request = findTicket
        let serial = ticket
        Task {
            let status = await reader.find(query, backwards: previous)
            guard request == findTicket, serial == ticket else { return }
            reading.findStatus = status
        }
    }

    @objc package func toggleSidebar() {
        wantsSidebar = sidebarItem.isCollapsed
        UserDefaults.standard.set(!wantsSidebar, forKey: "NacreSidebarHidden")
        arrangeColumns(reading: showingReader, revealSidebar: wantsSidebar)
        updateToolbar()
    }

    @objc package func toggleSidebarFiles() {
        UserDefaults.standard.set(!showFiles, forKey: "NacreColumnFiles")
        reflectSidebar()
    }

    @objc package func toggleDocumentSidebar() {
        guard showingReader else { return }
        let opening = inspectorItem.isCollapsed
        wantsInspector = opening
        UserDefaults.standard.set(opening, forKey: "NacreInspectorVisible")
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        arrangeColumns(reading: true, revealInspector: opening, animateToggle: animate)
        updateToolbar()
        if opening { refreshInspectorFileInfo() }
    }

    private func refreshInspectorTags() {
        guard let path = currentItem?.path else { inspector.displayTags([]); return }
        inspector.displayTags(sidebar.organization.tags.filter { $0.paths.contains(path) }.map(\.name))
    }

    private func refreshInspectorFileInfo() {
        refreshInspectorTags()
        fileInfoTask?.cancel()
        guard inspector.showsFileInfo else { return }
        guard showingReader, let path = currentItem?.path else {
            inspector.showFileInfo(status: String(localized: "Open a document to see its file info."))
            return
        }
        inspector.showFileInfo(status: String(localized: "Loading file info…"))
        let serial = ticket
        fileInfoTask = Task { [weak self, files] in
            let result: Result<DocumentFileInfo, Error>
            do { result = .success(try await files.fileInfo(for: path)) }
            catch { result = .failure(error) }
            guard let self, !Task.isCancelled, ticket == serial else { return }
            switch result {
            case .success(let info): inspector.showFileInfo(info)
            case .failure(let error): inspector.showFileInfo(status: error.localizedDescription)
            }
        }
    }

    @objc package func galleryView() { changeMode(to: 0) }
    @objc package func listView() { changeMode(to: 1) }
    @objc package func columnsView() { changeMode(to: 2) }

    @objc private func changeViewMode() { changeMode(to: mode.selectedSegment) }

    private func changeMode(to index: Int) {
        guard (0...2).contains(index) else { return }
        if focusMode.active { toggleFocusMode() }
        closeArtifactList()
        let originalFrame = window?.frame
        if library.query.location == .whiteboards {
            whiteboardMode = index
        } else {
            store.update { state in
                state.columns = index == 2
                if index != 2 { state.gallery = index == 0 }
            }
        }
        if !usesColumns && showingReader {
            workspace.backToLibrary()
        } else {
            reflectState()
            if usesColumns, readingList.hasDocuments {
                if showingReader { readingList.select(currentItem) }
                if inlineList || !listItem.isCollapsed { readingList.focus() }
            }
        }
        // AppKit can widen a narrow window when the sidebar reopens after Columns.
        if let window, let originalFrame, window.frame.width != originalFrame.width {
            window.setFrame(originalFrame, display: true)
        }
    }

    @objc package func toggleFavorite() {
        guard let item = currentItem else { return }
        store.toggleFavorite(LibraryItem(path: item.path))
        updateBrowser()
        updateToolbar()
    }

    @objc package func addBookmark() {
        guard activeEditor == nil, let item = currentItem else { return }
        let serial = ticket
        Task {
            guard let bookmark = await reader.readingBookmark(), serial == ticket else { return }
            store.toggleFavorite(LibraryItem(path: item.path, bookmark: bookmark))
            updateBrowser()
        }
    }

    private func toggleLater(_ item: LibraryItem) {
        let later = sidebar.organization.later.contains { $0.path == item.path }
        sidebar.organization.later.removeAll { $0.path == item.path }
        if !later { sidebar.organization.later.append(LibraryItem(path: item.path)) }
        sidebar.onSave?(sidebar.organization)
        reflectState()
    }

    private func locate(_ item: LibraryItem) {
        if focusMode.active { toggleFocusMode() }
        if sidebarItem.isCollapsed { toggleSidebar() }
        if usesColumns && !showFiles { toggleSidebarFiles() }
        sidebar.reveal(item.path, explicit: true)
    }

    @objc private func documentShortcut(_ sender: NSToolbarItem) {
        guard showingReader, let item = currentItem, !item.isDirectory, window?.attachedSheet == nil else { return }
        switch sender.itemIdentifier {
        case .favoriteFile: toggleFavorite()
        case .readLater: toggleLater(item)
        case .locateFile: locate(item)
        case .trashFile: fileMenu.trash(item)
        case .documentTags:
            if tagsPanel.isShown { tagsPanel.close(); return }
            let panel = DocumentTagsPanel(sidebar: sidebar, path: item.path)
            panel.close = { [weak self] in self?.tagsPanel.close() }
            tagsPanel.behavior = .transient
            tagsPanel.contentViewController = panel
            tagsPanel.show(relativeTo: sender)
        default: break
        }
    }

    private func documentMenu(_ item: LibraryItem, detail: Bool = false, fromSidebar: Bool = false) -> NSMenu {
        let visible = detail ? Set(window?.toolbar?.visibleItems?.map(\.itemIdentifier) ?? []) : []
        let menu = NSMenu()
        if detail {
            menu.addItem(withTitle: String(localized: "Reload Document"), action: #selector(reload), keyEquivalent: "").target = self
            menu.addItem(withTitle: String(localized: "Changes Since Last Read…"), action: #selector(showReadingChanges), keyEquivalent: "").target = self
            if activeEditor == nil, reader.supportsBookmarks {
                menu.addItem(withTitle: String(localized: "Toggle Reading Bookmark"), action: #selector(addBookmark), keyEquivalent: "").target = self
            }
        } else {
            addMenuItem(menu, title: String(localized: "Open"), action: #selector(openMenuDocument(_:)), item: item)
            if !item.isDirectory {
                addMenuItem(menu, title: String(localized: "Open in New Tab"), action: #selector(openMenuDocumentInTab(_:)), item: item)
            }
        }
        menu.addItem(.separator())
        if !fromSidebar {
            let pinned = sidebar.organization.pins.contains { $0.path == item.path }
            menu.command(pinned ? String(localized: "Unpin from Sidebar") : String(localized: "Pin to Sidebar")) { [weak self] in
                self?.sidebar.pin(item, remove: pinned)
            }
        }
        if !item.isDirectory {
            if !visible.contains(.documentTags) {
                let tags = menu.addItem(withTitle: String(localized: "Tags"), action: nil, keyEquivalent: "")
                tags.submenu = sidebar.tagMenu(for: item.path)
            }
            if !visible.contains(.readLater) {
                let later = sidebar.organization.later.contains { $0.path == item.path }
                menu.command(later ? String(localized: "Remove from Read Later") : String(localized: "Read Later")) { [weak self] in
                    self?.toggleLater(item)
                }
            }
            if !visible.contains(.locateFile), store.roots.contains(where: { LibraryQuery.isInside(item.path, $0) }) || currentItem?.path == item.path {
                menu.command(String(localized: "Reveal in Sidebar")) { [weak self] in self?.locate(item) }
            }
        }
        if !visible.contains(.favoriteFile) {
            let target = detail ? LibraryItem(path: item.path) : item
            let favorite = store.state.favorites.contains(target)
            addMenuItem(menu, title: favorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                        action: #selector(favoriteMenuDocument(_:)), item: target)
        }
        addMenuItem(menu, title: String(localized: "Show in Finder"), action: #selector(revealDocument(_:)), item: item)
        addMenuItem(menu, title: String(localized: "Copy Absolute Path"), action: #selector(copyPath(_:)), item: item)
        addMenuItem(menu, title: String(localized: "Copy File Name"), action: #selector(copyName(_:)), item: item)
        fileMenu.append(to: menu, item: item, includeTrash: !visible.contains(.trashFile))
        if detail && !focusMode.active {
            menu.addItem(.separator())
            menu.command(String(localized: "Customize Toolbar…")) { [weak self] in self?.customizeDocumentToolbar() }
        }
        return menu
    }

    private func addMenuItem(_ menu: NSMenu, title: String, action: Selector, item: LibraryItem) {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.representedObject = item
    }

    @objc private func openMenuDocument(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? LibraryItem { openFromBrowser(item) }
    }

    @objc private func openMenuDocumentInTab(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? LibraryItem { openFromBrowser(item, newTab: true) }
    }

    @objc private func favoriteMenuDocument(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? LibraryItem {
            store.toggleFavorite(item)
            updateBrowser()
            updateToolbar()
        }
    }

    @objc private func revealDocument(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? LibraryItem else { return }
        Task {
            do {
                let authorized = try await files.authorize(item.path)
                NSWorkspace.shared.activateFileViewerSelecting([authorized.url])
            } catch { showAlert(error.localizedDescription) }
        }
    }

    @objc private func copyPath(_ sender: NSMenuItem) { copy(sender, nameOnly: false) }
    @objc private func copyName(_ sender: NSMenuItem) { copy(sender, nameOnly: true) }

    private func copy(_ sender: NSMenuItem, nameOnly: Bool) {
        guard let item = sender.representedObject as? LibraryItem else { return }
        Task {
            do {
                let entry = try await files.authorize(item.path)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(nameOnly ? entry.url.lastPathComponent : entry.url.path, forType: .string)
            } catch { showAlert(error.localizedDescription) }
        }
    }

    @objc package func toggleHiddenFiles() {
        store.update { $0.showHidden.toggle() }
        refreshFolders()
    }

    @objc package func toggleDateGroups() {
        store.update { $0.activeDateGroups.toggle() }
        updateBrowser()
    }

    @objc package func sortByDate() { changeSort(.modified) }
    @objc package func sortByName() { changeSort(.name) }
    @objc package func sortByKind() { changeSort(.kind) }

    private func changeSort(_ sort: DocumentSort) {
        store.update { $0.activeSort = sort }
        updateBrowser()
    }

    package func showAlert(_ message: String) {
        guard let window, window.isVisible, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Nacre could not complete the action")
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.beginSheetModal(for: window)
    }
}

// MARK: - Markdown Editing

extension LibraryWindow {
    /// Captures display state when recording starts during an open document.
    package var diagnosticSnapshot: DiagnosticSnapshot {
        .init(document: showingReader ? currentItem?.path : nil,
              mode: showingReader ? (activeEditor == nil ? .reading : .editing) : .library,
              draft: currentDraft != nil, dirty: currentDraft?.isDirty ?? false)
    }

    @objc package func editMarkdown() {
        if activeEditor?.usesReader == true { previewMarkdown() }
        else if activeEditor != nil { workspace.changeEditor { $0.usesReader = true } }
        else { workspace.editMarkdown { $0.usesReader = true } }
    }

    @objc package func editMarkdownSource() {
        if activeEditor != nil { workspace.changeEditor { $0.showSource() } }
        else { workspace.editMarkdown { $0.showSource() } }
    }

    @objc package func previewMarkdown() { workspace.previewMarkdown() }

    @objc package func saveMarkdown() {
        if let board { board.saveBoard(); return }
        guard canSaveMarkdown, let path = currentItem?.path else { return }
        Task { await workspace.drafts.save(path) }
    }

    package func confirmClosingMarkdownDrafts(stage: DiagnosticEvent.Stage = .quit) async -> Bool {
        await workspace.drafts.confirmChanges(stage: stage)
    }
}

// MARK: - WorkspacePresentation

extension LibraryWindow: WorkspacePresentation {
    package func presentDocument(_ position: ReadingPosition, ticket: Int, focusEditor: Bool, context: DiagnosticContext?) {
        finishReading()
        tagsPanel.close()
        if currentDraft?.isEditing == true { focusMode.leave() }
        if focusMode.active { focusMode.list.select(currentItem) }
        let keepListFocus = usesColumns && (artifactList?.hasFocus ?? readingList.hasFocus) && !focusEditor
        let keepSidebarFocus = sidebar.hasKeyboardFocus && !focusEditor
        if usesColumns { readingList.select(currentItem) }
        arrangeColumns(reading: true)
        reading.closeFind()
        board = nil
        reading.showEditor(nil)
        reading.view.layoutSubtreeIfNeeded()
        if activeEditor?.usesReader == false {
            reader.clear(ticket)
        } else {
            reader.begin(ticket, position: position)
        }
        refreshInspectorFileInfo()
        let preserveFocus = (keepSidebarFocus && !sidebarItem.isCollapsed) || (keepListFocus && !listItem.isCollapsed)
        if !preserveFocus { window?.makeFirstResponder(nil) }
        reflectSidebar()
        updateToolbar()
        if let draft = currentDraft, draft.isEditing, !draft.editor.usesReader {
            reading.showEditor(draft.editor)
            let focused = !preserveFocus && draft.editor.focus()
            diagnostics.record(.init(.mode, .init(stage: .mounted, result: .succeeded, mode: .editing,
                                                  draft: true, focused: focused)), context: context)
        } else {
            reader.diagnosticContext = context
        }
    }

    package func render(_ document: DocumentData, ticket: Int, bookmark: ReadingBookmark?, preferences: ReaderPreferences) async throws {
        guard ticket == self.ticket else { return }
        if document.kind == "excalidraw", let path = currentItem?.path {
            let editor = try boardDrafts[path] ?? WhiteboardEditor(document)
            editor.onChange = { [weak self] editor in
                guard let self else { return }
                self.boardDrafts[path] = editor.dirty || editor.saving ? editor : nil
                self.updateMarkdownStatus()
            }
            editor.onOpen = { [weak self] in self?.chooseWhiteboard(create: false) }
            editor.onSave = { [weak self] url in
                guard let self else { return }
                if url.path != path { self.receive([url]) }
                else { self.refreshFolders() }
            }
            board = editor
            reader.clear(ticket)
            reading.showEditor(editor)
            updateMarkdownStatus()
            return
        }
        let target = artifactTarget.flatMap { $0.ticket == ticket && $0.path == currentItem?.path ? $0 : nil }
        let pageMark = target?.section.page.map { ReadingBookmark(heading: nil, page: $0 + 1, label: "") }
        let live = activeEditor.flatMap { $0.usesReader ? $0 : nil }
        try await reader.show(document, ticket: ticket, bookmark: pageMark ?? bookmark, preferences: readingPreferences,
                              editor: live, exitEditing: { [weak self] in
            guard let self, ticket == self.ticket, activeEditor?.usesReader == true else { return }
            previewMarkdown()
        })
        guard ticket == self.ticket, let tab = workspace.tabs.current, let item = tab.item else { return }
        reader.observeText(document, path: item.path, files: files, canRead: { [weak self] in
            guard let self else { return false }
            return window?.isVisible == true && !workspace.protects(LibraryRelocation(source: item.path, destination: nil))
        }, automatic: { [weak self] in
            self?.readingPreferences.autoRefreshText != false
        }, apply: { [weak self] updated in
            self?.workspace.refreshText(updated, ticket: ticket)
        })
        if let target {
            artifactTarget = nil
            let title = target.section.title
            if let index = target.section.heading, reader.outline.indices.contains(index), reader.outline[index].title == title {
                reader.scrollTo(reader.outline[index].id)
            } else if let heading = reader.outline.first(where: { $0.title == title }) {
                reader.scrollTo(heading.id)
            } else if pageMark == nil, !target.query.isEmpty {
                _ = await reader.find(target.query, backwards: false)
                guard ticket == self.ticket else { return }
            }
        }
        if currentDraft?.isDirty != true {
            if document.kind != "image", activeEditor == nil {
                comparison = Task { [weak self, changeExtractor, snapshots] in
                    let report = try await ReadingChanges.load(document, path: item.path, extractor: changeExtractor, store: snapshots)
                    try Task.checkCancellation()
                    if self?.ticket == ticket { self?.hasReadingChanges = !report.changes.isEmpty }
                    return report
                }
            }
            journal.begin(item.path, position: tab.position, active: countingTime)
            journal.update(reader.readingProgress ?? (document.kind == "image" ? ChapterProgress(fraction: 1, current: -1, scrollable: false) : nil),
                           outline: reader.outline)
            journal.tick(active: countingTime)
            readingClock = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.journal.tick(active: self.countingTime)
                }
            }
        }
        if ticket == self.ticket, usesColumns, listItem.isCollapsed, activeEditor == nil,
           let window, window.firstResponder === window {
            reader.focusContent()
        }
    }

    package func presentReadError(_ error: Error, ticket: Int) {
        reader.showError(error, ticket: ticket)
    }

    package func presentLibrary(ticket: Int, focus: Bool) {
        finishReading()
        tagsPanel.close()
        focusMode.leave()
        reader.clear(ticket)
        refreshInspectorFileInfo()
        reading.closeFind()
        board = nil
        reading.showEditor(nil)
        if !inspectorItem.isCollapsed { inspectorItem.isCollapsed = true }
        if !usesColumns, let item = currentItem { browser.prefer(item) }
        reflectState()
        if focus {
            if let artifactList { artifactList.focusSearch() }
            else if usesColumns { readingList.focus() }
            else { browser.focusDocuments() }
        }
    }

    package func didSaveDraft(at path: String) {
        if currentItem?.path == path { refreshInspectorFileInfo() }
        updateMarkdownStatus()
        refreshFolders()
    }

    package func askAboutChanges(_ dirty: [String]) async -> DraftDecision {
        guard let window, window.attachedSheet == nil else { return .cancel }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        let alert = NSAlert()
        alert.messageText = String(localized: "Save Markdown Changes?")
        alert.informativeText = dirty.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Discard Changes"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        switch response {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }

    package func updateMarkdownStatus() {
        window?.isDocumentEdited = hasUnsavedMarkdown || !boardDrafts.isEmpty
        window?.toolbar?.items.first(where: { $0.itemIdentifier == .saveMarkdown })?.isEnabled = canSaveMarkdown
    }
}

// MARK: - NSWindowDelegate

extension LibraryWindow: NSWindowDelegate {
    @objc private func recordDividerDrag() {
        guard layoutReady, !arranging, window?.inLiveResize == false,
              NSApp.currentEvent?.type == .leftMouseDragged, !listItem.isCollapsed else { return }
        let width = listHost.view.frame.width
        if width >= 240 && width <= 420 { UserDefaults.standard.set(width, forKey: "NacrePreferredListWidth") }
    }

    private func restoreListWidth() {
        guard !listItem.isCollapsed else { return }
        let saved = UserDefaults.standard.double(forKey: "NacrePreferredListWidth")
        guard saved > 0 else { return }
        let divider = split.splitView
        divider.layoutSubtreeIfNeeded()
        let leading = listHost.view.convert(listHost.view.bounds, to: divider).minX
        let trailing = surfaces.convert(surfaces.bounds, to: divider).maxX
        let target = min(saved, trailing - leading - detailItem.minimumThickness - divider.dividerThickness)
        if target >= 240 && abs(listHost.view.frame.width - target) > 1 {
            divider.setPosition(leading + target, ofDividerAt: 1)
        }
    }

    private func mountList(in host: NSViewController) {
        let controller: NSViewController = artifactList ?? readingList
        let view = controller.view
        view.removeFromSuperview()
        if controller.parent != nil { controller.removeFromParent() }
        host.addChild(controller)
        host.view.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
            view.topAnchor.constraint(equalTo: host.view.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.view.bottomAnchor)
        ])
    }

    private func updateChapterVisibility() {
        reader.showsContents = !inspectorItem.isCollapsed && !inspector.showsFileInfo
    }

    private func arrangeColumns(reading: Bool, revealSidebar: Bool = false, revealInspector: Bool = false,
                                animateToggle: Bool = false) {
        guard layoutReady, !arranging, let window else { return }
        arranging = true
        defer { arranging = false }
        let width = window.frame.width
        let columns = !focusMode.active && usesColumns && (artifactList != nil || readingList.hasDocuments)
        let inspectorVisible = !focusMode.active && reading && wantsInspector && width >= 650 &&
            (revealInspector || !columns || width >= 900)
        let available = width - (inspectorVisible ? 241 : 0)
        let sidebarVisible = !focusMode.active && wantsSidebar && available >= 541 &&
            (revealSidebar || !columns || available >= 830)
        let paired = columns && available - (sidebarVisible ? 181 : 0) >= 630
        let listVisible = columns && (paired || !reading)
        let useInline = columns && !paired && !reading
        let moveFocus = ((artifactList?.hasFocus ?? readingList.hasFocus) && (!listVisible || inlineList != useInline)) ||
            (!sidebarVisible && sidebar.hasKeyboardFocus)
        let panes = [(sidebarItem, sidebarVisible), (listItem, paired), (inspectorItem, inspectorVisible)]
        func applyVisibility() {
            guard panes.contains(where: { $0.0.isCollapsed == $0.1 }) else { return }
            defer { split.splitView.needsDisplay = true }
            for (item, visible) in panes where !visible && !item.isCollapsed {
                (animateToggle ? item.animator() : item).isCollapsed = true
            }
            for (item, visible) in panes where visible && item.isCollapsed {
                (animateToggle ? item.animator() : item).isCollapsed = false
            }
        }
        if animateToggle {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                applyVisibility()
            } completionHandler: { [weak self] in
                DispatchQueue.main.async {
                    self?.updateChapterVisibility()
                    self?.restoreListWidth()
                }
            }
        } else {
            applyVisibility()
            if paired { DispatchQueue.main.async { [weak self] in self?.restoreListWidth() } }
        }
        if inlineList != useInline {
            inlineList = useInline
            mountList(in: inlineList ? content : listHost)
        }
        updateChapterVisibility()
        surfaces.display(columns: columns, reading: reading, inlineList: inlineList)
        if moveFocus {
            if listVisible, let artifactList { artifactList.focusSearch() }
            else if listVisible { readingList.focus() }
            else if let activeEditor { _ = activeEditor.focus() }
            else if reading { reader.focusContent() }
        }
    }

    package func windowDidResize(_ notification: Notification) {
        guard layoutReady, !arranging else { return }
        arrangeColumns(reading: showingReader)
        updateToolbar()
    }

    package func windowWillClose(_ notification: Notification) {
        // The app retains this window and its live tab for Dock reopen.
        flushReadingTime()
        readingClock?.fireDate = .distantFuture
        if focusMode.active {
            focusMode.leave()
            arrangeColumns(reading: showingReader)
            reader.changePreferences(readingPreferences)
            updateToolbar()
        }
    }

    package func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard confirmWhiteboards(afterSave: { [weak sender] in sender?.performClose(nil) }) else { return false }
        if !boardDrafts.isEmpty {
            boardDrafts.removeAll()
            workspace.backToLibrary(focus: false)
            updateMarkdownStatus()
        }
        guard hasUnsavedMarkdown else { return true }
        Task {
            guard await confirmClosingMarkdownDrafts(stage: .close) else { return }
            workspace.finishClosingWindow()
            sender.close()
        }
        return false
    }
}

// MARK: - Toolbar

extension LibraryWindow: NSMenuDelegate {
    package func menuNeedsUpdate(_ menu: NSMenu) {
        guard showingReader, let item = currentItem else { menu.removeAllItems(); return }
        let refreshed = documentMenu(item, detail: true)
        applyMenuTips(refreshed)
        menu.removeAllItems()
        for command in refreshed.items {
            refreshed.removeItem(command)
            menu.addItem(command)
        }
    }
}

extension LibraryWindow: NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    @objc package func customizeDocumentToolbar() {
        guard let toolbar = window?.toolbar, showingReader, !focusMode.active, !toolbar.customizationPaletteIsRunning else { return }
        toolbar.allowsUserCustomization = true
        toolbar.runCustomizationPalette(nil)
        Task { @MainActor [weak self, weak toolbar] in
            guard let toolbar else { return }
            repeat { try? await Task.sleep(for: .milliseconds(150)) } while toolbar.customizationPaletteIsRunning
            toolbar.allowsUserCustomization = false
            guard let self else { return }
            shortcutOrder = toolbar.items.map(\.itemIdentifier).filter(Self.shortcuts.contains)
            UserDefaults.standard.set(shortcutOrder.map(\.rawValue), forKey: Self.shortcutKey)
            updateToolbar()
        }
    }

    package func toolbarImmovableItemIdentifiers(_ toolbar: NSToolbar) -> Set<NSToolbarItem.Identifier> {
        Set(toolbarItems).subtracting(Self.shortcuts)
    }

    package func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        if toolbar.allowsUserCustomization { return Self.shortcuts }
        return Self.shortcuts + [.readingAppearance, .focusMode, .toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .mode, .search, .columnSearch, .listDivider, .documentTitle,
         .backToLibrary, .back, .forward, .openDocuments, .pdfOptions, .find, .documentActions,
         .editMarkdown, .previewMarkdown, .saveMarkdown, .toggleDocumentSidebar, .inspectorTrackingSeparator]
    }

    package func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        layout(shortcuts: toolbar.allowsUserCustomization ? Self.shortcuts : shortcutOrder)
    }

    private var toolbarItems: [NSToolbarItem.Identifier] { layout(shortcuts: shortcutOrder) }

    private func layout(shortcuts: [NSToolbarItem.Identifier]) -> [NSToolbarItem.Identifier] {
        if focusMode.active {
            var controls: [NSToolbarItem.Identifier] = [.focusMode, .flexibleSpace]
            if reader.supportsPageControls { controls.append(.pdfOptions) }
            if canAdjustAppearance { controls.append(.readingAppearance) }
            if canSearchDocument { controls.append(.find) }
            return controls + [.documentActions]
        }
        let compact = usesColumns && sidebarItem.isCollapsed
        var items: [NSToolbarItem.Identifier] = compact ? [.toggleSidebar] : [.toggleSidebar, .sidebarTrackingSeparator]
        items.append(.mode)
        let hasList = usesColumns && !listItem.isCollapsed
        if usesColumns && (hasList || !showingReader) {
            if artifactList == nil { items.append(.columnSearch) }
            if hasList { items.append(.listDivider) }
        }
        if showingReader {
            let history = workspace.tabs.history
            if history.canGoBack {
                items.append(.back)
            } else if history.canGoForward || !hasList || !compact {
                items.append(.backToLibrary)
            }
            if history.canGoForward { items.append(.forward) }
            items.append(.documentTitle)
        }
        items.append(.flexibleSpace)
        if showingReader {
            if workspace.tabs.items.count > 1 { items.append(.openDocuments) }
            items.append(contentsOf: shortcuts)
            if reader.supportsPageControls { items.append(.pdfOptions) }
            if isMarkdown && currentDraft != nil { items.append(.saveMarkdown) }
            if canAdjustAppearance { items.append(.readingAppearance) }
            if activeEditor == nil { items.append(.focusMode) }
            if canSearchDocument { items.append(.find) }
            items.append(.flexibleSpace)
            if isMarkdown { items.append(activeEditor == nil ? .editMarkdown : .previewMarkdown) }
            items.append(contentsOf: [.documentActions, .toggleDocumentSidebar])
        } else {
            if workspace.tabs.history.canGoForward { items.append(.forward) }
            if !usesColumns { items.append(.search) }
        }
        items.append(.inspectorTrackingSeparator)
        return items
    }

    package func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.target = self
        if !flag && !Self.shortcuts.contains(identifier) {
            // Palette previews must not reparent the live search and split-view controls.
            if let original = toolbar.items.first(where: { $0.itemIdentifier == identifier }) {
                item.label = original.label
                item.paletteLabel = original.paletteLabel
                item.image = original.image ?? LibraryInk.image("rectangle.split.3x1")
            }
            return item
        }
        switch identifier {
        case .favoriteFile, .readLater, .documentTags, .locateFile, .trashFile:
            configureShortcut(item)
        case .listDivider:
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: split.splitView, dividerIndex: 1)
        case .documentTitle:
            let label = NSTextField(labelWithString: "")
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            label.lineBreakMode = .byTruncatingMiddle
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 190).isActive = true
            item.view = label
        case .toggleSidebar: configure(item, "sidebar.left", String(localized: "Toggle Sidebar"), #selector(toggleSidebar))
        case .toggleDocumentSidebar:
            configure(item, "sidebar.right", String(localized: "Toggle Document Sidebar"), #selector(toggleDocumentSidebar))
            item.visibilityPriority = .high
        case .backToLibrary:
            configure(item, "chevron.left", String(localized: "Back to Library"), #selector(backToLibrary as () -> Void))
            item.visibilityPriority = .user
        case .back:
            configure(item, "chevron.left", String(localized: "Back"), #selector(goBack))
            item.visibilityPriority = .user
        case .forward: configure(item, "chevron.right", String(localized: "Forward"), #selector(goForward))
        case .openDocuments:
            return menuToolbarItem(identifier, icon: "rectangle.stack", title: String(localized: "Open Documents"))
        case .pdfOptions:
            return menuToolbarItem(identifier, icon: "doc.richtext", title: String(localized: "PDF Options"))
        case .documentActions:
            return menuToolbarItem(identifier, icon: "ellipsis", title: String(localized: "Document Actions"))
        case .editMarkdown:
            configure(item, "pencil", String(localized: "Edit Markdown"), #selector(editMarkdown))
            item.visibilityPriority = .high
            item.autovalidates = false
        case .previewMarkdown:
            configure(item, "eye", String(localized: "Preview Markdown"), #selector(previewMarkdown))
            item.visibilityPriority = .high
        case .saveMarkdown:
            configure(item, "square.and.arrow.down", String(localized: "Save Markdown"), #selector(saveMarkdown))
            item.visibilityPriority = .high
            item.autovalidates = false
        case .readingAppearance:
            configure(item, "textformat.size", String(localized: "Reading Appearance"), #selector(showReadingAppearance))
        case .focusMode:
            configure(item, focusMode.active ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                      String(localized: "Focus Mode"), #selector(toggleFocusMode))
        case .find:
            configure(item, "magnifyingglass", String(localized: "Find in Document"), #selector(findInDocument as () -> Void))
            item.visibilityPriority = .high
        case .mode:
            mode.target = self
            mode.action = #selector(changeViewMode)
            mode.segmentStyle = .automatic
            mode.setToolTip(String(localized: "Gallery View") + " (⌘2)", forSegment: 0)
            mode.setToolTip(String(localized: "List View") + " (⌘1)", forSegment: 1)
            mode.setToolTip(String(localized: "Columns View") + " (⌘3)", forSegment: 2)
            mode.setAccessibilityLabel(String(localized: "Document View Mode"))
            mode.selectedSegment = modeIndex
            item.label = String(localized: "Document View Mode")
            item.isNavigational = !showingReader && !usesColumns
            item.visibilityPriority = .user
            item.view = mode
        case .columnSearch:
            item.label = String(localized: "Search Library")
            item.visibilityPriority = .user
            item.toolTip = item.label + " (⌘P)"
            columnSearch.toolTip = item.toolTip
            columnSearch.placeholderString = String(localized: "Search")
            columnSearch.setAccessibilityLabel(item.label)
            columnSearch.delegate = self
            item.view = columnSearch
        case .search:
            search.label = String(localized: "Search Library")
            search.toolTip = search.label + " (⌘P)"
            search.searchField.toolTip = search.toolTip
            search.preferredWidthForSearchField = 210
            search.searchField.placeholderString = String(localized: "Search filenames")
            search.searchField.delegate = self
            search.searchField.setAccessibilityLabel(String(localized: "Search Library"))
            return search
        default: return nil
        }
        return item
    }

    private func configureShortcut(_ item: NSToolbarItem) {
        let path = currentItem?.path ?? ""
        let symbol: String
        let title: String
        var tint: NSColor?
        switch item.itemIdentifier {
        case .favoriteFile:
            let saved = store.state.favorites.contains(LibraryItem(path: path))
            symbol = saved ? "star.fill" : "star"
            title = saved ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
            if saved { tint = .systemYellow }
            item.visibilityPriority = .high
        case .readLater:
            let later = sidebar.organization.later.contains { $0.path == path }
            symbol = later ? "clock.fill" : "clock"
            title = later ? String(localized: "Remove from Read Later") : String(localized: "Read Later")
            if later { tint = .systemBlue }
        case .documentTags:
            let tag = sidebar.organization.tags.first { $0.paths.contains(path) }
            symbol = tag == nil ? "tag" : "tag.fill"
            title = String(localized: "Tags")
            if let tag, LibraryPalette.colors.indices.contains(tag.color) { tint = LibraryPalette.colors[tag.color] }
            item.visibilityPriority = .high
        case .locateFile:
            symbol = "scope"
            title = String(localized: "Reveal in Sidebar")
            item.visibilityPriority = .low
        case .trashFile:
            symbol = "trash"
            title = String(localized: "Move to Trash…")
            item.visibilityPriority = .low
        default: return
        }
        configure(item, symbol, title, #selector(documentShortcut(_:)))
        if let tint {
            let image = item.image?.withSymbolConfiguration(.init(paletteColors: [tint]))
            image?.isTemplate = false
            item.image = image
        }
        item.autovalidates = false
        item.isEnabled = showingReader && currentItem?.isDirectory == false
    }

    private func toolbarCaption(_ identifier: NSToolbarItem.Identifier, fallback: String) -> String {
        switch identifier {
        case .openDocuments: String(localized: "Tabs")
        case .favoriteFile: String(localized: "Favorite")
        case .readLater: String(localized: "Later")
        case .documentTags: String(localized: "Tags")
        case .locateFile: String(localized: "Reveal")
        case .trashFile: String(localized: "Trash")
        case .editMarkdown: String(localized: "Edit")
        case .readingAppearance: String(localized: "Appearance")
        case .focusMode: String(localized: "Focus")
        case .find: String(localized: "Find")
        case .documentActions: String(localized: "More")
        case .toggleDocumentSidebar: String(localized: "Inspector")
        default: fallback
        }
    }

    private func configure(_ item: NSToolbarItem, _ icon: String, _ label: String, _ action: Selector) {
        item.label = toolbarCaption(item.itemIdentifier, fallback: label)
        item.paletteLabel = label
        let shortcut: String? = switch item.itemIdentifier {
        case .backToLibrary: "⌘0"
        case .back: "⌘["
        case .forward: "⌘]"
        case .toggleSidebar: "⌃⌘S"
        case .favoriteFile: "⌘D"
        case .focusMode: "⇧⌘F"
        case .find: "⌘F"
        case .saveMarkdown: "⌘S"
        default: nil
        }
        item.toolTip = label + (shortcut.map { " (\($0))" } ?? "")
        item.image = LibraryInk.image(icon)
        item.action = action
    }

    private func updateWindowHeading() {
        guard let window else { return }
        let heading = browser.libraryHeading
        let browsingColumns = usesColumns && (artifactList != nil || readingList.hasDocuments)
        let title = showingReader ? currentItem?.url.lastPathComponent ?? "Nacre" : (browsingColumns ? "Nacre" : heading.title)
        let subtitle = showingReader || browsingColumns ? "" : heading.subtitle
        window.title = title.isEmpty ? "Nacre" : title
        window.subtitle = subtitle
        let hasToolbarTitle = showingReader && !focusMode.active
        let compactBrowser = !showingReader && ((browsingColumns && !listItem.isCollapsed) || browser.showsCompactHeading)
        window.titleVisibility = hasToolbarTitle || compactBrowser ? .hidden : .visible
    }

    package func updateToolbar() {
        updateWindowHeading()
        guard let toolbar = window?.toolbar, !toolbar.customizationPaletteIsRunning, !applyingToolbar else { return }
        applyingToolbar = true
        defer { applyingToolbar = false }
        let desired = toolbarItems
        // Match occurrences, not just identifiers. Each flexible space belongs to a different gap.
        var remaining = desired
        for (index, item) in toolbar.items.enumerated().reversed() {
            if let match = remaining.lastIndex(of: item.itemIdentifier) {
                remaining.remove(at: match)
            } else {
                toolbar.removeItem(at: index)
            }
        }
        if columnSearch.stringValue != library.query.text { columnSearch.stringValue = library.query.text }
        if search.searchField.stringValue != library.query.text { search.searchField.stringValue = library.query.text }
        for (index, identifier) in desired.enumerated() {
            if toolbar.items.indices.contains(index), toolbar.items[index].itemIdentifier == identifier { continue }
            if let current = toolbar.items.indices.dropFirst(index).first(where: { toolbar.items[$0].itemIdentifier == identifier }) {
                toolbar.removeItem(at: current)
            }
            toolbar.insertItem(withItemIdentifier: identifier, at: index)
        }
        mode.selectedSegment = modeIndex
        for item in toolbar.items {
            switch item.itemIdentifier {
            case .favoriteFile, .readLater, .documentTags, .locateFile, .trashFile: configureShortcut(item)
            case .focusMode:
                item.image = LibraryInk.image(focusMode.active ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            case .mode:
                item.isNavigational = !showingReader && !usesColumns
            case .toggleDocumentSidebar:
                item.toolTip = inspectorItem.isCollapsed ? String(localized: "Show Document Sidebar") : String(localized: "Hide Document Sidebar")
                item.image = LibraryInk.image("sidebar.right")
            case .documentTitle:
                let title = window?.title ?? ""
                item.label = String(localized: "Document")
                (item.view as? NSTextField)?.stringValue = title
                item.toolTip = currentItem?.path ?? title
                item.view?.toolTip = item.toolTip
            case .back: item.isEnabled = workspace.tabs.history.canGoBack
            case .forward: item.isEnabled = workspace.tabs.history.canGoForward
            case .editMarkdown: item.isEnabled = canEditMarkdown
            case .saveMarkdown: item.isEnabled = canSaveMarkdown
            default:
                if let item = item as? NSMenuToolbarItem { item.menu = readerMenu(item.itemIdentifier) }
            }
        }
        toolbar.validateVisibleItems()
    }

    private func menuToolbarItem(_ identifier: NSToolbarItem.Identifier, icon: String, title: String) -> NSMenuToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        item.label = toolbarCaption(identifier, fallback: title)
        item.paletteLabel = title
        item.toolTip = title
        item.image = LibraryInk.image(icon)
        if identifier == .documentActions {
            item.visibilityPriority = .user
            configureChangesIndicator(item)
        }
        item.showsIndicator = false
        item.menu = readerMenu(identifier)
        return item
    }

    private func readerMenu(_ identifier: NSToolbarItem.Identifier) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ value: Any) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            return item
        }
        switch identifier {
        case .openDocuments:
            for tab in workspace.tabs.items {
                let item = add(tab.item?.title ?? String(localized: "New Tab"), #selector(selectReadingTab(_:)), tab.id)
                item.state = tab.id == workspace.tabs.activeID ? .on : .off
                item.toolTip = tab.item?.path
            }
        case .pdfOptions:
            let actions: [(String, PageCommand)] = [
                ("Previous Page", .previous), ("Next Page", .next), ("Zoom In", .zoomIn),
                ("Zoom Out", .zoomOut), ("Fit to View", .fit), ("Continuous Scroll", .continuous), ("Single Page", .singlePage)
            ]
            for (title, command) in actions {
                _ = add(NSLocalizedString(title, bundle: AppLanguage.bundle, comment: "PDF action"), #selector(selectPDFOption(_:)), command)
            }
        case .documentActions:
            if let item = currentItem {
                let actions = documentMenu(item, detail: true)
                applyMenuTips(actions)
                actions.delegate = self
                return actions
            }
        default: break
        }
        applyMenuTips(menu)
        return menu
    }

    private func applyMenuTips(_ menu: NSMenu) {
        for entry in menu.items where !entry.isSeparatorItem {
            if entry.toolTip == nil {
                switch entry.action {
                case #selector(reload): entry.toolTip = entry.title + " (⌘R)"
                case #selector(addBookmark): entry.toolTip = entry.title + " (⇧⌘D)"
                default: entry.toolTip = entry.title
                }
            }
            if let submenu = entry.submenu { applyMenuTips(submenu) }
        }
    }

    @objc private func selectReadingTab(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { activateTab(id) }
    }

    @objc private func selectPDFOption(_ item: NSMenuItem) {
        if let command = item.representedObject as? PageCommand { reader.performPageCommand(command) }
    }

    package func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        library.query.text = field.stringValue
        if showingReader { workspace.backToLibrary(focus: false) }
        else { updateBrowser(); updateToolbar() }
    }

    package func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if usesColumns, commandSelector == #selector(NSResponder.insertNewline(_:)) || commandSelector == #selector(NSResponder.moveDown(_:)) {
            if readingList.hasDocuments { readingList.focus(openFirst: true) }
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            browser.focusDocuments()
            return true
        }
        return false
    }

    package func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(customizeDocumentToolbar): return showingReader && !focusMode.active && window?.attachedSheet == nil
        case #selector(quickOpen), #selector(artifactWorkspace): return window?.attachedSheet == nil
        case #selector(showReadingChanges): return canCompare
        case #selector(showReadingAppearance): return canAdjustAppearance
        case #selector(toggleFocusMode):
            menuItem.state = focusMode.active ? .on : .off
            return showingReader && activeEditor == nil
        case #selector(goBack): return showingReader
        case #selector(goForward): return workspace.tabs.history.canGoForward
        case #selector(toggleFavorite): return showingReader && currentItem != nil
        case #selector(addBookmark): return showingReader && currentItem != nil && activeEditor == nil && reader.supportsBookmarks
        case #selector(editMarkdown), #selector(editMarkdownSource): return canEditMarkdown || activeEditor != nil
        case #selector(previewMarkdown): return activeEditor != nil
        case #selector(saveMarkdown): return board != nil || canSaveMarkdown
        case #selector(findInDocument as () -> Void): return !showingReader || canSearchDocument
        case #selector(findNext), #selector(findPrevious): return showingReader && canSearchDocument
        case #selector(galleryView): menuItem.state = modeIndex == 0 ? .on : .off
        case #selector(listView): menuItem.state = modeIndex == 1 ? .on : .off
        case #selector(toggleSidebarFiles):
            menuItem.state = showFiles ? .on : .off
            return usesColumns
        case #selector(columnsView): menuItem.state = usesColumns ? .on : .off
        case #selector(toggleDocumentSidebar):
            guard showingReader else { return false }
            menuItem.title = inspectorItem.isCollapsed ? String(localized: "Show Document Sidebar")
                                                       : String(localized: "Hide Document Sidebar")
        case #selector(toggleHiddenFiles): menuItem.state = store.state.showHidden ? .on : .off
        case #selector(toggleDateGroups): menuItem.state = store.state.activeDateGroups ? .on : .off
        case #selector(sortByDate): menuItem.state = store.state.activeSort == .modified ? .on : .off
        case #selector(sortByName): menuItem.state = store.state.activeSort == .name ? .on : .off
        case #selector(sortByKind): menuItem.state = store.state.activeSort == .kind ? .on : .off
        default: break
        }
        return true
    }
}

private extension NSToolbarItem.Identifier {
    static let backToLibrary = Self("backToLibrary")
    static let back = Self("back")
    static let forward = Self("forward")
    static let listDivider = Self("listDivider")
    static let documentTitle = Self("documentTitle")
    static let mode = Self("viewMode")
    static let columnSearch = Self("columnSearch")
    static let search = Self("librarySearch")
    static let openDocuments = Self("openDocuments")
    static let toggleDocumentSidebar = Self("toggleDocumentSidebar")
    static let pdfOptions = Self("pdfOptions")
    static let readingAppearance = Self("readingAppearance")
    static let focusMode = Self("focusMode")
    static let find = Self("findInDocument")
    static let favoriteFile = Self("favoriteFile")
    static let readLater = Self("readLater")
    static let documentTags = Self("documentTags")
    static let locateFile = Self("locateFile")
    static let trashFile = Self("trashFile")
    static let documentActions = Self("documentActions")
    static let editMarkdown = Self("editMarkdown")
    static let previewMarkdown = Self("previewMarkdown")
    static let saveMarkdown = Self("saveMarkdown")
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

private final class LibrarySurface: LibraryDropView {
    private var browser: NSView?
    private var reader: NSView?
    private let placeholder = NSStackView()
    private var columns = false
    private var reading = false

    private var inlineList = false

    private let heading = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "")

    func refreshLanguage() {
        heading.stringValue = String(localized: "Select a document")
        hint.stringValue = String(localized: "Click a title or use the arrow keys to read.")
    }

    func install(_ browser: NSView, _ reader: NSView) {
        self.browser = browser
        self.reader = reader
        let icon = NSImageView(image: LibraryInk.image("text.book.closed") ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 38, weight: .regular)
        icon.contentTintColor = .tertiaryLabelColor
        refreshLanguage()
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        hint.textColor = .secondaryLabelColor
        placeholder.orientation = .vertical
        placeholder.alignment = .centerX
        placeholder.spacing = 8
        for child in [icon, heading, hint] { placeholder.addArrangedSubview(child) }
        placeholder.setCustomSpacing(14, after: icon)
        // Toolbar display changes can move the safe area without resizing the split view.
        for pane in [browser, reader] {
            pane.translatesAutoresizingMaskIntoConstraints = false
            addSubview(pane)
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
                pane.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
                pane.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor)
            ])
        }
        addSubview(placeholder)
        display(columns: false, reading: false)
    }

    func display(columns: Bool, reading: Bool, inlineList: Bool = false) {
        self.inlineList = inlineList
        self.columns = columns
        self.reading = reading
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        let detail = safeAreaRect
        browser?.isHidden = columns || reading
        reader?.isHidden = !reading
        placeholder.isHidden = !columns || reading || inlineList
        let size = placeholder.fittingSize
        placeholder.frame = NSRect(x: detail.midX - size.width / 2, y: detail.midY - size.height / 2,
                                   width: size.width, height: size.height).integral
    }

}

private class LibraryDropView: NSView {
    var onDrop: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    package override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { urls(from: sender).isEmpty ? [] : .copy }
    package override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let items = urls(from: sender)
        guard !items.isEmpty else { return false }
        onDrop?(items)
        return true
    }

    private func urls(from sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
    }
}
