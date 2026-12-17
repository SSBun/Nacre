import Foundation
import NacreDomain

package struct LegacyLibrary: Decodable {
    package let favorites: [LibraryItem]?
    package let recents: [LibraryItem]?
    package let tabs: [LegacyTab]?
    package let activeIndex: Int?
    package let preferences: ReaderPreferences?
}

package struct LegacyTab: Decodable {
    package let item: LibraryItem?
    package let root: String?
    package let scrollTop: Double?
    package let pdf: PDFPosition?
}

package struct LibraryState: Codable {
    package var organizationBookmarks: [String: Data]?
    var savedOrganization: LibraryOrganization?
    package var favorites: [LibraryItem] = []
    package var recents: [LibraryItem] = []
    package var records: [String: ReadingRecord]?
    package var tabs: [ReadingTab] = []
    package var activeIndex: Int?
    package var preferences = ReaderPreferences()
    package var migrated = false
    package var gallery = true
    /// Missing in libraries saved before the columns view.
    package var columns: Bool?
    package var showHidden = false
    package var groupByDate = true
    package var sort = DocumentSort.modified
    private var columnSort: DocumentSort?
    private var columnGroups: Bool?

    package var activeSort: DocumentSort {
        get { columns == true ? (columnSort ?? .name) : sort }
        set {
            if columns == true {
                columnSort = newValue
                if newValue != .modified { columnGroups = false }
            } else { sort = newValue }
        }
    }

    package var activeDateGroups: Bool {
        get { columns == true ? (columnGroups ?? false) : groupByDate }
        set {
            if columns == true {
                columnGroups = newValue
                if newValue { columnSort = .modified }
            } else { groupByDate = newValue }
        }
    }

    package init() {}
}
