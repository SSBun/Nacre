import SwiftUI

struct ReadingDocument: Identifiable {
    let path: String
    let root: String
    let kind: String

    var id: String { path }
    var title: String { URL(fileURLWithPath: path).lastPathComponent }
    var folder: String { URL(fileURLWithPath: path).deletingLastPathComponent().path }
}

enum ReadingDestination: String {
    case allDocuments
    case recent

    var title: LocalizedStringKey {
        switch self {
        case .allDocuments: return "All Documents"
        case .recent: return "Recent Reading"
        }
    }
}

@MainActor
final class ReadingLibraryModel: ObservableObject {
    @Published private(set) var savedRoots: [String]
    @Published private(set) var documents: [ReadingDocument] = []
    @Published private(set) var notices: [String] = []
    @Published private(set) var loading = false
    @Published var destination: ReadingDestination? {
        didSet { if destination != nil { forwardDestination = nil } }
    }
    @Published var forwardDestination: ReadingDestination?
    @Published var filenameQuery = ""
    @Published var revision = 0
    private var loadedRoots: [String]?
    private var loadedRevision = -1
    private var loadID = UUID()

    init() {
        let data = UserDefaults.standard.data(forKey: "workspaceDirectories") ?? Data()
        let roots = (try? JSONDecoder().decode([String].self, from: data)) ?? []
        var seen: Set<String> = []
        savedRoots = roots.filter { seen.insert($0).inserted }
    }

    func roots(for reader: ReaderBridge) -> [String] {
        var seen: Set<String> = []
        return (savedRoots + reader.tabs.compactMap(\.path)).filter { seen.insert($0).inserted }
    }

    func add(_ root: String) throws {
        guard !savedRoots.contains(root) else { return }
        try save(savedRoots + [root])
    }

    func remove(_ root: String) throws {
        try save(savedRoots.filter { $0 != root })
    }

    private func save(_ roots: [String]) throws {
        let data = try JSONEncoder().encode(roots)
        UserDefaults.standard.set(data, forKey: "workspaceDirectories")
        savedRoots = roots
        revision += 1
    }

    func load(reader: ReaderBridge, roots: [String]) async {
        guard loadedRoots != roots || loadedRevision != revision else { return }
        let request = UUID()
        loadID = request
        let requestedRevision = revision
        loading = true
        notices = []
        var found: [ReadingDocument] = []
        var seen: Set<String> = []
        var warnings: [String] = []
        defer {
            if loadID == request { loading = false }
        }
        for root in roots.sorted(by: { $0.count > $1.count }) {
            do {
                try Task.checkCancellation()
                // Browsing the aggregate never grants or requests extra directory access.
                let result = try await reader.workspaceEntries(
                    root, query: "", showAll: false, requestAccess: false, recursive: true
                )
                guard !Task.isCancelled, loadID == request else { return }
                collect(result.entries, root: root, documents: &found, seen: &seen)
                if let notice = result.notice {
                    warnings.append("\(URL(fileURLWithPath: root).lastPathComponent): \(notice)")
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, loadID == request else { return }
                warnings.append("\(URL(fileURLWithPath: root).lastPathComponent): \(error.localizedDescription)")
            }
            if found.count >= 5_000 {
                warnings.append(String(localized: "Showing the first 5,000 documents. Use folders to browse the rest."))
                break
            }
        }
        guard !Task.isCancelled, loadID == request else { return }
        documents = found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        notices = warnings
        loadedRoots = roots
        loadedRevision = requestedRevision
    }

    private func collect(
        _ entries: [WorkspaceEntry], root: String,
        documents: inout [ReadingDocument], seen: inout Set<String>
    ) {
        for entry in entries {
            guard documents.count < 5_000 else { return }
            if entry.isDirectory {
                collect(entry.children ?? [], root: root, documents: &documents, seen: &seen)
            } else if entry.fileKind != "other", seen.insert(entry.path).inserted {
                documents.append(ReadingDocument(path: entry.path, root: root, kind: entry.fileKind))
            }
        }
    }
}

enum ReadingStyle {
    static let rowHeight: CGFloat = 34
    static let sidebarFont: CGFloat = 13
    static let iconSize: CGFloat = 20
    static let iconGlyphSize: CGFloat = 16
    static let inset: CGFloat = 12
    static let indent: CGFloat = 30
    static let rowRadius: CGFloat = 6
    static let pageRadius: CGFloat = 6
    static var selectionFill: Color { Color(nsColor: .selectedContentBackgroundColor) }
    static var selectionText: Color { Color(nsColor: .alternateSelectedControlTextColor) }

    static func animation(reduced: Bool) -> Animation? {
        reduced ? nil : .easeInOut(duration: 0.2)
    }
}

struct ReadingNavigationStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        ReadingNavigationLabel(label: configuration.label, selected: selected, pressed: configuration.isPressed)
    }
}

private struct ReadingNavigationLabel<Content: View>: View {
    let label: Content
    let selected: Bool
    let pressed: Bool
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        label
            .font(.system(size: ReadingStyle.sidebarFont, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? ReadingStyle.selectionText : Color.primary.opacity(0.85))
            .frame(maxWidth: .infinity, minHeight: ReadingStyle.rowHeight, alignment: .leading)
            .padding(.horizontal, ReadingStyle.inset)
            .background {
                ReadingRowBackground(selected: selected, hovered: hovered, pressed: pressed)
            }
            .contentShape(RoundedRectangle(cornerRadius: ReadingStyle.rowRadius))
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
    }
}
