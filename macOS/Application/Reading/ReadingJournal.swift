import Foundation
import NacreDomain

/// Tracks the last successfully rendered document independently of tab lifetime.
@MainActor
package final class ReadingJournal {
    private let store: any LibraryRepository
    private var current: (path: String, record: ReadingRecord)?
    private var since: TimeInterval?
    private var dirty = false
    private var lastWrite: TimeInterval = 0
    package var didSave: ((String, ReadingRecord) -> Void)?

    package init(store: any LibraryRepository) { self.store = store }

    package func begin(_ path: String, position: ReadingPosition, active: Bool) {
        end()
        var record = store.state.records?[path] ?? ReadingRecord()
        record.position = position
        record.lastRead = Date()
        current = (path, record)
        dirty = true
        since = active ? ProcessInfo.processInfo.systemUptime : nil
    }

    package func update(position: ReadingPosition) {
        guard current != nil else { return }
        current?.record.position = position
        dirty = true
    }

    package func update(_ progress: ChapterProgress?, outline: [DocumentHeading]) {
        guard let progress, var entry = current else { return }
        entry.record.fraction = progress.scrollable ? max(0, min(1, progress.fraction)) : 1
        if let page = entry.record.position.pdf?.page {
            entry.record.chapter = String(localized: "Page \(page)")
        } else {
            entry.record.chapter = outline.indices.contains(progress.current) ? String(outline[progress.current].title.prefix(240)) : nil
        }
        current = entry
        dirty = true
    }

    package func tick(active: Bool) {
        guard current != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let since, now > since, now - since < 10 {
            current?.record.seconds += now - since
            dirty = true
        }
        since = active ? now : nil
        guard dirty, !active || now - lastWrite >= 4, let entry = current else { return }
        lastWrite = now
        dirty = false
        store.update { state in
            if state.records == nil { state.records = [:] }
            state.records?[entry.path] = entry.record
        }
        didSave?(entry.path, entry.record)
    }

    package func end() {
        tick(active: false)
        current = nil
    }
}
