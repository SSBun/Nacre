package struct ArtifactSection: Codable, Sendable {
    package let title: String
    package let text: String
    package let heading: Int?
    package let page: Int?

    package init(title: String, text: String, heading: Int?, page: Int?) {
        self.title = title
        self.text = text
        self.heading = heading
        self.page = page
    }
}

package struct ArtifactHit: Sendable {
    package let id: String
    package let path: String
    package let section: ArtifactSection

    package init(id: String, path: String, section: ArtifactSection) {
        self.id = id
        self.path = path
        self.section = section
    }
}

package protocol ReadingSnapshotStoring: Actor {
    func baseline(path: String, initial: [ArtifactSection]) async throws -> (id: String, sections: [ArtifactSection])
    func acknowledge(path: String, replacing id: String, sections: [ArtifactSection]) async throws -> Bool
}

package protocol ArtifactStoring: Actor {
    func cached() async throws -> [String: String]
    func put(path: String, stamp: String, sections: [ArtifactSection]) async throws
    func prune(keeping: Set<String>) async throws
    func search(_ query: String, paths: Set<String>, limit: Int) async throws -> [ArtifactHit]
    func overview(_ path: String) async throws -> [ArtifactSection]
}

package protocol ArtifactExtracting: Sendable {
    func sections(for document: DocumentData) -> [ArtifactSection]
}
