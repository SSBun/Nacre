import AppKit
import UniformTypeIdentifiers

@MainActor
final class LibraryWindow: NSWindowController {
    private let files: FileAccess
    private let store: LibraryStore
    private let split = NSSplitViewController()
    private let sidebar = LibrarySidebar()
    private let browser = LibraryBrowser()
    private let reader = DocumentReader()
    private let reading = ReadingPane()
    private let surfaces = LibrarySurface()

    private lazy var sidebarItem: NSSplitViewItem = {
        let item = NSSplitViewItem(sidebarWithViewController: sidebar)
        item.minimumThickness = 185
        item.maximumThickness = 340
        item.holdingPriority = .defaultHigh
        item.canCollapse = true
        return item
    }()
    private let search = NSSearchToolbarItem(itemIdentifier: .search)
    private var documentHeadings: [DocumentHeading] = []
    private let mode = NSSegmentedControl(images: [LibraryInk.image("square.grid.2x2") ?? NSImage(), LibraryInk.image("list.bullet") ?? NSImage()],
                                         trackingMode: .selectOne, target: nil, action: nil)
    private var location: LibrarySource.Destination = .all
    private var libraryQuery = ""
    private var listings: [String: WorkspaceListing] = [:]
    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0
    private var scanErrors: [String] = []
    private var scanning = false
    private var browseIndex: [LibraryDocument] = []
    private var folderDocuments: [String: [LibraryDocument]] = [:]
    private var dates: [String: Date] = [:]
    private var tabs: [ReadingTab] = []
    private var activeID: UUID?
    private var ticket = 0
    private var renderedTicket: Int?
    private var history: [UUID] = []
    private var historyIndex = -1
    private var showingReader = false
    private var openPanel: NSOpenPanel?
    private var openTask: Task<Void, Never>?
    private var requests: [String: Task<Bool, Error>] = [:]
    private var queuedPermission: Task<Void, Never>?
    private var findTicket = 0
    private var interacted = false

