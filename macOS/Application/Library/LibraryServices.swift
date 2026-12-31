import Foundation
import UniformTypeIdentifiers
import NacreDomain

/// The shared collection and preferences used by the library and settings.
@MainActor
package protocol LibraryRepository: ReadingStore {
    var state: LibraryState { get }
    var roots: [String] { get }
    func update(_ change: (inout LibraryState) -> Void)
    func saveRoots(_ paths: [String])
    func addRoot(_ path: String)
    func removeRoot(_ path: String)
    func migrate(_ legacy: LegacyLibrary)
    func toggleFavorite(_ item: LibraryItem)
}

package struct LibraryChanges: Sendable {
    package var structuralPaths = Set<String>()
    package var documents = Set<String>()
    package var rescan = false
    package init() {}

    package mutating func merge(_ other: Self) {
        structuralPaths.formUnion(other.structuralPaths)
        documents.formUnion(other.documents)
        rescan = rescan || other.rescan
    }
}

package protocol DirectoryScanning: Sendable {
    func sidebarEntries(in path: String, showHidden: Bool) async throws -> [WorkspaceEntry]
    func workspaceDirectory(_ path: String, query: String, showAll: Bool, recursive: Bool, limit: Int) async throws -> WorkspaceListing
}

package protocol DocumentPreviewProviding: Sendable {
    func previewText(_ path: String) async throws -> String
}

/// File permissions and metadata used by native panels and document actions.
package protocol LibraryFileAccess: DocumentReading, MarkdownStorage, DirectoryScanning, DocumentPreviewProviding {
    static var types: [UTType] { get }
    func imageAccess(source: String, path: String) async throws -> (folder: String?, allowed: Bool)
    func allowImageFolder(_ folder: String, source: String, path: String) async throws
    func readImage(source: String, path: String) async throws -> DocumentData
    func accessRequest(_ path: String) async throws -> (url: URL, directory: Bool)?
    func authorize(_ path: String) async throws -> (url: URL, directory: Bool)
    func select(_ path: String, onlyIfCanonical: Bool, expectedDirectory: Bool?) async throws -> [String: String]
    func track(_ paths: Set<String>, previous: [String: Data]) async -> TrackedLibraryItems
    func changes(in roots: [String]) async -> AsyncStream<LibraryChanges>
    func mutationIdentity(_ request: LibraryFileRequest) async throws -> String
    func perform(_ request: LibraryFileRequest, matching identity: String) async throws -> String?
    func previewRevision(_ path: String) async throws -> String
    func fileInfo(for path: String) async throws -> DocumentFileInfo
    func link(source: String, target: String) async throws -> (url: URL, directory: Bool, authorized: Bool)
}
