import Foundation
import NacreDomain

package struct LibraryTag: Codable, Equatable, Identifiable {
    package let id: UUID
    package var name: String
    package var color: Int
    package var paths: Set<String>

    package init(name: String, color: Int, paths: Set<String> = []) {
        self.id = UUID()
        self.name = name
        self.color = color
        self.paths = paths
    }
}

package struct LibraryOrganization: Codable, Equatable {
    private var storedTags: [LibraryTag]?
    package var tags: [LibraryTag] {
        get { storedTags ?? [] }
        set { storedTags = newValue }
    }
    package var pins: [LibraryItem] = []
    package var later: [LibraryItem] = []
    package var collapsed: Set<String> = []
    package var colors: [String: Int] = [:]
    package init() {}
}

extension LibraryState {
    package var organization: LibraryOrganization {
        get { savedOrganization ?? LibraryOrganization() }
        set { savedOrganization = newValue }
    }
}
