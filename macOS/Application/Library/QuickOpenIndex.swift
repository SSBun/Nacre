import Foundation
import NacreDomain

package struct QuickOpenIndex {
    package enum Destination {
        case document(LibraryItem)
        case heading(String)
    }

    package struct Match {
        package let title: String
        package let detail: String
        package let destination: Destination
        fileprivate let key: String
    }

    private let files: [Match]
    private let outline: [Match]

    init(documents: [LibraryDocument], state: LibraryState, headings: [DocumentHeading]) {
        var seen = Set<String>()
        let items = state.recents + state.favorites + state.tabs.compactMap(\.item) + documents.map(\.item)
        files = items.compactMap { item in
            guard !item.isDirectory, item.isValid, seen.insert(item.path).inserted else { return nil }
            let detail = (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            return Match(title: item.title, detail: detail, destination: .document(LibraryItem(path: item.path, directory: false)),
                         key: Self.fold(item.path))
        }
        outline = headings.map { heading in
            Match(title: heading.title, detail: "H\(heading.level)", destination: .heading(heading.id), key: Self.fold(heading.title))
        }
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
    }

    package func matches(_ input: String) -> [Match] {
        let query = Self.fold(input).trimmingCharacters(in: .whitespacesAndNewlines)
        let chapters = query.hasPrefix("#")
        let terms = query.dropFirst(chapters ? 1 : 0).split(whereSeparator: \.isWhitespace).map(String.init)
        if chapters { return outline.filter { match in terms.allSatisfy { match.key.contains($0) } } }
        if terms.isEmpty { return files }
        var exact: [Match] = [], prefix: [Match] = [], names: [Match] = [], paths: [Match] = []
        for file in files where terms.allSatisfy({ file.key.contains($0) }) {
            let name = Self.fold(file.title)
            if name == query { exact.append(file) }
            else if name.hasPrefix(query) { prefix.append(file) }
            else if terms.allSatisfy({ name.contains($0) }) { names.append(file) }
            else { paths.append(file) }
        }
        return exact + prefix + names + paths
    }
}
