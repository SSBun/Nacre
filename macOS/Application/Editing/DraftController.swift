import Foundation
import NacreDomain

/// The live source belongs to the editor, including changes made during a save.
@MainActor
package protocol DraftBuffer: AnyObject {
    var usesReader: Bool { get }
    var source: String { get }
    var onChange: (() -> Void)? { get set }
}

package extension DraftBuffer {
    var usesReader: Bool { false }
}

package enum DraftDecision {
    /// Write the listed drafts before continuing.
    case save
    /// Let the caller drop the drafts when it completes the requested transition.
    case discard
    /// Leave the workspace unchanged.
    case cancel
}

@MainActor
package final class MarkdownDraft<Buffer: DraftBuffer> {
    fileprivate(set) var file: MarkdownFile
    package fileprivate(set) var isEditing = true
    package let editor: Buffer
    package var preview: DocumentData { file.preview(of: editor.source) }
    package var isDirty: Bool { !editor.source.utf8.elementsEqual(file.source.utf8) }

    fileprivate init(file: MarkdownFile, editor: Buffer) {
        self.file = file
        self.editor = editor
    }
}

/// Shares one buffer and at most one outstanding write per canonical file path.
@MainActor
package final class DraftController<Buffer: DraftBuffer> {
    private let files: any MarkdownStorage
    private let diagnostics: any WorkspaceDiagnostics
    private let makeBuffer: (MarkdownFile) -> Buffer
    private weak var presentation: (any DraftPresentation)?
    private var drafts: [String: MarkdownDraft<Buffer>] = [:]
    private var saves: [String: Task<Bool, Never>] = [:]
    private var resolvingChanges = false

    package var hasChanges: Bool { drafts.values.contains(where: \.isDirty) }

    init(files: any MarkdownStorage, diagnostics: any WorkspaceDiagnostics,
         presentation: any DraftPresentation, makeBuffer: @escaping (MarkdownFile) -> Buffer) {
        self.files = files
        self.diagnostics = diagnostics
        self.presentation = presentation
        self.makeBuffer = makeBuffer
    }

    subscript(path: String) -> MarkdownDraft<Buffer>? { drafts[path] }

    func edit(_ path: String, isCurrent: () -> Bool) async throws -> Bool {
        guard isCurrent() else { return false }
        if let draft = drafts[path] {
            draft.isEditing = true
            return true
        }
        let file = try await files.markdownForEditing(path)
        guard isCurrent() else { return false }
        guard file.path == path else {
            throw ReaderError(localized: "The Markdown file moved or changed on disk. Your draft is still open.")
        }
        let editor = makeBuffer(file)
        editor.onChange = { [weak self] in self?.presentation?.updateMarkdownStatus() }
        drafts[path] = MarkdownDraft(file: file, editor: editor)
        return true
    }

    func preview(_ path: String) { drafts[path]?.isEditing = false }

    func previewData(at path: String) -> DocumentData? {
        drafts[path]?.preview
    }

    func protects(_ change: LibraryRelocation) -> Bool {
        drafts.contains { change.includes($0.key) && $0.value.isDirty } || saves.keys.contains(where: change.includes)
    }

    func remove(_ path: String) {
        drafts.removeValue(forKey: path)
        presentation?.updateMarkdownStatus()
    }

    func removeAll() {
        drafts.removeAll()
        presentation?.updateMarkdownStatus()
    }

    @discardableResult
    package func save(_ path: String) async -> Bool {
        if let save = saves[path] { return await save.value }
        guard let draft = drafts[path], draft.isDirty else { return true }
        let source = draft.editor.source
        let baseline = draft.file
        let context = diagnostics.context(for: path, operation: true)
        diagnostics.record(.init(.save, .init(stage: .requested, result: .started, dirty: true)), context: context)
        let save = Task { @MainActor in
            defer { saves.removeValue(forKey: path) }
            do {
                draft.file = try await files.saveMarkdown(source, basedOn: baseline, diagnosticContext: context)
                presentation?.didSaveDraft(at: path)
                diagnostics.record(.init(.save, .init(stage: .draftUpdate, result: .succeeded, dirty: draft.isDirty)), context: context)
                return true
            } catch {
                diagnostics.record(.init(.save, .init(stage: .draftUpdate, result: .failed, dirty: draft.isDirty)), context: context)
                presentation?.showAlert(error.localizedDescription)
                return false
            }
        }
        saves[path] = save
        return await save.value
    }

    /// A successful write can still leave edits made since the write began.
    package func confirmChanges(for paths: [String]? = nil, stage: DiagnosticEvent.Stage) async -> Bool {
        guard !resolvingChanges else { return false }
        let dirty = (paths ?? drafts.keys.sorted()).filter { drafts[$0]?.isDirty == true }
        guard !dirty.isEmpty else { return true }
        resolvingChanges = true
        let context = diagnostics.context(for: dirty.count == 1 ? dirty.first : nil, operation: true)
        diagnostics.record(.init(.draft, .init(stage: stage, result: .started, dirty: true, count: dirty.count)), context: context)
        var result = DiagnosticEvent.Result.cancelled
        defer {
            resolvingChanges = false
            diagnostics.record(.init(.draft, .init(stage: stage, result: result, count: dirty.count)), context: context)
        }
        switch await presentation?.askAboutChanges(dirty) ?? .cancel {
        case .save:
            result = .failed
            for path in dirty {
                guard await save(path) else { return false }
            }
            guard dirty.allSatisfy({ drafts[$0]?.isDirty != true }) else { return false }
            if paths == nil && hasChanges { return false }
            result = .succeeded
            return true
        case .discard:
            result = .discarded
            return true
        case .cancel:
            return false
        }
    }
}
