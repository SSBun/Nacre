import AppKit
import NacreDomain
import NacreApplication

@MainActor
package final class NacreSettings: NSWindowController {
    private enum Category: CaseIterable {
        /// Preferences that apply when Nacre starts.
        case general
        /// Window and sidebar appearance.
        case appearance
        /// Type and layout of document content.
        case reading
        /// Local diagnostic recording and reproduction markers.
        case development

        var title: String {
            switch self {
            case .general: return String(localized: "General")
            case .appearance: return String(localized: "Appearance")
            case .reading: return String(localized: "Reading")
            case .development: return String(localized: "Development")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gear"
            case .appearance: return "circle.lefthalf.filled"
            case .reading: return "book.fill"
            case .development: return "hammer.fill"
            }
        }

        var iconColor: NSColor {
            switch self {
            case .general: return NSColor(white: 0.55, alpha: 1)
            case .appearance: return .black
            case .reading: return .systemOrange
            case .development: return .systemBlue
            }
        }

        @MainActor var badgeImage: NSImage {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            return NSImage(size: NSSize(width: 20, height: 20), flipped: false) { bounds in
                let tile = NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5)
                let base = iconColor
                let top = base.blended(withFraction: 0.28, of: .white) ?? base
                NSGradient(starting: base, ending: top)?.draw(in: tile, angle: 90)
                NSColor.white.withAlphaComponent(0.32).setStroke()
                let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 4.75, yRadius: 4.75)
                rim.lineWidth = 0.5
                rim.stroke()
                if let glyph {
                    let scale = 16 / max(glyph.size.width, glyph.size.height)
                    let width = glyph.size.width * scale
                    let height = glyph.size.height * scale
                    glyph.draw(in: NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                                          width: width, height: height))
                }
                return true
            }
        }
    }

    private enum Theme: String, CaseIterable {
        /// Uses the macOS appearance preference.
        case system
        /// Uses a light window appearance.
        case light
        /// Uses a dark window appearance.
        case dark

        var title: String {
            switch self {
            case .system: return String(localized: "Follow System")
            case .light: return String(localized: "Light")
            case .dark: return String(localized: "Dark")
            }
        }

        var appearance: NSAppearance? {
            switch self {
            case .system: return nil
            case .light: return NSAppearance(named: .aqua)
            case .dark: return NSAppearance(named: .darkAqua)
            }
        }

        func preview(selected: Bool) -> NSImage {
            NSImage(size: NSSize(width: 94, height: 58), flipped: false) { bounds in
                let frame = bounds.insetBy(dx: 1.5, dy: 1.5)
                let outline = NSBezierPath(roundedRect: frame, xRadius: 7, yRadius: 7)
                func fill(_ rect: NSRect, _ color: NSColor) {
                    color.setFill()
                    rect.fill()
                }
                func drawWindow(dark: Bool) {
                    let background = dark ? NSColor(srgbRed: 0.13, green: 0.17, blue: 0.19, alpha: 1) : NSColor(white: 0.96, alpha: 1)
                    let sidebar = dark ? NSColor(srgbRed: 0.20, green: 0.26, blue: 0.29, alpha: 1) : NSColor(srgbRed: 0.86, green: 0.90, blue: 0.91, alpha: 1)
                    let ink = dark ? NSColor(white: 0.66, alpha: 1) : NSColor(white: 0.48, alpha: 1)
                    let accent = NSColor(srgbRed: 0.25, green: 0.65, blue: 0.65, alpha: 1)
                    fill(frame, background)
                    fill(NSRect(x: frame.minX, y: frame.minY, width: 25, height: frame.height), sidebar)
                    fill(NSRect(x: 7, y: 34, width: 14, height: 4), accent)
                    fill(NSRect(x: 7, y: 24, width: 10, height: 2), ink)
                    fill(NSRect(x: 7, y: 17, width: 13, height: 2), ink)
                    fill(NSRect(x: 35, y: 36, width: 28, height: 4), accent)
                    fill(NSRect(x: 35, y: 27, width: 45, height: 2), ink)
                    fill(NSRect(x: 35, y: 20, width: 38, height: 2), ink)
                    fill(NSRect(x: 35, y: 13, width: 29, height: 2), ink)
                }
                NSGraphicsContext.saveGraphicsState()
                outline.addClip()
                drawWindow(dark: self == .dark)
                if self == .system {
                    NSBezierPath(rect: NSRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height)).addClip()
                    drawWindow(dark: true)
                }
                NSGraphicsContext.restoreGraphicsState()
                (selected ? LibraryInk.accent : NSColor.separatorColor).setStroke()
                outline.lineWidth = selected ? 2.5 : 1
                outline.stroke()
                return true
            }
        }
    }

    private let store: any LibraryRepository
    private let onChange: () -> Void
    private let split = NSSplitViewController()
    private let search = NSSearchField()
    private let noMatches = NSTextField(labelWithString: String(localized: "No matches"))
    private var visibleCategories = Category.allCases
    private let categories = NSTableView()
    private let detailScroll = NSScrollView()
    private let detailCanvas = SettingsDocumentView()
    private var pages: [Category: NSView] = [:]

    private let language = NSPopUpButton()
    private var styleEditor: ReadingStyleEditor?
    private lazy var styleButton = NSButton(title: "Default…", target: self, action: #selector(editReadingStyle))
    private let fonts = NSPopUpButton()
    private let width = NSPopUpButton()
    private let size = NSTextField(string: "")
    private let leading = NSTextField(string: "")
    private let restore = NSSwitch()
    private let reduced = NSSwitch()
    private let recordDiagnostics = NSSwitch()
    private let diagnosticStatus = NSTextField(wrappingLabelWithString: "")
    private let markIssue = NSButton(title: String(localized: "Mark Issue"), target: nil, action: nil)
    private let showLog = NSButton(title: String(localized: "Show Log in Finder"), target: nil, action: nil)
    private let diagnostics: any DiagnosticSettings
    private let diagnosticSnapshot: () -> DiagnosticSnapshot
    private var themeButtons: [NSButton] = []

    package init(store: any LibraryRepository, diagnostics: any DiagnosticSettings, diagnosticSnapshot: @escaping () -> DiagnosticSnapshot, onChange: @escaping () -> Void) {
        self.diagnostics = diagnostics
        self.store = store
        self.diagnosticSnapshot = diagnosticSnapshot
        self.onChange = onChange
        let frame = NSRect(x: 0, y: 0, width: 740, height: 572)
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("Nacre.Settings")
        window.setAccessibilityLabel(String(localized: "Nacre Settings"))
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 600, height: 350)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        configureControls()
        window.contentViewController = split
        let sidebar = NSSplitViewItem(sidebarWithViewController: makeSidebar())
        sidebar.minimumThickness = 190
        sidebar.maximumThickness = 230
        sidebar.holdingPriority = .defaultHigh
        split.addSplitViewItem(sidebar)
        let detail = NSSplitViewItem(viewController: makeDetail())
        detail.minimumThickness = 385
        split.addSplitViewItem(detail)
        let toolbar = NSToolbar(identifier: "Nacre.Settings.Toolbar")
        toolbar.delegate = self
        window.toolbar = toolbar
        window.initialFirstResponder = categories
        window.setContentSize(frame.size)
        split.splitView.layoutSubtreeIfNeeded()
        split.splitView.setPosition(215, ofDividerAt: 0)
        window.center()
        if let row = Category.allCases.firstIndex(of: .general) {
            categories.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        showCategory(.general)
        refreshControls()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshDiagnosticStatus),
                                               name: diagnostics.changeNotification, object: diagnostics)
        refreshDiagnosticStatus()
    }

    required init?(coder: NSCoder) { nil }

    package override func showWindow(_ sender: Any?) {
        refreshControls()
        refreshDiagnosticStatus()
        super.showWindow(sender)
    }

    // MARK: - Layout

    private func makeSidebar() -> NSViewController {
        let sidebar = NSViewController()
        sidebar.view = NSView()
        let view = sidebar.view
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Category"))
        column.resizingMask = .autoresizingMask
        categories.addTableColumn(column)
        categories.headerView = nil
        categories.style = .sourceList
        categories.backgroundColor = .clear
        categories.rowSizeStyle = .custom
        categories.rowHeight = 32
        categories.allowsEmptySelection = false
        categories.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        categories.setAccessibilityLabel(String(localized: "Settings Categories"))
        categories.dataSource = self
        categories.delegate = self

        search.placeholderString = String(localized: "Search Settings")
        search.setAccessibilityLabel(search.placeholderString)
        search.controlSize = .large
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(filterCategories)
        search.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(search)
        noMatches.textColor = .secondaryLabelColor
        noMatches.isHidden = true
        noMatches.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(noMatches)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = categories
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            noMatches.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            noMatches.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 18),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10)
        ])
        return sidebar
    }

    private func makeDetail() -> NSViewController {
        let detail = NSViewController()
        detail.view = NSView()
        let view = detail.view
        let canvas = detailCanvas
        canvas.translatesAutoresizingMaskIntoConstraints = false
        detailScroll.automaticallyAdjustsContentInsets = false
        detailScroll.drawsBackground = false
        detailScroll.hasVerticalScroller = true
        detailScroll.autohidesScrollers = true
        detailScroll.translatesAutoresizingMaskIntoConstraints = false
        detailScroll.documentView = canvas
        view.addSubview(detailScroll)
        let clip = detailScroll.contentView
        NSLayoutConstraint.activate([
            detailScroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            detailScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            detailScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            detailScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            canvas.topAnchor.constraint(equalTo: clip.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            canvas.widthAnchor.constraint(equalTo: clip.widthAnchor)
        ])

        let languageHint = NSTextField(wrappingLabelWithString: String(localized: "Quit and reopen Nacre to apply a language change. Your system language stays the same."))
        languageHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        languageHint.textColor = .secondaryLabelColor
        let languageOptions = vertical([row(String(localized: "App Language"), language), languageHint], spacing: 4)
        pages = [
            .general: vertical([
                section(String(localized: "Language"), [languageOptions]),
                section(String(localized: "At Launch"), [row(String(localized: "Restore open documents at launch"), restore)])
            ]),
            .appearance: vertical([
                section(String(localized: "Theme"), [makeThemePicker()]),
                section(String(localized: "Sidebar"), [row(String(localized: "Use an opaque sidebar"), reduced)])
            ]),
            .reading: vertical([
                section(String(localized: "Content Style"), [row(String(localized: "CSS Scheme"), styleButton)]),
                section(String(localized: "Typography"), [row(String(localized: "Reading Font"), fonts),
                    row(String(localized: "Font Size (8–28)"), size), row(String(localized: "Line Height (1.40–2.40)"), leading)]),
                section(String(localized: "Layout"), [row(String(localized: "Reading Width"), width)])
            ]),
            .development: vertical([makeDevelopmentSection()])
        ]
        return detail
    }

    private func vertical(_ views: [NSView], spacing: CGFloat = 28, insets: NSEdgeInsets = .init()) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.edgeInsets = insets
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -insets.left - insets.right).isActive = true
        }
        return stack
    }

    private func section(_ title: String, _ rows: [NSView]) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        var contents: [NSView] = []
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let separator = NSBox()
                separator.boxType = .separator
                contents.append(separator)
            }
            contents.append(row)
        }
        let box = NSBox()
        box.boxType = .custom
        box.borderWidth = 0
        box.cornerRadius = 12
        box.fillColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? .white.withAlphaComponent(0.045) : .white.withAlphaComponent(0.75)
        }
        box.titlePosition = .noTitle
        box.contentViewMargins = .zero
        let group = vertical(contents, spacing: 8, insets: NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10))
        group.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(group)
        NSLayoutConstraint.activate([
            group.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            group.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            group.topAnchor.constraint(equalTo: box.topAnchor),
            group.bottomAnchor.constraint(equalTo: box.bottomAnchor)
        ])
        let header = vertical([heading], insets: NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
        return vertical([header, box], spacing: 8)
    }

    private func row(_ title: String, _ control: NSControl, detail: NSTextField? = nil) -> NSView {
        let caption = NSTextField(wrappingLabelWithString: title)
        let label = vertical([caption] + [detail].compactMap { $0 }, spacing: 2)
        if let toggle = control as? NSSwitch {
            toggle.controlSize = .mini
            toggle.setContentHuggingPriority(.required, for: .horizontal)
            toggle.setContentHuggingPriority(.required, for: .vertical)
        }
        control.setAccessibilityLabel(title)
        let row = NSView()
        for child in [label, control] {
            child.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(child)
            NSLayoutConstraint.activate([
                child.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                child.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
                child.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor)
            ])
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -14),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)
        ])
        return row
    }

    private func makeDevelopmentSection() -> NSView {
        recordDiagnostics.target = self
        recordDiagnostics.action = #selector(toggleDiagnosticRecording)
        markIssue.target = self
        markIssue.action = #selector(markDiagnosticIssue)
        showLog.target = self
        showLog.action = #selector(revealDiagnosticLog)
        diagnosticStatus.textColor = .secondaryLabelColor
        let description = NSTextField(wrappingLabelWithString: String(localized: "Logs stay on this Mac. Document text, names, and paths are excluded."))
        description.textColor = .secondaryLabelColor
        diagnosticStatus.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        description.font = diagnosticStatus.font
        for button in [markIssue, showLog] { button.bezelStyle = .push }
        let buttons = NSStackView(views: [NSView(), markIssue, showLog])
        buttons.spacing = 8
        return section(String(localized: "Diagnostic Logs"), [
            row(String(localized: "Record Diagnostic Logs"), recordDiagnostics, detail: diagnosticStatus),
            vertical([description, buttons], spacing: 8)
        ])
    }

    @objc private func toggleDiagnosticRecording() {
        diagnostics.setEnabled(recordDiagnostics.state == .on, snapshot: diagnosticSnapshot())
        refreshDiagnosticStatus()
    }

    @objc private func markDiagnosticIssue() {
        let snapshot = diagnosticSnapshot()
        diagnostics.record(.init(.marker), document: snapshot.document)
    }

    @objc private func revealDiagnosticLog() {
        guard let file = diagnostics.currentStatus.file else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    @objc private func refreshDiagnosticStatus() {
        let status = diagnostics.currentStatus
        recordDiagnostics.state = status.requested ? .on : .off
        markIssue.isEnabled = status.state == .recording
        showLog.isEnabled = status.file != nil
        switch status.state {
        case .off: diagnosticStatus.stringValue = String(localized: "Recording is off.")
        case .starting: diagnosticStatus.stringValue = String(localized: "Starting recording…")
        case .recording:
            if let marker = status.lastMarker {
                let time = marker.formatted(date: .omitted, time: .standard)
                diagnosticStatus.stringValue = String(localized: "Recording. Latest issue marked at \(time).")
            } else {
                diagnosticStatus.stringValue = String(localized: "Recording diagnostic events.")
            }
        case .stopping: diagnosticStatus.stringValue = String(localized: "Finishing recording…")
        case .limited: diagnosticStatus.stringValue = String(localized: "Recording paused. Local logs reached the storage limit.")
        case .failed: diagnosticStatus.stringValue = String(localized: "Recording stopped because the log could not be written.")
        }
    }

    private func makeThemePicker() -> NSView {
        for (index, theme) in Theme.allCases.enumerated() {
            let button = NSButton(title: theme.title, target: self, action: #selector(save(_:)))
            button.setButtonType(.pushOnPushOff)
            button.isBordered = false
            button.imagePosition = .imageAbove
            button.tag = index
            button.setAccessibilityLabel(theme.title)
            button.heightAnchor.constraint(equalToConstant: 84).isActive = true
            themeButtons.append(button)
        }
        let stack = NSStackView(views: themeButtons)
        stack.distribution = .fillEqually
        stack.alignment = .centerY
        stack.spacing = 8
        return stack
    }

    // MARK: - Navigation

    @objc private func filterCategories() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = visibleCategories.indices.contains(categories.selectedRow) ? visibleCategories[categories.selectedRow] : nil
        func matches(_ view: NSView) -> Bool {
            if let label = view as? NSTextField, !label.isEditable {
                return label.stringValue.localizedStandardContains(query)
            }
            if let button = view as? NSButton, !(button is NSPopUpButton) {
                return button.title.localizedStandardContains(query)
            }
            return view.subviews.contains(where: matches)
        }
        visibleCategories = Category.allCases.filter { category in
            query.isEmpty || category.title.localizedStandardContains(query) || pages[category].map(matches) == true
        }
        categories.reloadData()
        noMatches.isHidden = !visibleCategories.isEmpty
        guard !visibleCategories.isEmpty else { return }
        let index = current.flatMap { visibleCategories.firstIndex(of: $0) } ?? 0
        categories.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        showCategory(visibleCategories[index])
    }

    private func showCategory(_ category: Category) {
        guard let page = pages[category], detailCanvas.subviews.first !== page else { return }
        detailCanvas.subviews.first?.removeFromSuperview()
        page.translatesAutoresizingMaskIntoConstraints = false
        detailCanvas.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: detailCanvas.topAnchor, constant: 10),
            page.leadingAnchor.constraint(equalTo: detailCanvas.leadingAnchor, constant: 20),
            page.trailingAnchor.constraint(equalTo: detailCanvas.trailingAnchor, constant: -20),
            page.bottomAnchor.constraint(equalTo: detailCanvas.bottomAnchor, constant: -20)
        ])
        window?.title = category.title
        detailScroll.contentView.scroll(to: .zero)
        detailScroll.reflectScrolledClipView(detailScroll.contentView)
    }

    // MARK: - Preferences

    private func configureControls() {
        configure(language, [(String(localized: "Follow System"), "system"), ("English", "en"), ("简体中文", "zh-Hans")])
        language.target = self
        language.action = #selector(changeLanguage)
        size.widthAnchor.constraint(equalToConstant: 76).isActive = true
        leading.widthAnchor.constraint(equalToConstant: 76).isActive = true
        size.alignment = .right
        leading.alignment = .right
        fonts.widthAnchor.constraint(lessThanOrEqualToConstant: 175).isActive = true
        configure(width, [(String(localized: "Reading Column"), "fixed"), (String(localized: "Full Width"), "full")])
        configure(fonts, [(String(localized: "Theme Default"), "theme"), (String(localized: "System"), "system"),
                          (String(localized: "Serif"), "serif")] + NSFontManager.shared.availableFontFamilies.map { ($0, "installed:\($0)") })
        for control in [fonts, width, size, leading, restore, reduced] {
            control.target = self
            control.action = #selector(save(_:))
        }
        size.delegate = self
        leading.delegate = self
    }

    private func configure(_ popup: NSPopUpButton, _ options: [(String, String)]) {
        for (title, value) in options {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = value
            popup.menu?.addItem(item)
        }
    }

    // Read only this app's override. The merged defaults also include the system language list.
    private var languageChoice: String {
        guard let identifier = Bundle.main.bundleIdentifier,
              let codes = UserDefaults.standard.persistentDomain(forName: identifier)?["AppleLanguages"] as? [String],
              let code = codes.first else { return "system" }
        if code == "en" || code.hasPrefix("en-") { return "en" }
        if code.hasPrefix("zh-Hans") || code == "zh-CN" { return "zh-Hans" }
        return "system"
    }

    @objc private func changeLanguage() {
        guard let choice = language.selectedItem?.representedObject as? String else { return }
        if choice == "system" {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([choice], forKey: "AppleLanguages")
        }
    }

    @objc private func editReadingStyle() {
        guard let window, styleEditor == nil else { return }
        let editor = ReadingStyleEditor(preferences: store.state.preferences) { [weak self] name, css in
            guard let self else { return }
            store.update { state in
                state.preferences.readingScheme = name == "Default" ? nil : name
                state.preferences.readingCSS = css.isEmpty ? nil : css
            }
            refreshControls()
            onChange()
        }
        styleEditor = editor
        if let sheet = editor.window {
            window.beginSheet(sheet) { [weak self] _ in self?.styleEditor = nil }
        }
    }

    private func refreshControls() {
        styleButton.title = (store.state.preferences.readingScheme ?? "Default") + "…"
        let selectedLanguage = languageChoice
        language.select(language.itemArray.first { $0.representedObject as? String == selectedLanguage })
        let prefs = store.state.preferences
        let theme = Theme(rawValue: prefs.appearance) ?? .system
        window?.appearance = theme.appearance
        for (button, choice) in zip(themeButtons, Theme.allCases) {
            let selected = choice == theme
            button.state = selected ? .on : .off
            button.image = choice.preview(selected: selected)
        }
        for (button, key) in [(fonts, prefs.font), (width, prefs.readingWidth)] {
            if let item = button.itemArray.first(where: { $0.representedObject as? String == key }) { button.select(item) }
        }
        size.stringValue = prefs.fontSize.formatted(.number.precision(.fractionLength(0)))
        leading.stringValue = prefs.lineHeight.formatted(.number.precision(.fractionLength(2)))
        restore.state = prefs.restoreSession ? .on : .off
        reduced.state = prefs.reduceTransparency ? .on : .off
    }

    @objc private func save(_ sender: NSControl) {
        store.update { state in
            let value = (sender as? NSPopUpButton)?.selectedItem?.representedObject as? String
            switch sender {
            case fonts: state.preferences.font = value ?? state.preferences.font
            case width: state.preferences.readingWidth = value ?? state.preferences.readingWidth
            case size: state.preferences.fontSize = localizedNumber(size.stringValue) ?? state.preferences.fontSize
            case leading: state.preferences.lineHeight = localizedNumber(leading.stringValue) ?? state.preferences.lineHeight
            case restore: state.preferences.restoreSession = restore.state == .on
            case reduced: state.preferences.reduceTransparency = reduced.state == .on
            default:
                if let button = sender as? NSButton, themeButtons.contains(button) {
                    state.preferences.appearance = Theme.allCases[button.tag].rawValue
                }
            }
            state.preferences.normalize()
        }
        refreshControls()
        onChange()
    }

    private func localizedNumber(_ value: String) -> Double? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.number(from: value)?.doubleValue ?? Double(value)
    }
}

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - NSToolbarDelegate

