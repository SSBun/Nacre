import Foundation

/// Records workflow events without exposing storage or capture configuration.
package protocol WorkspaceDiagnostics: Sendable {
    func context(for document: String?, operation: Bool) -> DiagnosticContext?
    func record(_ event: @autoclosure () -> DiagnosticEvent, context: DiagnosticContext?)
}

package struct DiagnosticContext: Sendable {
    package let capture: UUID
    package let documentID: UUID?
    package let operationID: UUID?

    package init(capture: UUID, documentID: UUID?, operationID: UUID?) {
        self.capture = capture
        self.documentID = documentID
        self.operationID = operationID
    }
}

package struct DiagnosticEvent: Sendable {
    package enum Name: String, Encodable, Sendable {
        case started = "capture.started"
        case stopped = "capture.stopped"
        case marker = "capture.marker"
        case dropped = "capture.dropped"
        case mode = "editor.mode"
        case presentation = "editor.presentation"
        case glyphs = "editor.glyphs"
        case preview = "preview.render"
        case save = "markdown.save"
        case draft = "draft.transition"

        package var component: String {
            switch self {
            case .started, .stopped, .marker, .dropped: return "capture"
            case .mode, .presentation, .glyphs, .draft: return "editor"
            case .preview: return "preview"
            case .save: return "file"
            }
        }

        package var coalesces: Bool { self == .presentation || self == .glyphs }
    }

    package enum Stage: String, Encodable, Sendable {
        case requested, mounted, render, webContent, fileCheck, replace, draftUpdate, tab, reload, close, quit
    }

    package enum Result: String, Encodable, Sendable {
        case started, succeeded, applied, unchanged, markedText, unsupportedSyntax
        case failed, cancelled, stale, denied, changedOnDisk, tooLarge, ioFailure, discarded
    }

    package enum Mode: String, Encodable, Sendable { case library, reading, editing }
    package enum Trigger: String, Encodable, Sendable { case load, selection, textChange }
    package enum Block: String, Encodable, Sendable { case plain, heading, bullet, orderedList, quote }

    package struct Details: Encodable, Sendable {
        package var stage: Stage?
        package var result: Result?
        package var mode: Mode?
        package var trigger: Trigger?
        package var block: Block?
        package var draft: Bool?
        package var dirty: Bool?
        package var focused: Bool?
        package var markedText: Bool?
        package var inlineCodeCandidate: Bool?
        package var inlineLinkCandidate: Bool?
        package var length: Int?
        package var selectionLocation: Int?
        package var selectionLength: Int?
        package var headings: Int?
        package var listItems: Int?
        package var quotes: Int?
        package var hiddenMarkers: Int?
        package var replacedBullets: Int?
        package var presentationRevision: Int?
        package var durationMs: Double?
        package var count: Int?

        package init(
            stage: Stage? = nil,
            result: Result? = nil,
            mode: Mode? = nil,
            trigger: Trigger? = nil,
            block: Block? = nil,
            draft: Bool? = nil,
            dirty: Bool? = nil,
            focused: Bool? = nil,
            markedText: Bool? = nil,
            inlineCodeCandidate: Bool? = nil,
            inlineLinkCandidate: Bool? = nil,
            length: Int? = nil,
            selectionLocation: Int? = nil,
            selectionLength: Int? = nil,
            headings: Int? = nil,
            listItems: Int? = nil,
            quotes: Int? = nil,
            hiddenMarkers: Int? = nil,
            replacedBullets: Int? = nil,
            presentationRevision: Int? = nil,
            durationMs: Double? = nil,
            count: Int? = nil
        ) {
            self.stage = stage
            self.result = result
            self.mode = mode
            self.trigger = trigger
            self.block = block
            self.draft = draft
            self.dirty = dirty
            self.focused = focused
            self.markedText = markedText
            self.inlineCodeCandidate = inlineCodeCandidate
            self.inlineLinkCandidate = inlineLinkCandidate
            self.length = length
            self.selectionLocation = selectionLocation
            self.selectionLength = selectionLength
            self.headings = headings
            self.listItems = listItems
            self.quotes = quotes
            self.hiddenMarkers = hiddenMarkers
            self.replacedBullets = replacedBullets
            self.presentationRevision = presentationRevision
            self.durationMs = durationMs
            self.count = count
        }

        package var failed: Bool {
            switch result {
            case .failed, .denied, .changedOnDisk, .ioFailure, .tooLarge: return true
            default: return false
            }
        }
    }

    package let name: Name
    package let details: Details

    package init(_ name: Name, _ details: Details = Details()) {
        self.name = name
        self.details = details
    }
}

/// Capture state and controls shared by the editor, reader and settings window.
package protocol DiagnosticSettings: AnyObject, WorkspaceDiagnostics {
    var changeNotification: Notification.Name { get }
    var currentStatus: DiagnosticStatus { get }
    var isRecording: Bool { get }
    func setEnabled(_ enabled: Bool, snapshot: DiagnosticSnapshot)
    func record(_ event: @autoclosure () -> DiagnosticEvent, document: String?)
}

package enum DiagnosticState: Sendable {
    case off, starting, recording, stopping, limited, failed
}

package struct DiagnosticStatus: Sendable {
    package var requested = false
    package var state = DiagnosticState.off
    package var file: URL?
    package var lastMarker: Date?

    package init() {}
}

package struct DiagnosticSnapshot {
    package var document: String?
    package var mode: DiagnosticEvent.Mode
    package var draft: Bool
    package var dirty: Bool

    package init(
        document: String? = nil,
        mode: DiagnosticEvent.Mode = .library,
        draft: Bool = false,
        dirty: Bool = false
    ) {
        self.document = document
        self.mode = mode
        self.draft = draft
        self.dirty = dirty
    }
}
