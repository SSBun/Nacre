import Foundation
import NacreDomain

/// Coordinates one window. The presentation supplies native controls and prompts.
@MainActor
package final class WorkspaceCoordinator<Buffer: DraftBuffer> {
    package let tabs = TabController()
    package let session: ReadingSession
    package let drafts: DraftController<Buffer>
    private let prepareLiveEdit: ((Buffer) -> Void)?
    private let store: any ReadingStore
    private let diagnostics: any WorkspaceDiagnostics
    private weak var presentation: (any WorkspacePresentation)?
    package private(set) var showingReader = false

    package var currentItem: LibraryItem? { tabs.current?.item }
    package var currentDraft: MarkdownDraft<Buffer>? { currentItem.flatMap { drafts[$0.path] } }
    package var activeEditor: Buffer? { showingReader && currentDraft?.isEditing == true ? currentDraft?.editor : nil }
    package var canEditMarkdown: Bool {
        guard showingReader, let item = currentItem, DocumentData.kind(of: item.url) == "markdown" else { return false }
        return session.isRendered || currentDraft != nil
    }

    package init(files: any DocumentReading & MarkdownStorage, store: any ReadingStore, diagnostics: any WorkspaceDiagnostics,
         presentation: any WorkspacePresentation, prepareLiveEdit: ((Buffer) -> Void)? = nil,
         makeBuffer: @escaping (MarkdownFile) -> Buffer) {
        self.prepareLiveEdit = prepareLiveEdit
        self.store = store
        self.presentation = presentation
        self.diagnostics = diagnostics
        session = ReadingSession(files: files, store: store, diagnostics: diagnostics, presentation: presentation)
        drafts = DraftController(files: files, diagnostics: diagnostics, presentation: presentation, makeBuffer: makeBuffer)
    }

    package func restore(_ saved: [ReadingTab], activeIndex: Int?) -> LibraryItem? {
        guard let tab = tabs.restore(saved, activeIndex: activeIndex), let item = tab.item else { return nil }
        if !item.isDirectory { load(tab, access: false) }
        return item
    }

    package func protects(_ change: LibraryRelocation) -> Bool { drafts.protects(change) }

    package func apply(_ change: LibraryRelocation) {
        guard !protects(change) else { return }
        let reloadCurrent = showingReader && currentItem.map { change.includes($0.path) } == true
        for tab in tabs.items {
            if let path = tab.item?.path, change.includes(path), drafts[path] != nil { drafts.remove(path) }
        }
        tabs.apply(change)
        if reloadCurrent {
            if let tab = tabs.current, tab.item?.isDirectory == false { load(tab, access: false, useBookmark: false) }
            else { backToLibrary(focus: false) }
        }
        saveSession()
    }

    package func saveSession() {
        let index = showingReader || currentItem == nil ? tabs.currentIndex : nil
        store.saveSession(tabs.items, activeIndex: index)
    }

    package func updatePosition(_ position: ReadingPosition, ticket: Int) {
        guard ticket == session.ticket, showingReader, tabs.updatePosition(position) else { return }
        if session.isRendered { saveSession() }
    }

    package func open(_ item: LibraryItem, root: String?, newTab: Bool, revisit: Bool = false) {
        if revisit, !newTab, showingReader, let current = tabs.current, current.item == item {
            load(current, access: true, useBookmark: false)
            return
        }
        // A fresh open uses the current preference. Never replace a pending write or unsaved draft.
        if (!showingReader || currentItem?.path != item.path), drafts[item.path] != nil,
           !protects(LibraryRelocation(source: item.path, destination: nil)) {
            drafts.remove(item.path)
        }
        let saved = (store as? any LibraryRepository)?.state.records?[item.path]?.position
        let start = item.bookmark == nil ? saved ?? ReadingPosition() : ReadingPosition()
        if let tab = tabs.open(item, root: root, newTab: newTab, fromLibrary: !showingReader, position: start) {
            load(tab, access: true)
        }
    }

    package func activate(_ tab: ReadingTab) {
        guard let selected = tabs.visit(tab) else { return }
        load(selected, access: true)
    }

    package func newTab() {
        tabs.newTab()
        backToLibrary()
    }

    package func goBack() {
        guard showingReader else { return }
        guard let tab = tabs.goBack() else { backToLibrary(); return }
        load(tab, access: true, useBookmark: false)
    }

    package func goForward() {
        if let tab = tabs.goForward() { load(tab, access: true, useBookmark: false) }
    }

    package func backToLibrary(focus: Bool = true) {
        if showingReader, let item = currentItem, DocumentData.kind(of: item.url) == "markdown" {
            let context = diagnostics.context(for: item.path, operation: false)
            diagnostics.record(.init(.mode, .init(stage: .mounted, result: .succeeded, mode: .library,
                                                  draft: currentDraft != nil)), context: context)
        }
        session.invalidate()
        showingReader = false
        tabs.returnToLibrary()
        presentation?.presentLibrary(ticket: session.ticket, focus: focus)
        saveSession()
    }

    private func load(_ tab: ReadingTab, access: Bool, useBookmark: Bool = true,
                      focusEditor: Bool = false, operation: DiagnosticContext? = nil, refreshed: DocumentData? = nil,
                      editingOverride: Bool? = nil) {
        guard let item = tab.item else { backToLibrary(); return }
        let context = DocumentData.kind(of: item.url) == "markdown"
            ? operation ?? diagnostics.context(for: item.path, operation: true) : nil
        showingReader = true
        session.begin(tab, focusEditor: focusEditor, context: context)
        if operation == nil {
            diagnostics.record(.init(.draft, .init(stage: .tab, result: .succeeded, draft: currentDraft != nil,
                                                   dirty: currentDraft?.isDirty ?? false)), context: context)
        }
        if let activeEditor, !activeEditor.usesReader {
            store.recordRecent(item)
            saveSession()
            return
        }
        let serial = session.ticket
        let startEditing = editingOverride ?? (currentDraft == nil && refreshed == nil && operation == nil &&
            DocumentData.kind(of: item.url) == "markdown" && store.readingPreferences.openMarkdownInEditMode != false)
        session.load(tab, access: access, useBookmark: useBookmark, context: context, hasDraft: currentDraft != nil,
                     preview: { [weak self] in
                         guard let self else { return nil }
                         if let refreshed { return refreshed }
                         // Only prepare the editable baseline after the normal file access check.
                         if startEditing, let prepareLiveEdit, currentDraft == nil,
                            (try? await drafts.edit(item.path, isCurrent: {
                                self.session.ticket == serial && !Task.isCancelled
                            })) == true, let editor = currentDraft?.editor {
                             prepareLiveEdit(editor)
                         }
                         return drafts.previewData(at: item.path)
                     },
                     onDenied: { [weak self] in self?.backToLibrary() },
                     onRendered: { [weak self] in
                         guard let self else { return }
                         store.recordRecent(item)
                         saveSession()
                         presentation?.updateToolbar()
                     })
    }

    // MARK: - Draft transitions

    package func editMarkdown(prepare: @escaping @MainActor (Buffer) -> Void = { _ in }) {
        guard canEditMarkdown, activeEditor == nil, let tab = tabs.current, let path = tab.item?.path else { return }
        let context = diagnostics.context(for: path, operation: true)
        let serial = session.ticket
        diagnostics.record(.init(.mode, .init(stage: .requested, mode: .editing, draft: currentDraft != nil)), context: context)
        Task {
            do {
                guard try await drafts.edit(path, isCurrent: { self.session.ticket == serial }), session.ticket == serial else {
                    diagnostics.record(.init(.mode, .init(stage: .mounted, result: .stale, mode: .editing)), context: context)
                    return
                }
                if let editor = drafts[path]?.editor { prepare(editor) }
                load(tab, access: false, useBookmark: false, focusEditor: true, operation: context)
            } catch {
                diagnostics.record(.init(.mode, .init(stage: .mounted, result: .failed, mode: .editing)), context: context)
                if session.ticket == serial { presentation?.showAlert(error.localizedDescription) }
            }
        }
    }

    package func changeEditor(_ prepare: (Buffer) -> Void) {
        guard let editor = activeEditor, let tab = tabs.current else { return }
        prepare(editor)
        load(tab, access: false, useBookmark: false, focusEditor: true)
    }

    package func previewMarkdown() {
        guard let tab = tabs.current, activeEditor != nil, let path = tab.item?.path else { return }
        let context = diagnostics.context(for: path, operation: true)
        diagnostics.record(.init(.mode, .init(stage: .requested, mode: .reading, draft: true)), context: context)
        drafts.preview(path)
        load(tab, access: false, useBookmark: false, operation: context)
    }

    package func close(_ tab: ReadingTab) {
        if let path = tab.item?.path, tabs.isLastReference(to: path, excluding: tab.id), drafts[path]?.isDirty == true {
            Task {
                guard await drafts.confirmChanges(for: [path], stage: .close) else { return }
                finishClosing(tab)
            }
        } else { finishClosing(tab) }
    }

    private func finishClosing(_ tab: ReadingTab) {
        guard tabs.items.contains(where: { $0.id == tab.id }) else { return }
        let wasActive = tabs.activeID == tab.id
        tabs.close(tab.id)
        if let path = tab.item?.path, tabs.isLastReference(to: path, excluding: tab.id) { drafts.remove(path) }
        guard wasActive else { saveSession(); presentation?.updateToolbar(); return }
        guard let remaining = tabs.current, remaining.item?.isDirectory == false else { backToLibrary(); return }
        load(remaining, access: true)
    }

    package func refreshText(_ document: DocumentData, ticket serial: Int) {
        guard serial == session.ticket, showingReader, activeEditor?.usesReader != false,
              let tab = tabs.current, let path = tab.item?.path,
              !protects(LibraryRelocation(source: path, destination: nil)) else { return }
        let live = activeEditor != nil
        if let currentDraft, currentDraft.preview.contents == document.contents { return }
        if currentDraft != nil { drafts.remove(path) }
        load(tab, access: false, useBookmark: false, refreshed: live ? nil : document, editingOverride: live)
    }

    package func reload(ticket serial: Int) async -> Bool {
        guard serial == session.ticket, showingReader, let tab = tabs.current, let path = tab.item?.path else { return false }
        if drafts[path]?.isDirty == true {
            guard await drafts.confirmChanges(for: [path], stage: .reload), serial == session.ticket else { return false }
        }
        drafts.remove(path)
        load(tab, access: true, useBookmark: false)
        return true
    }

    package func finishClosingWindow() {
        drafts.removeAll()
        if showingReader, let tab = tabs.current { load(tab, access: false) }
    }
}
