import Foundation
import NacreDomain

/// Owns tab identity, per-tab positions and the traversal order of one window.
@MainActor
package final class TabController {
    package private(set) var items: [ReadingTab] = []
    package private(set) var activeID: UUID?
    package private(set) var history = ReadingHistory()

    var currentIndex: Int? { items.firstIndex { $0.id == activeID } }
    package var current: ReadingTab? { currentIndex.map { items[$0] } }

    func restore(_ saved: [ReadingTab], activeIndex: Int?) -> ReadingTab? {
        items = saved
        guard let activeIndex, items.indices.contains(activeIndex) else { return nil }
        let tab = items[activeIndex]
        activeID = tab.id
        if tab.item?.isDirectory == false {
            history = ReadingHistory()
            history.visit(tab.id)
        }
        return tab
    }

    package func mergeMigratedTabs(_ saved: [ReadingTab]) {
        items = saved
    }

    package func include(_ item: LibraryItem, position: ReadingPosition = .init()) {
        if !items.contains(where: { $0.item == item }) {
            var tab = ReadingTab(item: item, scrollTop: position.scrollTop, pdf: position.pdf)
            tab.fraction = position.fraction
            items.append(tab)
        }
    }

    func apply(_ change: LibraryRelocation) {
        for tab in items {
            if let item = tab.item, change.item(item) == nil { close(tab.id) }
        }
        for index in items.indices {
            items[index].item = items[index].item.flatMap(change.item)
            items[index].root = items[index].root.flatMap(change.path)
        }
    }

    func newTab() {
        let tab = ReadingTab()
        items.append(tab)
        activeID = tab.id
    }

    func open(_ item: LibraryItem, root: String?, newTab: Bool, fromLibrary: Bool, position: ReadingPosition = .init()) -> ReadingTab? {
        if fromLibrary { history = ReadingHistory() }
        if !newTab, let existing = items.first(where: { $0.item == item }) {
            return visit(existing)
        }
        if let index = currentIndex, items[index].item == nil {
            items[index].item = item
            items[index].root = root
            items[index].fraction = position.fraction
            items[index].scrollTop = position.scrollTop
            items[index].pdf = position.pdf
            return visit(items[index])
        }
        var tab = ReadingTab(item: item, root: root, scrollTop: position.scrollTop, pdf: position.pdf)
        tab.fraction = position.fraction
        items.append(tab)
        return visit(tab)
    }

    /// Returns a tab only when its content needs to be mounted.
    func visit(_ tab: ReadingTab) -> ReadingTab? {
        if tab.item == nil { activeID = tab.id; return tab }
        if history.current != tab.id { history.visit(tab.id) }
        else if activeID == tab.id { return nil }
        activeID = tab.id
        return tab
    }

    func returnToLibrary() { history.returnToLibrary() }

    func goBack() -> ReadingTab? { select(history.goBack()) }
    func goForward() -> ReadingTab? { select(history.goForward()) }

    private func select(_ id: UUID?) -> ReadingTab? {
        guard let id, let tab = items.first(where: { $0.id == id }) else { return nil }
        activeID = id
        return tab
    }

    func updatePosition(_ position: ReadingPosition) -> Bool {
        guard let index = currentIndex, items[index].position != position else { return false }
        items[index].scrollTop = position.scrollTop
        items[index].fraction = position.fraction
        items[index].pdf = position.pdf
        return true
    }

    package func isLastReference(to path: String, excluding id: UUID) -> Bool {
        !items.contains { $0.id != id && $0.item?.path == path }
    }

    /// Selects the nearest remaining tab only if the user closed the active tab.
    func close(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        history.remove(id)
        guard activeID == id else { return }
        activeID = nil
        guard !items.isEmpty else { return }
        let remaining = items[min(index, items.count - 1)]
        if remaining.item?.isDirectory == false { _ = visit(remaining) }
        else { activeID = remaining.id }
    }
}
