import Foundation

package struct WorkspaceEntry: Sendable, Equatable {
    package let name: String
    package let path: String
    package let isDirectory: Bool
    package let fileKind: String
    package let modified: Date?
    package let byteCount: Int?
    package var children: [WorkspaceEntry]?

    package init(
        name: String,
        path: String,
        isDirectory: Bool,
        fileKind: String,
        modified: Date?,
        byteCount: Int? = nil,
        children: [WorkspaceEntry]? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.fileKind = fileKind
        self.modified = modified
        self.byteCount = byteCount
        self.children = children
    }
}

package struct WorkspaceListing: Sendable {
    package let entries: [WorkspaceEntry]
    package let notice: String?
    package let visited: Int

    package init(entries: [WorkspaceEntry], notice: String?, visited: Int) {
        self.entries = entries
        self.notice = notice
        self.visited = visited
    }
}

package struct ReadingBookmark: Codable, Hashable {
    package let heading: String?
    package let page: Int?
    package let label: String

    package init(heading: String?, page: Int?, label: String) {
        self.heading = heading
        self.page = page
        self.label = label
    }
}

package struct LibraryItem: Codable, Hashable {
    package let kind: String
    package let path: String
    package var bookmark: ReadingBookmark?

    package init(path: String, directory: Bool = false, bookmark: ReadingBookmark? = nil) {
        kind = directory ? "directory" : "file"
        self.path = path
        self.bookmark = bookmark
    }

    package var isDirectory: Bool { kind == "directory" }
    package var url: URL { URL(fileURLWithPath: path) }
    package var title: String {
        let name = url.lastPathComponent
        let title = name.isEmpty ? path : name
        guard let bookmark else { return title }
        return "\(title) · \(bookmark.label)"
    }

    package var isValid: Bool {
        path.hasPrefix("/") && !path.contains("\0") && (isDirectory || (kind == "file" && DocumentData.kind(of: url) != "other"))
    }
}

package struct PDFPosition: Codable, Hashable {
    package var page: Int
    package var mode: String
    package var zoom: String

    package init(page: Int, mode: String, zoom: String) {
        self.page = page
        self.mode = mode
        self.zoom = zoom
    }
}

package struct ReadingPosition: Codable, Hashable {
    package var fraction: Double?
    package var scrollTop: Double
    package var pdf: PDFPosition?

    package init(scrollTop: Double = 0, pdf: PDFPosition? = nil) {
        self.scrollTop = scrollTop
        self.pdf = pdf
    }
}

package struct ReadingTab: Codable, Identifiable {
    package var id: UUID
    package var item: LibraryItem?
    package var root: String?
    package var fraction: Double?
    package var scrollTop: Double
    package var pdf: PDFPosition?

    package init(
        id: UUID = UUID(),
        item: LibraryItem? = nil,
        root: String? = nil,
        scrollTop: Double = 0,
        pdf: PDFPosition? = nil
    ) {
        self.id = id
        self.item = item
        self.root = root
        self.scrollTop = scrollTop
        self.pdf = pdf
    }

    package var position: ReadingPosition {
        var value = ReadingPosition(scrollTop: scrollTop, pdf: pdf)
        value.fraction = fraction
        return value
    }
}

package struct ReaderPreferences: Codable, Equatable {
    package var font = "theme"
    package static let fontSizeRange = 8.0...28.0
    package var fontSize: Double = 18
    package var lineHeight: Double = 1.78
    package var readingWidth = "fixed"
    package var paper: String?
    package var columnWidth: Double?
    package var paragraphSpacing: Double?
    package var readingScheme: String?
    package var readingCSS: String?
    package var restoreSession = true
    package var openMarkdownInEditMode: Bool?
    package var autoRefreshText: Bool?
    package var appearance = "system"
    package var reduceTransparency = false

    package init() {}

    package mutating func normalize() {
        if !font.hasPrefix("installed:") && !["theme", "system", "serif"].contains(font) { font = "theme" }
        let range = Self.fontSizeRange
        fontSize = fontSize.isFinite ? min(max(fontSize.rounded(), range.lowerBound), range.upperBound) : 18
        lineHeight = lineHeight.isFinite ? min(max(lineHeight, 1.4), 2.4) : 1.78
        if let paper, !["classic", "white", "paper", "graphite", "midnight"].contains(paper) { self.paper = nil }
        if let columnWidth { self.columnWidth = min(1240, max(480, columnWidth)) }
        if let paragraphSpacing { self.paragraphSpacing = min(2, max(0.2, paragraphSpacing)) }
        if readingWidth != "full" { readingWidth = "fixed" }
        if !["light", "dark"].contains(appearance) { appearance = "system" }
    }
}

package enum DocumentSort: String, CaseIterable, Codable {
    case modified, name, kind
}

package struct ReadingRecord: Codable, Hashable {
    package var position = ReadingPosition()
    package var fraction: Double = 0
    package var chapter: String?
    package var seconds: TimeInterval = 0
    package var lastRead = Date()
    package init() {}
}

package struct LibraryDocument: Hashable {
    package var record: ReadingRecord?
    package let item: LibraryItem
    package var modified: Date?

    package let byteCount: Int?

    package init(item: LibraryItem, modified: Date? = nil, byteCount: Int? = nil) {
        self.byteCount = byteCount
        self.item = item
        self.modified = modified
    }

    package var kind: String { item.isDirectory ? "folder" : DocumentData.kind(of: item.url) }
    package var directoryName: String { item.url.deletingLastPathComponent().lastPathComponent }
    package var shortType: String { item.isDirectory ? String(localized: "Folder") : item.url.pathExtension.uppercased() }
}
