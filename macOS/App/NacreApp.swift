import AppKit
import NacreDomain
import NacreApplication
import NacreInfrastructure
import NacrePresentation

@main
@MainActor
struct NacreApp {
    static func main() {
        migrateLegacyPreferences()
        let app = NSApplication.shared
        let delegate = ApplicationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
    private static func migrateLegacyPreferences() {
        guard Bundle.main.bundleIdentifier == "com.ssbun.nacre" else { return }
        let defaults = UserDefaults.standard
        let marker = "nacre-bundle-identity-migrated-v1"
        guard !defaults.bool(forKey: marker) else { return }
        let current = defaults.persistentDomain(forName: "com.ssbun.nacre") ?? [:]
        let legacy = defaults.persistentDomain(forName: "com.linguamark.reader") ?? [:]
        for (key, value) in legacy where current[key] == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: marker)
    }
}

@MainActor
private final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private let store = LibraryStore()
    private let files = FileAccess()
    private var library: LibraryWindow?
    private var settings: NacreSettings?
    private var status: NSStatusItem?
    private var pending: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        DiagnosticLog.shared.restorePreference(snapshot: .init())
        let web = WebRenderer()
        let pdf = PDFRenderer()
        let reader = DocumentReader(diagnostics: DiagnosticLog.shared) { document in
            if document.kind == "pdf" { return pdf }
            return web
        }
        let cache = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Nacre")
        let library = LibraryWindow(store: store, files: files, reader: reader, diagnostics: DiagnosticLog.shared,
                                    artifacts: ArtifactStore(url: cache.appending(path: "artifacts-v1.sqlite")),
                                    extractor: ArtifactExtractor())
        library.configureGallery { kind in
            if kind == "pdf" { return PDFRenderer() }
            return WebRenderer(localOnly: true)
        }
        web.onReloadDocument = { [weak library] ticket in library?.reloadDocument(ticket: ticket) }
        library.onOpenSettings = { [weak self] in self?.openSettings() }
        library.onOpenReadingSettings = { [weak self] in
            self?.openSettings()
            self?.settings?.showReadingSettings()
        }
        self.library = library
        installMenus(library)
        installStatusMenu()
        showLibrary()
        library.restoreLegacyState(using: web.legacyData)
        if !pending.isEmpty { library.receive(pending); pending = [] }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let library else { pending.append(contentsOf: urls); return }
        showLibrary()
        library.receive(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showLibrary() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard library?.confirmWhiteboards(afterSave: { NSApp.terminate(nil) }) != false else { return .terminateCancel }
        library?.flushReadingTime()
        let diagnostics = DiagnosticLog.shared
        let hasDrafts = library?.hasUnsavedMarkdown == true
        guard hasDrafts || diagnostics.hasPendingSession else { return .terminateNow }
        Task {
            if hasDrafts, let library, await !library.confirmClosingMarkdownDrafts() {
                sender.reply(toApplicationShouldTerminate: false)
                return
            }
            await diagnostics.finishForTermination()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func showLibrary() {
        library?.showWindow(nil)
        library?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSettings() {
        let window = settings ?? NacreSettings(store: store, diagnostics: DiagnosticLog.shared, diagnosticSnapshot: { [weak self] in
            self?.library?.diagnosticSnapshot ?? .init()
        }) { [weak self] in self?.library?.applyPreferences() }
        window.onLanguageChange = { [weak self] in self?.refreshLanguage() }
        settings = window
        window.showWindow(nil)
        window.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshLanguage() {
        guard let library, let previous = settings?.window else { return }
        installMenus(library)
        installStatusMenu()
        library.refreshLanguage()
        settings = nil
        openSettings()
        settings?.window?.setFrame(previous.frame, display: true)
        previous.orderOut(nil)
    }

    private func installStatusMenu() {
        let item = status ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(named: "StatusIconTemplate") ?? NSImage(systemSymbolName: "books.vertical", accessibilityDescription: nil)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.setAccessibilityLabel("Nacre")
        let menu = NSMenu()
        add(menu, "Show Nacre", #selector(showLibrary), target: self)
        add(menu, "Settings…", #selector(openSettings), target: self)
        menu.addItem(.separator())
        add(menu, "Quit Nacre", #selector(NSApplication.terminate(_:)), target: NSApp)
        item.menu = menu
        status = item
    }

    private func installMenus(_ library: LibraryWindow) {
        let main = NSMenu()
        NSApp.mainMenu = main
        let app = submenu("Nacre", in: main)
        add(app, "About Nacre", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), target: NSApp)
        app.addItem(.separator())
        add(app, "Settings…", #selector(openSettings), ",", target: self)
        app.addItem(.separator())
        add(app, "Hide Nacre", #selector(NSApplication.hide(_:)), "h", target: NSApp)
        add(app, "Quit Nacre", #selector(NSApplication.terminate(_:)), "q", target: NSApp)

        let file = submenu("File", in: main)
        add(file, "Artifact Workspace…", #selector(LibraryWindow.artifactWorkspace), "k", [.command, .shift], target: library)
        add(file, "Quick Open…", #selector(LibraryWindow.quickOpen), "k", target: library)
        add(file, "Open…", #selector(LibraryWindow.chooseFile), "o", target: library)
        add(file, "Add Folder…", #selector(LibraryWindow.chooseFolder), "o", [.command, .shift], target: library)
        file.addItem(.separator())
        add(file, "Live Edit", #selector(LibraryWindow.editMarkdown), "e", target: library)
        add(file, "Markdown Source", #selector(LibraryWindow.editMarkdownSource), "e", [.command, .shift], target: library)
        add(file, "Preview Markdown", #selector(LibraryWindow.previewMarkdown), target: library)
        add(file, "Save", #selector(LibraryWindow.saveMarkdown), "s", target: library)
        file.addItem(.separator())
        add(file, "New Tab", #selector(LibraryWindow.newTab), "t", target: library)
        add(file, "Close Tab or Window", #selector(LibraryWindow.closeTabOrWindow), "w", target: library)
        file.addItem(.separator())
        add(file, "Reload", #selector(LibraryWindow.reload), "r", target: library)
        add(file, "Changes Since Last Read…", #selector(LibraryWindow.showReadingChanges), "r", [.command, .shift], target: library)
        add(file, "Toggle Favorite", #selector(LibraryWindow.toggleFavorite), "d", target: library)
        add(file, "Toggle Reading Bookmark", #selector(LibraryWindow.addBookmark), "d", [.command, .shift], target: library)

        let edit = submenu("Edit", in: main)
        add(edit, "Undo", Selector(("undo:")), "z")
        add(edit, "Redo", Selector(("redo:")), "z", [.command, .shift])
        edit.addItem(.separator())
        add(edit, "Cut", #selector(NSText.cut(_:)), "x")
        add(edit, "Copy", #selector(NSText.copy(_:)), "c")
        add(edit, "Paste", #selector(NSText.paste(_:)), "v")
        add(edit, "Select All", #selector(NSText.selectAll(_:)), "a")
        edit.addItem(.separator())
        add(edit, "Search Library", #selector(LibraryWindow.focusLibrarySearch), "p", target: library)
        add(edit, "Find in Document", #selector(LibraryWindow.findInDocument), "f", target: library)
        add(edit, "Find Next", #selector(LibraryWindow.findNext), "g", target: library)
        add(edit, "Find Previous", #selector(LibraryWindow.findPrevious), "g", [.command, .shift], target: library)

        let view = submenu("View", in: main)
        add(view, "Reading Appearance", #selector(LibraryWindow.showReadingAppearance), target: library)
        add(view, "Focus Mode", #selector(LibraryWindow.toggleFocusMode), "f", [.command, .shift], target: library)
        add(view, "Gallery View", #selector(LibraryWindow.galleryView), "2", target: library)
        add(view, "List View", #selector(LibraryWindow.listView), "1", target: library)
        add(view, "Columns View", #selector(LibraryWindow.columnsView), "3", target: library)
        add(view, "Show Files in Columns Sidebar", #selector(LibraryWindow.toggleSidebarFiles), target: library)
        add(view, "Customize Toolbar…", #selector(LibraryWindow.customizeDocumentToolbar), target: library)
        add(view, "Toggle Sidebar", #selector(LibraryWindow.toggleSidebar), "s", [.command, .control], target: library)
        add(view, "Show Document Sidebar", #selector(LibraryWindow.toggleDocumentSidebar), target: library)
        view.addItem(.separator())
        add(view, "Sort by Modified Date", #selector(LibraryWindow.sortByDate), target: library)
        add(view, "Sort by Name", #selector(LibraryWindow.sortByName), target: library)
        add(view, "Sort by Format", #selector(LibraryWindow.sortByKind), target: library)
        add(view, "Group by Date", #selector(LibraryWindow.toggleDateGroups), target: library)
        add(view, "Show Hidden Items", #selector(LibraryWindow.toggleHiddenFiles), target: library)
        view.addItem(.separator())
        add(view, "Back", #selector(LibraryWindow.goBack), "[", target: library)
        add(view, "Forward", #selector(LibraryWindow.goForward), "]", target: library)
        add(view, "Back to Library", #selector(LibraryWindow.backToLibrary), "0", target: library)

        let window = submenu("Window", in: main)
        NSApp.windowsMenu = window
        add(window, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        add(window, "Zoom", #selector(NSWindow.performZoom(_:)))
        window.addItem(.separator())
        add(window, "Show Nacre", #selector(showLibrary), target: self)
    }

    private func submenu(_ title: String, in main: NSMenu) -> NSMenu {
        let menu = NSMenu(title: NSLocalizedString(title, bundle: AppLanguage.bundle, comment: "Menu name"))
        let entry = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        main.addItem(entry)
        main.setSubmenu(menu, for: entry)
        return menu
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
                     _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) {
        let entry = menu.addItem(withTitle: NSLocalizedString(title, bundle: AppLanguage.bundle, comment: "Menu command"), action: action, keyEquivalent: key)
        entry.target = target
        entry.keyEquivalentModifierMask = modifiers
    }
}
