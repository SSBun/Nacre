import Foundation
import NacreDomain

/// Reads a document only after any required permission prompt has completed.
package protocol DocumentReading: Sendable {
    func read(_ path: String, revision: String?) async throws -> DocumentData?
}

/// Saves against the file identity and content captured at the last read or write.
package protocol MarkdownStorage: Sendable {
    func markdownForEditing(_ path: String) async throws -> MarkdownFile
    func saveMarkdown(
        _ source: String,
        basedOn baseline: MarkdownFile,
        diagnosticContext: DiagnosticContext?
    ) async throws -> MarkdownFile
}

/// Persists the window's reading state and supplies preferences at render time.
@MainActor
package protocol ReadingStore: AnyObject {
    var readingPreferences: ReaderPreferences { get }
    func saveSession(_ tabs: [ReadingTab], activeIndex: Int?)
    func recordRecent(_ item: LibraryItem)
}

/// Permission prompts and rendering belong to the window that initiated the load.
@MainActor
package protocol ReadingPresentation: AnyObject {
    func presentDocument(_ position: ReadingPosition, ticket: Int, focusEditor: Bool, context: DiagnosticContext?)
    func allowPath(_ path: String, valid: @escaping () -> Bool) async throws -> Bool
    func render(_ document: DocumentData, ticket: Int, bookmark: ReadingBookmark?, preferences: ReaderPreferences) async throws
    func presentReadError(_ error: Error, ticket: Int)
}

/// The editor and confirmation sheet stay outside the draft controller.
@MainActor
package protocol DraftPresentation: AnyObject {
    func askAboutChanges(_ paths: [String]) async -> DraftDecision
    func updateMarkdownStatus()
    func didSaveDraft(at path: String)
    func showAlert(_ message: String)
}

/// A window that can switch between the library, a document and its editor.
@MainActor
package protocol WorkspacePresentation: ReadingPresentation, DraftPresentation {
    func presentLibrary(ticket: Int, focus: Bool)
    func updateToolbar()
}
