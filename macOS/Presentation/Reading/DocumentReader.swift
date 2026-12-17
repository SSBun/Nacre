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
    private var active: (any DocumentRenderer<NSView>)?
    func focusContent() {
        guard let surface = active?.view else { return }
        surface.window?.makeFirstResponder(surface)
    }

    var supportsSearch: Bool { active is any DocumentSearching }
    var supportsBookmarks: Bool { active is any ReadingBookmarkProviding }
    var supportsPageControls: Bool { active is any PageControlling }
    var onFailure: (() -> Void)?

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

    package override func loadView() {
        view = NSView()
        rail.onJump = { [weak self] id in self?.scrollTo(id) }
        for surface in [progress, message, rail] {
            surface.translatesAutoresizingMaskIntoConstraints = false
            surface.isHidden = true
            view.addSubview(surface)
        }
        NSLayoutConstraint.activate([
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
        clear(ticket)
        self.position = position
        progress.isHidden = false
        progress.startAnimation(nil)
    }

    func clear(_ ticket: Int) {
        self.ticket = ticket
        diagnosticContext = nil
        let previous = active
        active = nil
        readingProgress = nil
        outline = []
        onProgress?(nil)
        rail.reset()
        rail.scrollTarget = nil
        (previous as? any ChapterProgressProviding)?.onChapterProgress = nil
        previous?.reset()
        previous?.view.removeFromSuperview()
        message.isHidden = true
        progress.stopAnimation(nil)
        progress.isHidden = true
        onOutline?([])
    }

    func showError(_ error: Error, ticket: Int) {
        guard self.ticket == ticket else { return }
        clear(ticket)
        message.stringValue = error.localizedDescription
        message.isHidden = false
        onFailure?()
    }

    func show(_ data: DocumentData, ticket: Int, bookmark: ReadingBookmark?, preferences: ReaderPreferences) async throws {
        guard self.ticket == ticket else { return }
        let renderer = rendererForDocument(data)
        active = renderer
        let surface = renderer.view
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface, positioned: .below, relativeTo: progress)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.topAnchor.constraint(equalTo: view.topAnchor),
            surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        view.layoutSubtreeIfNeeded()
        let source = data.url.path
        let isCurrent = { [weak self] in self?.ticket == ticket && self?.active != nil }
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
        guard isCurrent() else { throw CancellationError() }
        progress.stopAnimation(nil)
        progress.isHidden = true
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
