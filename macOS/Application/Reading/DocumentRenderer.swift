import Foundation
import NacreDomain

/// Input and callbacks valid for one document load. Discard them on reset.
package struct RenderRequest {
    package let document: DocumentData
    package let ticket: Int
    package let position: ReadingPosition
    package let bookmark: ReadingBookmark?
    package let preferences: ReaderPreferences
    package let edit: (@MainActor (String) -> Void)?
    package let exitEditing: (@MainActor () -> Void)?
    package let reportPosition: @MainActor (ReadingPosition) -> Void
    package let followLink: @MainActor (String) async throws -> Void
    package let readImage: @MainActor (String) async throws -> String?
    package let reportFailure: @MainActor (Error) -> Void

    package init(
        document: DocumentData,
        ticket: Int,
        position: ReadingPosition,
        bookmark: ReadingBookmark?,
        preferences: ReaderPreferences,
        edit: (@MainActor (String) -> Void)? = nil,
        exitEditing: (@MainActor () -> Void)? = nil,
        reportPosition: @escaping @MainActor (ReadingPosition) -> Void,
        followLink: @escaping @MainActor (String) async throws -> Void,
        readImage: @escaping @MainActor (String) async throws -> String?,
        reportFailure: @escaping @MainActor (Error) -> Void
    ) {
        self.document = document
        self.ticket = ticket
        self.position = position
        self.bookmark = bookmark
        self.preferences = preferences
        self.edit = edit
        self.exitEditing = exitEditing
        self.reportPosition = reportPosition
        self.followLink = followLink
        self.readImage = readImage
        self.reportFailure = reportFailure
    }
}

/// Renders authorized content. A new request can start while an earlier one awaits I/O.
@MainActor
package protocol DocumentRenderer<Surface>: AnyObject {
    /// A stable surface that the host mounts before rendering.
    associatedtype Surface
    var view: Surface { get }
    /// Returns the outline for this load, or an empty array for unstructured content.
    func render(_ request: RenderRequest) async throws -> [DocumentHeading]
    /// Invalidates pending work and releases the current document.
    func reset()
}

@MainActor
package protocol LiveEditingSurface: AnyObject {
    func restoreEditingPosition(_ position: ReadingPosition)
}

/// Navigates to identifiers supplied by the current document's outline.
@MainActor
package protocol OutlineNavigating: DocumentRenderer {
    func scrollTo(_ heading: String)
}

/// The fraction tracks scroll travel. Heading offsets use the full document height and are sent on reflow.
package struct ChapterProgress: Decodable {
    package let fraction: Double
    package let current: Int
    package let scrollable: Bool
    package let offsets: [Double]?
    package let minutes: Double?

    package init(fraction: Double, current: Int, scrollable: Bool, offsets: [Double]? = nil, minutes: Double? = nil) {
        self.minutes = minutes
        self.fraction = fraction
        self.current = current
        self.scrollable = scrollable
        self.offsets = offsets
    }
}

@MainActor
package protocol ChapterProgressProviding: OutlineNavigating {
    var onChapterProgress: ((ChapterProgress) -> Void)? { get set }
}

/// Searches within the rendered document. An empty query clears the selection.
@MainActor
package protocol DocumentSearching: DocumentRenderer {
    func find(_ query: String, backwards: Bool) async -> String
}

/// Captures a reusable location in the current document.
@MainActor
package protocol ReadingBookmarkProviding: DocumentRenderer {
    func readingBookmark() async -> ReadingBookmark?
}

/// Applies typography changes without opening the document again.
@MainActor
package protocol ReaderPreferenceApplying: DocumentRenderer {
    func changePreferences(_ preferences: ReaderPreferences)
}

/// Supported actions in the reader's page menu.
package enum PageCommand {
    /// Shows a zero-based page in the current document.
    case show(Int)
    /// Moves to the preceding page.
    case previous
    /// Moves to the following page.
    case next
    /// Enlarges the current page.
    case zoomIn
    /// Reduces the current page.
    case zoomOut
    /// Restores automatic scaling.
    case fit
    /// Displays a continuous column of pages.
    case continuous
    /// Displays one page at a time.
    case singlePage
}

/// Handles the existing page and zoom controls for paginated documents.
@MainActor
package protocol PageControlling: DocumentRenderer {
    func performPageCommand(_ command: PageCommand)
}
