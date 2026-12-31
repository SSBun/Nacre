import AppKit
import NacreDomain
import NacreApplication

struct ArtifactFilters: Codable, Equatable {
    var format: String?
    var source: String?
    var days: Int?
    var reading: Int?

    func accepts(_ doc: LibraryDocument, now: Date) -> Bool {
        if let format, doc.kind != format { return false }
        if let source, !LibraryQuery.isInside(doc.item.path, source) { return false }
        if let days, (doc.modified ?? .distantPast) < now.addingTimeInterval(-Double(days) * 86400) { return false }
        let state = doc.record.map { $0.fraction >= 1 ? 2 : 1 } ?? 0
        return reading == nil || state == reading
    }

    var labels: [String] {
        var result: [String] = []
        if let format { result.append(format.uppercased()) }
        if let source { result.append(source) }
        if let days { result.append(days == 7 ? String(localized: "Last 7 Days") : String(localized: "Last 30 Days")) }
        if let reading, Self.states.indices.contains(reading) { result.append(Self.states[reading]) }
        return result
    }

    static var states: [String] { [String(localized: "Unread"), String(localized: "In Progress"), String(localized: "Read")] }
}

private struct SavedSearch: Codable, Equatable {
    let query: String
    let filters: ArtifactFilters
    let category: Int?
    var title: String {
        let names = [String(localized: "Home"), String(localized: "Inbox"), String(localized: "Updated")]
        let scope = category.flatMap { names.indices.contains($0) ? names[$0] : nil }
        return ([scope ?? "", query] + filters.labels).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

@MainActor
private final class FilterAction: NSMenuItem {
    let perform: () -> Void
    init(_ label: String, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: label, action: #selector(invoke), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func invoke() { perform() }
}

extension ArtifactPanel {
    private var collections: [SavedSearch] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "NacreSmartSearches") else { return [] }
            return (try? JSONDecoder().decode([SavedSearch].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: "NacreSmartSearches") }
        }
    }

    func updateFilterIcon() {
        let active = filters != ArtifactFilters()
        let name = active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
        filterButton.image = NSImage(systemSymbolName: name, accessibilityDescription: String(localized: "Filters"))
        filterButton.contentTintColor = active ? .controlAccentColor : nil
        filterButton.toolTip = ([String(localized: "Filters")] + filters.labels).joined(separator: " · ")
    }

    @objc func chooseFilter() {
        let menu = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let child = NSMenu(title: title)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
            return child
        }
        func options<T: Equatable>(_ title: String, _ key: WritableKeyPath<ArtifactFilters, T?>, _ choices: [(String,T)]) {
            let group = submenu(title)
            func add(_ label: String, _ value: T?) {
                let option = FilterAction(label) { [weak self] in
                    guard let self else { return }
                    filters[keyPath: key] = value
                    updateFilterIcon()
                    onQuery?(tabs.selectedSegment, search.stringValue)
                }
                option.state = filters[keyPath: key] == value ? .on : .off
                group.addItem(option)
            }
            add(String(localized: "Any"), nil)
            for (label, value) in choices { add(label, value) }
        }
        options(String(localized: "Format"), \.format, ["markdown", "pdf", "html", "json"].map { ($0.uppercased(), $0) })
        options(String(localized: "Source"), \.source, roots.map { ($0, $0) })
        options(String(localized: "Modified"), \.days, [(String(localized: "Last 7 Days"), 7), (String(localized: "Last 30 Days"), 30)])
        options(String(localized: "Reading"), \.reading, ArtifactFilters.states.enumerated().map { ($0.element, $0.offset) })
        menu.addItem(FilterAction(String(localized: "Clear Filters")) { [weak self] in
            guard let self else { return }
            filters = ArtifactFilters()
            updateFilterIcon()
            onQuery?(tabs.selectedSegment, search.stringValue)
        })
        menu.addItem(.separator())
        let text = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = SavedSearch(query: text, filters: filters, category: text.isEmpty ? tabs.selectedSegment : nil)
        let saved = collections
        if (!text.isEmpty || (filters != ArtifactFilters() && tabs.selectedSegment != 3)), !saved.contains(current) {
            menu.addItem(FilterAction(String(localized: "Save Search")) { [weak self] in self?.collections.append(current) })
        }
        if !saved.isEmpty {
            let apply = submenu(String(localized: "Smart Collections"))
            let remove = submenu(String(localized: "Remove Saved Search"))
            for entry in saved {
                apply.addItem(FilterAction(entry.title) { [weak self] in
                    guard let self else { return }
                    let scope = entry.category ?? 0
                    guard (0...2).contains(scope) else { return }
                    applyCategory(scope)
                    filters = entry.filters
                    updateFilterIcon()
                    search.stringValue = entry.query
                    onQuery?(tabs.selectedSegment, entry.query)
                })
                remove.addItem(FilterAction(entry.title) { [weak self] in self?.collections.removeAll { $0 == entry } })
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: filterButton.bounds.height), in: filterButton)
    }
}
