import Foundation
import NacreApplication

@MainActor
final class LibraryObservation {
    private var roots: [String] = []
    private var observation: Task<Void, Never>?
    private var refresh: Task<Void, Never>?
    private var pending = LibraryChanges()
    var canRefresh: () -> Bool = { true }
    var changed: ((LibraryChanges) -> Void)?

    deinit { observation?.cancel(); refresh?.cancel() }

    func watch(_ paths: [String], files: any LibraryFileAccess) {
        guard roots != paths else { return }
        roots = paths
        observation?.cancel()
        guard !paths.isEmpty else {
            refresh?.cancel()
            refresh = nil
            pending = LibraryChanges()
            return
        }
        observation = Task { [weak self] in
            let stream = await files.changes(in: paths)
            for await batch in stream {
                guard !Task.isCancelled else { return }
                self?.enqueue(batch)
            }
        }
    }

    func enqueue(_ batch: LibraryChanges) {
        pending.merge(batch)
        guard refresh == nil else { return }
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                guard canRefresh() else { continue }
                let changes = pending
                pending = LibraryChanges()
                refresh = nil
                changed?(changes)
                return
            }
        }
    }
}
