import Foundation
import UniformTypeIdentifiers

package struct ReaderError: LocalizedError {
    package let errorDescription: String?
    package init(_ message: String) { errorDescription = message }
    package init(localized message: String.LocalizationValue) { errorDescription = String(localized: message) }
}

package struct DocumentData: Sendable {
    package let url: URL
    package let kind: String
    package let revision: String
    package let contents: Data

    package init(url: URL, kind: String, revision: String, contents: Data) {
        self.url = url
        self.kind = kind
        self.revision = revision
        self.contents = contents
    }

    package static func kind(of url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": return "markdown"
        case "excalidraw": return "excalidraw"
        case "json": return "json"
        case "htm", "html": return "html"
        case "pdf": return "pdf"
        case "png", "jpg", "jpeg", "gif", "webp", "avif", "svg": return "image"
        default: return "other"
        }
    }

    package var text: String? { String(data: contents, encoding: .utf8) }

    package var imageURL: String {
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return "data:\(mime);base64,\(contents.base64EncodedString())"
    }
}

/// A snapshot of the authorized file on disk, independent of preview support.
package struct DocumentFileInfo: Sendable {
    package let url: URL
    package let size: Int64
    package let modified: Date

    package init(url: URL, size: Int64, modified: Date) {
        self.url = url
        self.size = size
        self.modified = modified
    }
}
