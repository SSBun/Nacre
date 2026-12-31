import AppKit
import NacreDomain
import NacreApplication

/// Hosts one renderer at a time and rejects callbacks from obsolete loads.
@MainActor
package final class DocumentReader: NSViewController {
    var onFollowLink: ((String, String) async throws -> Void)?
    var onReadImage: ((String, String, @escaping () -> Bool) async throws -> String)?
    var onPosition: ((Int, ReadingPosition) -> Void)?
    private(set) var readingProgress: ChapterProgress?
    private(set) var outline: [DocumentHeading] = []
    var onProgress: ((ChapterProgress?) -> Void)?
    private let rail = ChapterProgressRail()
    var showsContents: Bool = false { didSet { rail.suppressed = showsContents } }
    var onOutline: (([DocumentHeading]) -> Void)?
    private let diagnostics: any WorkspaceDiagnostics
    var diagnosticContext: DiagnosticContext?

    private let rendererForDocument: (DocumentData) -> any DocumentRenderer<NSView>
    private var displayed: (any DocumentRenderer<NSView>)?
    private var rendering: (any DocumentRenderer<NSView>)?
    private var active: (any DocumentRenderer<NSView>)? { shield.isHidden ? displayed : nil }
    private let shield = NSView()
    private var loadingDelay: Task<Void, Never>?
    func focusContent() {
        guard let surface = active?.view else { return }
        surface.window?.makeFirstResponder(surface)
    }

    var supportsSearch: Bool { active is any DocumentSearching }
    var supportsBookmarks: Bool { active is any ReadingBookmarkProviding }
    var supportsPageControls: Bool { active is any PageControlling }
    var onFailure: (() -> Void)?

    private let changeBar = NSStackView()
    private var observation: Task<Void, Never>?
    private var refreshAction: (() -> Void)?
    private var surfaceTop: NSLayoutConstraint?

    private func showChange(_ visible: Bool) {
        changeBar.isHidden = !visible
        surfaceTop?.constant = visible ? 40 : 0
    }

    @objc private func dismissChange() { showChange(false) }
    @objc private func refreshNow() { refreshAction?() }

    func observeText(_ document: DocumentData, path: String, files: any DocumentReading,
                     canRead: @escaping () -> Bool, automatic: @escaping () -> Bool, apply: @escaping (DocumentData) -> Void) {
        guard ["markdown", "text", "html", "json"].contains(document.kind) else { return }
        let serial = ticket
        refreshAction = { [weak self] in
            Task { [weak self] in
                guard canRead(), let latest = try? await files.read(path, revision: nil),
                      let self, self.ticket == serial, canRead() else { return }
                if latest.contents == document.contents { self.showChange(false) }
                else { apply(latest) }
            }
        }
        observation = Task { [weak self] in
            var revision = document.revision
            var pending: DocumentData?
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                    guard self != nil else { return }
                    guard canRead() else { continue }
                    let update = try await files.read(path, revision: revision)
                    guard !Task.isCancelled, let self else { return }
                    if let update {
                        revision = update.revision
                        let changed = update.contents != document.contents
                        if pending?.contents != update.contents { showChange(changed && !automatic()) }
                        pending = changed ? update : nil
                    }
                    if let pending, automatic() { apply(pending) }
                } catch is CancellationError { return }
                catch { continue } // Keep the preview during a temporary replacement or read failure.
            }
        }
    }

    private let progress = NSProgressIndicator()
    private let message = NSTextField(wrappingLabelWithString: "")
    private var ticket = 0
    private var position = ReadingPosition()

    package init(diagnostics: any WorkspaceDiagnostics, rendererForDocument: @escaping (DocumentData) -> any DocumentRenderer<NSView>) {
        self.diagnostics = diagnostics
        self.rendererForDocument = rendererForDocument
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private let changeLabel = NSTextField(labelWithString: "")
    private lazy var refreshButton = NSButton(title: "", target: self, action: #selector(refreshNow))
    private lazy var closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)!, target: self, action: #selector(dismissChange))

    func refreshLanguage() {
        changeLabel.stringValue = String(localized: "This file has changed on disk.")
        refreshButton.title = String(localized: "Refresh Now")
        closeButton.toolTip = String(localized: "Close")
        closeButton.setAccessibilityLabel(closeButton.toolTip)
    }

    package override func loadView() {
        view = NSView()
        rail.onJump = { [weak self] id in self?.scrollTo(id) }
        refreshLanguage()
        changeLabel.lineBreakMode = .byTruncatingTail
        changeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        closeButton.isBordered = false
        changeBar.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        changeBar.addArrangedSubview(changeLabel)
        changeBar.addArrangedSubview(refreshButton)
        changeBar.addArrangedSubview(closeButton)
        shield.frame = view.bounds
        shield.autoresizingMask = [.width, .height]
        shield.isHidden = true
        view.addSubview(shield)
        for surface in [progress, message, rail, changeBar] {
            surface.translatesAutoresizingMaskIntoConstraints = false
            surface.isHidden = true
            view.addSubview(surface)
        }
        NSLayoutConstraint.activate([
            changeBar.topAnchor.constraint(equalTo: view.topAnchor),
            changeBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            changeBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            changeBar.heightAnchor.constraint(equalToConstant: 40),
            rail.leadingAnchor.constraint(equalTo: view.leadingAnchor), rail.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rail.topAnchor.constraint(equalTo: view.topAnchor), rail.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            progress.centerXAnchor.constraint(equalTo: view.centerXAnchor), progress.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            message.centerXAnchor.constraint(equalTo: view.centerXAnchor), message.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.72)
        ])
        progress.style = .spinning
        progress.controlSize = .small
        message.textColor = .secondaryLabelColor
        message.alignment = .center
    }

    func begin(_ ticket: Int, position: ReadingPosition) {
        clear(ticket, preserveContent: true)
        self.position = position
        shield.isHidden = false
        loadingDelay = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard let self, self.ticket == ticket, !Task.isCancelled else { return }
            progress.isHidden = false
            progress.startAnimation(nil)
        }
    }

    private func finishLoading() {
        loadingDelay?.cancel()
        loadingDelay = nil
        shield.isHidden = true
        progress.stopAnimation(nil)
        progress.isHidden = true
    }

    func clear(_ ticket: Int, preserveContent: Bool = false) {
        observation?.cancel()
        observation = nil
        refreshAction = nil
        showChange(false)
        self.ticket = ticket
        diagnosticContext = nil
        if let rendering, rendering !== displayed {
            rendering.reset()
            rendering.view.removeFromSuperview()
        }
        rendering = nil
        if let surface = displayed?.view, let responder = surface.window?.firstResponder as? NSView,
           responder === surface || responder.isDescendant(of: surface) {
            surface.window?.makeFirstResponder(nil)
        }
        readingProgress = nil
        outline = []
        onProgress?(nil)
        rail.reset()
        rail.scrollTarget = nil
        (displayed as? any ChapterProgressProviding)?.onChapterProgress = nil
        if !preserveContent {
            displayed?.reset()
            displayed?.view.removeFromSuperview()
            displayed = nil
            surfaceTop = nil
        }
        message.isHidden = true
        finishLoading()
        onOutline?([])
    }

    func showError(_ error: Error, ticket: Int) {
        guard self.ticket == ticket else { return }
        clear(ticket)
        message.stringValue = error.localizedDescription
        message.isHidden = false
        onFailure?()
    }

    func show(_ data: DocumentData, ticket: Int, bookmark: ReadingBookmark?, preferences: ReaderPreferences,
              editor: MarkdownEditor? = nil, exitEditing: @escaping @MainActor () -> Void = {}) async throws {
        guard self.ticket == ticket else { return }
        let renderer = rendererForDocument(data)
        rendering = renderer
        let surface = renderer.view
        var top = surfaceTop
        if renderer !== displayed {
            surface.alphaValue = 0
            surface.translatesAutoresizingMaskIntoConstraints = false
            let constraint = surface.topAnchor.constraint(equalTo: view.topAnchor)
            top = constraint
            view.addSubview(surface, positioned: .below, relativeTo: displayed?.view ?? shield)
            NSLayoutConstraint.activate([
                surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                constraint,
                surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        } else {
            renderer.reset()
        }
        view.layoutSubtreeIfNeeded()
        let source = data.url.path
        let isCurrent = { [weak self] in self?.ticket == ticket && (self?.rendering != nil || self?.displayed != nil) }
        if let provider = renderer as? any ChapterProgressProviding {
            rail.scrollTarget = surface
            provider.onChapterProgress = { [weak self] progress in
                guard isCurrent() else { return }
                self?.readingProgress = progress
                self?.onProgress?(progress)
                if data.kind == "markdown" { self?.rail.update(progress) }
            }
        }
        let request = RenderRequest(
            document: data, ticket: ticket, position: position, bookmark: bookmark, preferences: preferences,
            edit: editor?.acceptLiveChange, exitEditing: editor == nil ? nil : exitEditing,
            reportPosition: { [weak self] position in
                guard isCurrent() else { return }
                self?.onPosition?(ticket, position)
            },
            followLink: { [weak self] target in
                guard isCurrent() else { return }
                try await self?.onFollowLink?(source, target)
            },
            readImage: { [weak self] target in
                guard isCurrent() else { return nil }
                return try await self?.onReadImage?(source, target, isCurrent)
            },
            reportFailure: { [weak self] error in
                guard let self, isCurrent() else { return }
                if data.kind == "markdown" {
                    let log = diagnostics
                    let context = diagnosticContext ?? log.context(for: source, operation: false)
                    log.record(.init(.preview, .init(stage: .webContent, result: .failed)), context: context)
                }
                showError(error, ticket: ticket)
            }
        )
        let headings = try await renderer.render(request)
        guard isCurrent(), rendering === renderer else { throw CancellationError() }
        if renderer !== displayed {
            displayed?.reset()
            displayed?.view.removeFromSuperview()
        }
        surface.alphaValue = 1
        displayed = renderer
        if editor != nil, let window = surface.window, window.firstResponder == nil || window.firstResponder === window {
            window.makeFirstResponder(surface)
        }
        rendering = nil
        surfaceTop = top
        finishLoading()
        if data.kind == "markdown", renderer is any ChapterProgressProviding { rail.setOutline(headings) }
        outline = renderer is any OutlineNavigating ? headings : []
        onOutline?(outline)
    }

    func changePreferences(_ preferences: ReaderPreferences) {
        (active as? any ReaderPreferenceApplying)?.changePreferences(preferences)
    }

    func scrollTo(_ heading: String) {
        (active as? any OutlineNavigating)?.scrollTo(heading)
    }

    func readingBookmark() async -> ReadingBookmark? {
        await (active as? any ReadingBookmarkProviding)?.readingBookmark()
    }

    func find(_ query: String, backwards: Bool) async -> String {
        await (active as? any DocumentSearching)?.find(query, backwards: backwards) ?? ""
    }

    func performPageCommand(_ command: PageCommand) {
        (active as? any PageControlling)?.performPageCommand(command)
    }
}
