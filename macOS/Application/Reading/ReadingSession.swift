import Foundation
import NacreDomain

/// Invalidates the previous load before any view or selection changes.
@MainActor
package final class ReadingSession {
    private let files: any DocumentReading
    private let store: any ReadingStore
    private let diagnostics: any WorkspaceDiagnostics
    private weak var presentation: (any ReadingPresentation)?
    private var loading: Task<Void, Never>?
    package private(set) var ticket = 0
    private(set) var isRendered = false

    init(files: any DocumentReading, store: any ReadingStore,
         diagnostics: any WorkspaceDiagnostics, presentation: any ReadingPresentation) {
        self.files = files
        self.store = store
        self.diagnostics = diagnostics
        self.presentation = presentation
    }

    /// Restores the tab's saved position before the renderer can publish a new one.
    func begin(_ tab: ReadingTab, focusEditor: Bool, context: DiagnosticContext?) {
        invalidate()
        presentation?.presentDocument(tab.position, ticket: ticket, focusEditor: focusEditor, context: context)
    }

    func invalidate() {
        loading?.cancel()
        loading = nil
        ticket += 1
        isRendered = false
    }

    func load(_ tab: ReadingTab, access: Bool, useBookmark: Bool, context: DiagnosticContext?,
              hasDraft: Bool, preview: @escaping @MainActor () async -> DocumentData?,
              onDenied: @escaping () -> Void, onRendered: @escaping () -> Void) {
        guard let item = tab.item else { return }
        let serial = ticket
        let isCurrent = { [weak self] in self?.ticket == serial && !Task.isCancelled }
        loading = Task { [weak self] in
            guard let self, isCurrent(), let presentation else { return }
            let started = DispatchTime.now().uptimeNanoseconds
            var result = DiagnosticEvent.Result.stale
            diagnostics.record(.init(.preview, .init(stage: .render, result: .started, draft: hasDraft)), context: context)
            defer {
                if ticket == serial { loading = nil }
                diagnostics.record(.init(.preview, .init(stage: .render, result: result, draft: hasDraft,
                    durationMs: Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)), context: context)
            }
            do {
                if access {
                    let allowed = try await presentation.allowPath(item.path, valid: isCurrent)
                    guard isCurrent() else { return }
                    guard allowed else { result = .denied; onDenied(); return }
                }
                let data: DocumentData
                let draft = await preview()
                guard isCurrent() else { return }
                if let draft {
                    data = draft
                } else if let file = try await files.read(item.path, revision: nil) {
                    data = file
                } else {
                    throw ReaderError(localized: "Could not read the file.")
                }
                guard isCurrent() else { return }
                let bookmark = useBookmark && tab.scrollTop == 0 && tab.pdf == nil ? item.bookmark : nil
                try await presentation.render(data, ticket: serial, bookmark: bookmark, preferences: store.readingPreferences)
                guard isCurrent() else { return }
                isRendered = true
                result = .succeeded
                diagnostics.record(.init(.mode, .init(stage: .mounted, result: .succeeded, mode: .reading,
                                                      draft: hasDraft)), context: context)
                onRendered()
            } catch {
                guard isCurrent() else { return }
                result = .failed
                presentation.presentReadError(error, ticket: serial)
            }
        }
    }
}