extension NacreSettings: NSToolbarDelegate {
    package func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    package func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator, .flexibleSpace] }
}

// MARK: - NSTableViewDataSource

extension NacreSettings: NSTableViewDataSource {
    package func numberOfRows(in tableView: NSTableView) -> Int { visibleCategories.count }
}

// MARK: - NSTableViewDelegate

extension NacreSettings: NSTableViewDelegate {
    package func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let category = visibleCategories[row]
        let badge = NSImageView(image: category.badgeImage)
        badge.wantsLayer = true
        badge.layer?.masksToBounds = false
        badge.layer?.shadowOpacity = 0.22
        badge.layer?.shadowRadius = 0.8
        badge.layer?.shadowOffset = CGSize(width: 0, height: -0.75)
        badge.setAccessibilityElement(false)
        badge.widthAnchor.constraint(equalToConstant: 20).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 20).isActive = true
        let label = NSTextField(labelWithString: category.title)
        let cell = NSTableCellView()
        cell.textField = label
        for child in [badge, label] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(child)
            child.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
        }
        badge.leadingAnchor.constraint(equalTo: cell.leadingAnchor).isActive = true
        label.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 8).isActive = true
        return cell
    }

    package func tableViewSelectionDidChange(_ notification: Notification) {
        let row = categories.selectedRow
        guard visibleCategories.indices.contains(row) else { return }
        showCategory(visibleCategories[row])
    }
}

// MARK: - NSTextFieldDelegate

extension NacreSettings: NSTextFieldDelegate {
    package func controlTextDidEndEditing(_ notification: Notification) {
        if let input = notification.object as? NSTextField, input === size || input === leading { save(input) }
    }
}
