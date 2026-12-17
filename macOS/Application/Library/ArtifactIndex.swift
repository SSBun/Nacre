import Foundation
import NacreDomain

/// Revalidate cached text through the same permission checks used by the reader.
package actor ArtifactIndex {
    private let files: any DocumentReading
    private let extractor: any ArtifactExtracting
    private let store: any ArtifactStoring

    package init(files: any DocumentReading, extractor: any ArtifactExtracting, store: any ArtifactStoring) {
        self.files = files
        self.extractor = extractor
        self.store = store
    }

    package func refresh(_ paths: [String]) async throws -> Set<String> {
        let cached = try await store.cached()
        var available = Set<String>()
        for path in paths {
            try Task.checkCancellation()
            let document: DocumentData?
            do { document = try await files.read(path, revision: cached[path]) }
            catch { continue }
            if let document {
                let sections = extractor.sections(for: document)
                try Task.checkCancellation()
                try await store.put(path: path, stamp: document.revision, sections: sections)
            }
            available.insert(path)
        }
        try Task.checkCancellation()
        try await store.prune(keeping: available)
        return available
    }
}
