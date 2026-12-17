import Foundation

/// A window's tab visits. The library precedes the first entry.
package struct ReadingHistory {
    private var visits: [UUID] = []
    private var cursor = -1

    var current: UUID? { visits.indices.contains(cursor) ? visits[cursor] : nil }
    package var canGoBack: Bool { cursor > 0 }
    package var canGoForward: Bool { visits.indices.contains(cursor + 1) }

    mutating func visit(_ id: UUID) {
        visits.removeSubrange((cursor + 1)...)
        visits.append(id)
        cursor = visits.count - 1
    }

    mutating func returnToLibrary() {
        cursor = -1
    }

    mutating func goBack() -> UUID? {
        guard canGoBack else { return nil }
        cursor -= 1
        return current
    }

    mutating func goForward() -> UUID? {
        guard canGoForward else { return nil }
        cursor += 1
        return current
    }

    mutating func remove(_ id: UUID) {
        visits.removeAll { $0 == id }
        cursor = min(cursor, visits.count - 1)
    }
}