    init(store: LibraryStore, files: FileAccess) {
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
        window.contentViewController = split
        window.toolbarStyle = .unified

        window.initialFirstResponder = nil
        split.addSplitViewItem(sidebarItem)
        let content = NSViewController()
        content.view = surfaces
        let detail = NSSplitViewItem(viewController: content)
        detail.minimumThickness = 335
        split.addSplitViewItem(detail)
        split.splitView.autosaveName = "NacreLibrarySplit"
        content.addChild(browser)
        content.addChild(reading)
        reading.addChild(reader)
        reading.install(reader.view)
        surfaces.install(browser.view, reading.view)
        surfaces.onDrop = { [weak self] urls in self?.receive(urls) }
        installActions()
        let toolbar = NSToolbar(identifier: "Nacre.AppKit.Library")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.setContentSize(frame.size)
        if !window.setFrameUsingName("NacreLibraryWindow") { window.center() }
        window.setFrameAutosaveName("NacreLibraryWindow")
        split.splitView.layoutSubtreeIfNeeded()
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames NacreLibrarySplit") == nil {
            split.splitView.setPosition(211, ofDividerAt: 0)
        }
        applyPreferences()
        refreshFolders()
        if store.state.migrated { restoreStoredSession() }
    }

    required init?(coder: NSCoder) { nil }

    private var currentIndex: Int? { tabs.firstIndex { $0.id == activeID } }
    private var currentItem: LibraryItem? { currentIndex.flatMap { tabs[$0].item } }
    private var isPDF: Bool { currentItem.map { FileAccess.kind($0.url) == "pdf" } == true }

    func restoreLegacyState() {
        guard !store.state.migrated else { return }
        Task {
            do {
                let legacy = try await reader.legacyData()
                if interacted, !tabs.isEmpty { saveSession() }
                store.migrate(legacy)
                applyPreferences()
                if !interacted { restoreStoredSession() }
                else {
                    tabs = store.state.tabs
                    reflectState()
                }
            } catch {
                NSLog("Nacre could not import previous reading state: %@", error.localizedDescription)
            }
        }
    }

    private func installActions() {
        sidebar.onSelect = { [weak self] in self?.selectLocation($0) }
        sidebar.onAdd = { [weak self] in self?.chooseFolder() }
        sidebar.onRemove = { [weak self] path in
            guard let self else { return }
            self.store.removeRoot(path)
            if case .folder(let current) = self.location, self.isInside(current, path) { self.location = .all }
            self.reflectSidebar()
            self.refreshFolders()
        }
        sidebar.onRefresh = { [weak self] in self?.refreshFolders() }
        browser.onImport = { [weak self] in self?.chooseFolder() }
        browser.onHeadingPlacementChange = { [weak self] in self?.updateWindowHeading() }
        browser.loadPreview = { [files] document in (try? await files.previewText(document.item.path)) ?? "" }
        browser.onOpen = { [weak self] document in self?.openFromBrowser(document.item) }
        browser.onMenu = { [weak self] document in self?.documentMenu(document.item) ?? NSMenu() }
        reader.onFollowLink = { [weak self] source, target in try await self?.followLink(source: source, reference: target) }
        reader.onReadImage = { [weak self] source, target, active in
            guard let self else { throw ReaderError(localized: "This window is closed.") }
            return try await self.readLinkedImage(source: source, target: target, active: active)
        }
        reader.onOutline = { [weak self] headings in
            self?.documentHeadings = headings
            self?.updateToolbar()
        }
        reader.onPosition = { [weak self] token, position in
            guard let self, self.ticket == token, let index = self.currentIndex else { return }
            guard self.tabs[index].position != position else { return }
            self.tabs[index].scrollTop = position.scrollTop
            self.tabs[index].pdf = position.pdf
            if self.renderedTicket == token { self.saveSession() }
        }
        reading.onFind = { [weak self] query, previous in self?.find(query, previous: previous) }
    }

    // MARK: - Library State

    private func refreshFolders() {
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        let paths = store.roots
        let hidden = store.state.showHidden
        scanning = !paths.isEmpty
        scanErrors = []
        listings = listings.filter { paths.contains($0.key) }
        rebuildIndex()
        reflectState()
        scanTask = Task {
            var collected: [String: WorkspaceListing] = [:]
            var errors: [String] = []
            var remaining = 30_000
            for path in paths {
                do {
                    try Task.checkCancellation()
                    guard remaining > 0 else { errors.append(String(localized: "The library reached its scan limit.")); break }
                    let listing = try await files.workspaceDirectory(path, query: "", showAll: hidden, recursive: true, limit: remaining)
                    collected[path] = listing
                    remaining -= listing.visited
                    if let notice = listing.notice { errors.append(notice) }
                } catch is CancellationError { return }
                catch { errors.append("\(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)") }
            }
            guard !Task.isCancelled, scanGeneration == generation else { return }
            scanning = false
            listings = collected
            scanErrors = errors
            rebuildIndex()
            reflectState()
        }
    }

    private func rebuildIndex() {
        browseIndex = []
        folderDocuments = [:]
        dates = [:]
        var seen = Set<String>()
        func add(_ values: [WorkspaceEntry], in parent: String) {
            var documents: [LibraryDocument] = []
            for entry in values {
                if let date = entry.modified { dates[entry.path] = date }
                if entry.isDirectory {
                    add(entry.children ?? [], in: entry.path)
                } else if entry.fileKind != "other" {
                    let document = LibraryDocument(item: LibraryItem(path: entry.path), modified: entry.modified)
                    documents.append(document)
                    if seen.insert(entry.path).inserted { browseIndex.append(document) }
                }
            }
            folderDocuments[parent] = documents
        }
        for root in store.roots {
            guard let listing = listings[root] else { continue }
            add(listing.entries, in: root)
        }
    }

    private func reflectSidebar() { sidebar.update(roots: store.roots, listings: listings, selection: location) }

    private func reflectState() {
        reflectSidebar()
        updateBrowser()
        updateToolbar()
    }

    private func updateBrowser() {
        let query = libraryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        let documents: [LibraryDocument]
        switch location {
        case .all, .heading:
            title = String(localized: "All Documents")
            let indexed = Set(browseIndex.map(\.item))
            let direct = (store.state.recents + store.state.favorites).filter { !$0.isDirectory && $0.bookmark == nil && !indexed.contains($0) }
            var seen = Set<LibraryItem>()
            documents = browseIndex + direct.filter { seen.insert($0).inserted }.map(itemDocument)
        case .favorites:
            title = String(localized: "Favorites")
            documents = store.state.favorites.map(itemDocument)
        case .recent:
            title = String(localized: "Recent Reading")
            documents = store.state.recents.map(itemDocument)
        case .folder(let path):
            let name = URL(fileURLWithPath: path).lastPathComponent
            title = name.isEmpty ? path : name
            if query.isEmpty { documents = folderDocuments[path] ?? [] }
            else { documents = browseIndex.filter { isInside($0.item.path, path) } }
        }
        let filtered = documents.filter { query.isEmpty || $0.item.title.localizedStandardContains(query) }
        let grouped = sections(filtered)
        let browsingFolders = location != .favorites && location != .recent
        browser.present(title: title, sections: grouped, gallery: store.state.gallery, query: query,
                        busy: scanning && browsingFolders, notice: browsingFolders ? scanErrors.first : nil,
                        allowsImport: store.roots.isEmpty)
        updateWindowHeading()
    }

    private func itemDocument(_ item: LibraryItem) -> LibraryDocument {
        LibraryDocument(item: item, modified: dates[item.path])
    }

    private func sections(_ documents: [LibraryDocument]) -> [LibrarySection] {
        guard !documents.isEmpty else { return [] }
        if location == .recent { return [LibrarySection(title: "", documents: documents)] }
        let sort = store.state.sort
        let ordered = documents.sorted { left, right in
            if sort == .modified, left.modified != right.modified { return (left.modified ?? .distantPast) > (right.modified ?? .distantPast) }
            if sort == .kind, left.kind != right.kind { return left.kind < right.kind }
            let compare = left.item.title.localizedStandardCompare(right.item.title)
            return compare == .orderedSame ? left.item.path < right.item.path : compare == .orderedAscending
        }
        guard sort == .modified, store.state.groupByDate else { return [LibrarySection(title: "", documents: ordered)] }
        let now = Date()
        let calendar = Calendar.current
        func title(_ date: Date?) -> String {
            guard let date else { return String(localized: "Undated") }
            if calendar.isDateInToday(date) { return String(localized: "Today") }
            if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
            if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.month(.wide)) }
            return date.formatted(.dateTime.year())
        }
        var groups: [String: [LibraryDocument]] = [:]
        var sequence: [String] = []
        for item in ordered {
            let key = title(item.modified)
            if groups[key] == nil { sequence.append(key) }
            groups[key, default: []].append(item)
        }
        return sequence.map { LibrarySection(title: $0, documents: groups[$0] ?? []) }
    }

    private func selectLocation(_ destination: LibrarySource.Destination) {
        interacted = true
        location = destination
        backToLibrary(focus: false)
    }

    private func isInside(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? root : root + "/")
    }

    private func restoreStoredSession() {
        guard tabs.isEmpty, store.state.preferences.restoreSession else { return }
        tabs = store.state.tabs
        guard let index = store.state.activeIndex, tabs.indices.contains(index) else { reflectState(); return }
        let tab = tabs[index]
        activeID = tab.id
        if let item = tab.item, item.isDirectory {
            if store.roots.contains(where: { isInside(item.path, $0) }) { location = .folder(item.path) }
            reflectState()
        } else if tab.item != nil {
            history = [tab.id]
            historyIndex = 0
            loadTab(tab, access: false)
        }
    }

    private func saveSession() {
        let session = tabs
        let index = showingReader || currentItem == nil ? currentIndex : nil
        store.update { state in state.tabs = session; state.activeIndex = index }
    }

    func applyPreferences() {
        let preferences = store.state.preferences
        switch preferences.appearance {
        case "light": window?.appearance = NSAppearance(named: .aqua)
        case "dark": window?.appearance = NSAppearance(named: .darkAqua)
        default: window?.appearance = nil
        }
        sidebar.setOpaque(preferences.reduceTransparency)
        reader.changePreferences(preferences)
    }

    // MARK: - Open and Navigate

    @objc func chooseFile() { choose(directory: false) }
    @objc func chooseFolder() { choose(directory: true) }

    private func choose(directory: Bool) {
        guard let window, openPanel == nil, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory
        if !directory { panel.allowedContentTypes = FileAccess.types }
        panel.prompt = directory ? String(localized: "Add Folder") : String(localized: "Open")
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self, weak panel] result in
            guard let self else { return }
            self.openPanel = nil
            if result == .OK, let panel { self.receive(panel.urls) }
        }
    }

    func receive(_ urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard !paths.isEmpty else { return }
        interacted = true
        let command = ticket
        Task {
            var last: LibraryItem?
            var errors: [String] = []
            for path in paths {
                do {
                    let selection = try await files.select(path)
                    guard let canonical = selection["path"] else { continue }
                    let item = LibraryItem(path: canonical, directory: selection["kind"] == "directory")
                    if item.isDirectory { store.addRoot(canonical) }
                    else if !tabs.contains(where: { $0.item == item }) { tabs.append(ReadingTab(item: item)) }
                    last = item
                } catch { errors.append(error.localizedDescription) }
            }
            refreshFolders()
            if let last, ticket == command { openFromBrowser(last) }
            else { saveSession() }
            if let error = errors.first { showAlert(error) }
        }
    }

    private func openFromBrowser(_ item: LibraryItem, newTab: Bool = false) {
        interacted = true
        if item.isDirectory {
            Task {
                do {
                    guard try await allowPath(item.path, valid: { true }) else { return }
                    if !store.roots.contains(where: { isInside(item.path, $0) }) { store.addRoot(item.path) }
                    store.recordRecent(item)
                    location = .folder(item.path)
                    backToLibrary(focus: true)
                    refreshFolders()
                } catch { showAlert(error.localizedDescription) }
            }
            return
        }
        if !showingReader {
            history = []
            historyIndex = -1
        }
        let root: String? = if case .folder(let path) = location { path } else { nil }
        if !newTab, let existing = tabs.first(where: { $0.item == item }) { visit(existing); return }
        if let index = currentIndex, tabs[index].item == nil {
            tabs[index].item = item
            tabs[index].root = root
            visit(tabs[index])
        } else {
            let tab = ReadingTab(item: item, root: root)
            tabs.append(tab)
            visit(tab)
        }
    }

    private func visit(_ tab: ReadingTab) {
        if history.indices.contains(historyIndex), history[historyIndex] == tab.id, showingReader { return }
        history = Array(history.prefix(historyIndex + 1))
        history.append(tab.id)
        historyIndex = history.count - 1
        loadTab(tab, access: true)
    }

    private func activateTab(_ id: UUID) {
        interacted = true
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if let item = tab.item, item.isDirectory { openFromBrowser(item); return }
        if tab.item == nil {
            activeID = id
            backToLibrary(focus: true)
            return
        }
        visit(tab)
    }

    private func loadTab(_ tab: ReadingTab, access: Bool, useBookmark: Bool = true) {
        guard let item = tab.item else { backToLibrary(focus: true); return }
        openTask?.cancel()
        ticket += 1
        let serial = ticket
        renderedTicket = nil
        activeID = tab.id
        showingReader = true
        surfaces.showReader(true)
        reading.closeFind()
        reader.begin(serial, position: tab.position)
        window?.makeFirstResponder(nil)
        updateToolbar()
        openTask = Task {
            do {
                if access, try await !allowPath(item.path, valid: { [weak self] in self?.ticket == serial }) {
                    guard !Task.isCancelled, ticket == serial else { return }
                    backToLibrary(focus: true)
                    return
                }
                guard let data = try await files.read(item.path) else { throw ReaderError(localized: "Could not read the file.") }
                guard !Task.isCancelled, ticket == serial else { return }
                try await reader.show(data, ticket: serial,
                                      bookmark: useBookmark && tab.scrollTop == 0 && tab.pdf == nil ? item.bookmark : nil,
                                      preferences: store.state.preferences)
                guard !Task.isCancelled, ticket == serial else { return }
                renderedTicket = serial
                store.recordRecent(item)
                saveSession()
                updateToolbar()
            } catch {
                guard !Task.isCancelled, ticket == serial else { return }
                reader.showError(error, ticket: serial)
            }
        }
    }

    @objc func backToLibrary() { backToLibrary(focus: true) }

    private func backToLibrary(focus: Bool) {
        openTask?.cancel()
        ticket += 1
        renderedTicket = nil
        showingReader = false
        historyIndex = -1
        reader.clear(ticket)
        reading.closeFind()
        surfaces.showReader(false)
        if let item = currentItem { browser.prefer(item) }
        reflectState()
        saveSession()
        if focus { browser.focusDocuments() }
    }

    @objc func goBack() {
        if showingReader, historyIndex > 0 {
            historyIndex -= 1
            if let tab = tabs.first(where: { $0.id == history[historyIndex] }) { loadTab(tab, access: true, useBookmark: false) }
        } else if showingReader { backToLibrary() }
    }

    @objc func goForward() {
        guard history.indices.contains(historyIndex + 1) else { return }
        historyIndex += 1
        if let tab = tabs.first(where: { $0.id == history[historyIndex] }) { loadTab(tab, access: true, useBookmark: false) }
    }

    @objc func newTab() {
        interacted = true
        let tab = ReadingTab()
        tabs.append(tab)
        activeID = tab.id
        backToLibrary()
        focusLibrarySearch()
    }

    @objc func closeTabOrWindow() {
        guard let index = currentIndex else { window?.performClose(nil); return }
        let removed = tabs.remove(at: index).id
        history.removeAll { $0 == removed }
        historyIndex = min(historyIndex, history.count - 1)
        if tabs.isEmpty { activeID = nil; backToLibrary(); return }
        let remaining = tabs[min(index, tabs.count - 1)]
        activeID = remaining.id
        if remaining.item?.isDirectory == false { visit(remaining) }
        else { backToLibrary() }
    }

    @objc func reload() {
        if showingReader, let index = currentIndex { loadTab(tabs[index], access: true, useBookmark: false) }
        refreshFolders()
    }

    // MARK: - Permissions and Actions

    private func allowPath(_ path: String, valid: @escaping () -> Bool) async throws -> Bool {
        guard valid() else { return false }
        guard let target = try await files.accessRequest(path) else { return valid() }
        let key = target.url.path
        if let existing = requests[key] { return try await existing.value && valid() }
        let previous = queuedPermission
        let request = Task { @MainActor in
            await previous?.value
            guard valid(), let window = self.window, window.isVisible, window.attachedSheet == nil else { return false }
            guard try await self.files.accessRequest(key) != nil else { return valid() }
            let alert = NSAlert()
            alert.messageText = target.directory ? String(localized: "Allow Folder Access?") : String(localized: "Allow File Access?")
            alert.informativeText = target.directory
                ? String(localized: "Nacre needs read-only access to this folder and its contents:\n\n\(key)")
                : String(localized: "Nacre needs read-only access to this file:\n\n\(key)")
            alert.addButton(withTitle: String(localized: "Allow Access"))
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
            let response = await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
            guard response == .alertFirstButtonReturn, valid() else { return false }
            _ = try await self.files.select(key, onlyIfCanonical: true, expectedDirectory: target.directory)
            return true
        }
        requests[key] = request
        queuedPermission = Task { _ = try? await request.value }
        defer { requests[key] = nil }
        return try await request.value && valid()
    }

    private func readLinkedImage(source: String, target: String, active: @escaping () -> Bool) async throws -> String {
        let resolved = try await files.link(source: source, target: target)
        guard !resolved.directory, FileAccess.kind(resolved.url) == "image", active(),
              try await allowPath(resolved.url.path, valid: active), active(),
              let result = try await files.read(resolved.url.path), result.kind == "image" else {
            throw ReaderError(localized: "Image access was unavailable.")
        }
        return result.imageURL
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

    @objc func focusLibrarySearch() {
        interacted = true
        if showingReader { backToLibrary(focus: false) }
        search.beginSearchInteraction()
    }

    @objc func findInDocument() {
        if showingReader { reading.openFind() }
        else { focusLibrarySearch() }
    }

    @objc func findNext() { findInDocument(backwards: false) }
    @objc func findPrevious() { findInDocument(backwards: true) }

    private func findInDocument(backwards: Bool) {
        guard showingReader else { return }
        reading.openFind()
        reading.findNext(backwards)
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

    @objc func toggleSidebar() { split.toggleSidebar(nil) }
    @objc func galleryView() { store.update { $0.gallery = true }; updateToolbar(); updateBrowser() }
    @objc func listView() { store.update { $0.gallery = false }; updateToolbar(); updateBrowser() }

    @objc private func changeViewMode() { mode.selectedSegment == 0 ? galleryView() : listView() }

    @objc func toggleFavorite() {
        guard let item = currentItem else { return }
        store.toggleFavorite(LibraryItem(path: item.path))
        updateBrowser()
        updateToolbar()
    }

    @objc func addBookmark() {
        guard let item = currentItem else { return }
        let serial = ticket
        Task {
            guard let bookmark = await reader.readingBookmark(), serial == ticket else { return }
            store.toggleFavorite(LibraryItem(path: item.path, bookmark: bookmark))
            updateBrowser()
        }
    }

    private func documentMenu(_ item: LibraryItem, detail: Bool = false) -> NSMenu {
        let menu = NSMenu()
        if detail {
            menu.addItem(withTitle: String(localized: "Reload Document"), action: #selector(reload), keyEquivalent: "").target = self
            menu.addItem(withTitle: String(localized: "Toggle Reading Bookmark"), action: #selector(addBookmark), keyEquivalent: "").target = self
        } else {
            addMenuItem(menu, title: String(localized: "Open"), action: #selector(openMenuDocument(_:)), item: item)
            if !item.isDirectory {
                addMenuItem(menu, title: String(localized: "Open in New Tab"), action: #selector(openMenuDocumentInTab(_:)), item: item)
            }
        }
        menu.addItem(.separator())
        let favorite = store.state.favorites.contains(item)
        addMenuItem(menu, title: favorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                    action: #selector(favoriteMenuDocument(_:)), item: item)
        addMenuItem(menu, title: String(localized: "Show in Finder"), action: #selector(revealDocument(_:)), item: item)
        addMenuItem(menu, title: String(localized: "Copy Absolute Path"), action: #selector(copyPath(_:)), item: item)
        addMenuItem(menu, title: String(localized: "Copy File Name"), action: #selector(copyName(_:)), item: item)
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

    @objc func toggleHiddenFiles() {
        store.update { $0.showHidden.toggle() }
        refreshFolders()
    }

    @objc func toggleDateGroups() {
        store.update { $0.groupByDate.toggle() }
        updateBrowser()
    }

    @objc func sortByDate() { changeSort(.modified) }
    @objc func sortByName() { changeSort(.name) }
    @objc func sortByKind() { changeSort(.kind) }

    private func changeSort(_ sort: DocumentSort) {
        store.update { $0.sort = sort }
        updateBrowser()
    }

    private func showAlert(_ message: String) {
        guard let window, window.isVisible, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Nacre could not complete the action")
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.beginSheetModal(for: window)
    }
}

// MARK: - Toolbar

extension LibraryWindow: NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.add, .toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .mode, .search,
         .backToLibrary, .back, .forward, .openDocuments, .documentOutline, .pdfOptions, .find, .documentActions]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarItems }

    private var toolbarItems: [NSToolbarItem.Identifier] {
        var items: [NSToolbarItem.Identifier] = [.add, .toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace]
        if showingReader {
            items.insert(.backToLibrary, at: 3)
            if historyIndex > 0 { items.append(.back) }
            if history.indices.contains(historyIndex + 1) { items.append(.forward) }
            if tabs.count > 1 { items.append(.openDocuments) }
            if !documentHeadings.isEmpty { items.append(.documentOutline) }
            if isPDF { items.append(.pdfOptions) }
            items.append(contentsOf: [.find, .documentActions])
        } else {
            if history.indices.contains(historyIndex + 1) { items.append(.forward) }
            items.append(contentsOf: [.mode, .search])
        }
        return items
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.target = self
        switch identifier {
        case .toggleSidebar: configure(item, "sidebar.left", String(localized: "Toggle Sidebar"), #selector(toggleSidebar))
        case .backToLibrary:
            configure(item, "chevron.left", String(localized: "Back to Library"), #selector(backToLibrary as () -> Void))
            item.isNavigational = true
            item.visibilityPriority = .high
        case .back: configure(item, "chevron.left", String(localized: "Back"), #selector(goBack))
        case .forward: configure(item, "chevron.right", String(localized: "Forward"), #selector(goForward))
        case .add: configure(item, "folder.badge.plus", String(localized: "Add Folder…"), #selector(chooseFolder))
        case .openDocuments:
            return menuToolbarItem(identifier, icon: "rectangle.stack", title: String(localized: "Open Documents"))
        case .documentOutline:
            return menuToolbarItem(identifier, icon: "list.bullet.indent", title: String(localized: "Document Outline"))
        case .pdfOptions:
            return menuToolbarItem(identifier, icon: "doc.richtext", title: String(localized: "PDF Options"))
        case .documentActions:
            return menuToolbarItem(identifier, icon: "ellipsis", title: String(localized: "Document Actions"))
        case .find: configure(item, "magnifyingglass", String(localized: "Find in Document"), #selector(findInDocument as () -> Void))
        case .mode:
            mode.target = self
            mode.action = #selector(changeViewMode)
            mode.segmentStyle = .rounded
            mode.setToolTip(String(localized: "Gallery View"), forSegment: 0)
            mode.setToolTip(String(localized: "List View"), forSegment: 1)
            mode.setAccessibilityLabel(String(localized: "Document View Mode"))
            mode.selectedSegment = store.state.gallery ? 0 : 1
            item.label = String(localized: "Document View Mode")
            item.view = mode
        case .search:
            search.label = String(localized: "Search Library")
            search.preferredWidthForSearchField = 210
            search.searchField.placeholderString = String(localized: "Search filenames")
            search.searchField.delegate = self
            search.searchField.setAccessibilityLabel(String(localized: "Search Library"))
            return search
        default: return nil
        }
        return item
    }

    private func configure(_ item: NSToolbarItem, _ icon: String, _ label: String, _ action: Selector) {
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        item.image = LibraryInk.image(icon)
        item.action = action
    }

    private func updateWindowHeading() {
        guard let window else { return }
        let heading = browser.libraryHeading
        let title = showingReader ? currentItem?.url.lastPathComponent ?? "Nacre" : heading.title
        let subtitle = showingReader ? "" : heading.subtitle
        window.title = title.isEmpty ? "Nacre" : title
        window.subtitle = subtitle
        window.titleVisibility = !showingReader && browser.showsCompactHeading ? .hidden : .visible
    }

    private func updateToolbar() {
        updateWindowHeading()
        guard let toolbar = window?.toolbar else { return }
        let desired = toolbarItems
        for (index, item) in toolbar.items.enumerated().reversed() where !desired.contains(item.itemIdentifier) {
            toolbar.removeItem(at: index)
        }
        for (index, identifier) in desired.enumerated() where !toolbar.items.contains(where: { $0.itemIdentifier == identifier }) {
            toolbar.insertItem(withItemIdentifier: identifier, at: index)
        }
        mode.selectedSegment = store.state.gallery ? 0 : 1
        for item in toolbar.items {
            switch item.itemIdentifier {
            case .back: item.isEnabled = historyIndex > 0
            case .forward: item.isEnabled = history.indices.contains(historyIndex + 1)
            default:
                if let item = item as? NSMenuToolbarItem { item.menu = readerMenu(item.itemIdentifier) }
            }
        }
        toolbar.validateVisibleItems()
    }

    private func menuToolbarItem(_ identifier: NSToolbarItem.Identifier, icon: String, title: String) -> NSMenuToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        item.label = title
        item.toolTip = title
        item.image = LibraryInk.image(icon)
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
            for tab in tabs {
                let item = add(tab.item?.title ?? String(localized: "New Tab"), #selector(selectReadingTab(_:)), tab.id)
                item.state = tab.id == activeID ? .on : .off
                item.toolTip = tab.item?.path
            }
        case .documentOutline:
            for heading in documentHeadings {
                let item = add(heading.title, #selector(selectDocumentHeading(_:)), heading.id)
                item.indentationLevel = max(0, heading.level - 1)
            }
        case .pdfOptions:
            let actions = [("Previous Page", "previous"), ("Next Page", "next"), ("Zoom In", "zoomIn"),
                           ("Zoom Out", "zoomOut"), ("Fit to View", "fit"), ("Continuous Scroll", "continuous"), ("Single Page", "page")]
            for (title, command) in actions {
                _ = add(NSLocalizedString(title, comment: "PDF action"), #selector(selectPDFOption(_:)), command)
            }
        case .documentActions:
            if let item = currentItem { return documentMenu(item, detail: true) }
        default: break
        }
        return menu
    }

    @objc private func selectReadingTab(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { activateTab(id) }
    }

    @objc private func selectDocumentHeading(_ item: NSMenuItem) {
        if let heading = item.representedObject as? String { reader.scrollTo(heading) }
    }

    @objc private func selectPDFOption(_ item: NSMenuItem) {
        if let command = item.representedObject as? String { reader.pdfCommand(command) }
    }

    func controlTextDidChange(_ notification: Notification) {
        if showingReader { backToLibrary(focus: false) }
        libraryQuery = search.searchField.stringValue
        updateBrowser()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            browser.focusDocuments()
            return true
        }
        return false
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(goBack): return showingReader
        case #selector(goForward): return history.indices.contains(historyIndex + 1)
        case #selector(toggleFavorite), #selector(addBookmark): return showingReader && currentItem != nil
        case #selector(findNext), #selector(findPrevious): return showingReader
        case #selector(galleryView): menuItem.state = store.state.gallery ? .on : .off
        case #selector(listView): menuItem.state = store.state.gallery ? .off : .on
        case #selector(toggleHiddenFiles): menuItem.state = store.state.showHidden ? .on : .off
        case #selector(toggleDateGroups): menuItem.state = store.state.groupByDate ? .on : .off
        case #selector(sortByDate): menuItem.state = store.state.sort == .modified ? .on : .off
        case #selector(sortByName): menuItem.state = store.state.sort == .name ? .on : .off
        case #selector(sortByKind): menuItem.state = store.state.sort == .kind ? .on : .off
        default: break
        }
        return true
    }
}

private extension NSToolbarItem.Identifier {
    static let backToLibrary = Self("backToLibrary")
    static let back = Self("back")
    static let forward = Self("forward")
    static let add = Self("addFolder")
    static let mode = Self("viewMode")
    static let search = Self("librarySearch")
    static let openDocuments = Self("openDocuments")
    static let documentOutline = Self("documentOutline")
    static let pdfOptions = Self("pdfOptions")
    static let find = Self("findInDocument")
    static let documentActions = Self("documentActions")
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

private final class LibrarySurface: NSView {
    var onDrop: (([URL]) -> Void)?
    private var browser: NSView?
    private var reader: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    func install(_ browser: NSView, _ reader: NSView) {
        self.browser = browser
        self.reader = reader
        for pane in [reader, browser] {
            pane.translatesAutoresizingMaskIntoConstraints = false
            addSubview(pane)
            NSLayoutConstraint.activate([pane.leadingAnchor.constraint(equalTo: leadingAnchor), pane.trailingAnchor.constraint(equalTo: trailingAnchor),
                                         pane.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
                                         pane.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }
        showReader(false)
    }

    func showReader(_ show: Bool) {
        browser?.isHidden = show
        reader?.isHidden = !show
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { urls(from: sender).isEmpty ? [] : .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let items = urls(from: sender)
        guard !items.isEmpty else { return false }
        onDrop?(items)
        return true
    }

    private func urls(from sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
    }
}
