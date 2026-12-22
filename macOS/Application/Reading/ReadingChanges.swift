import Foundation
import NacreDomain

package struct ReadingChanges: Sendable {
    package struct Change: Sendable {
        package let before: String
        package let after: String
        package let section: ArtifactSection
        package let removed: Bool

        package func searchText(kind: String) -> String {
            guard let line = after.split(whereSeparator: \.isNewline).first else { return "" }
            if kind == "json" {
                // The JSON viewer breaks containers into rows and prints a space after each colon.
                let prefix = after.commonPrefix(with: before)
                let offset = after.index(after.startIndex, offsetBy: prefix.count)
                let tokens = #/"(?:[^"\\]|\\.)*"|[-+0-9.eE]+|true|false|null|:/#
                var key: Substring?, last: Substring?
                for match in after.matches(of: tokens) {
                    if match.output == ":" { key = last; continue }
                    if match.range.upperBound > offset {
                        if let key, let last, after[last.endIndex..<match.range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines) == ":" {
                            return String("\(key): \(match.output)".prefix(120))
                        }
                        return String(match.output.prefix(120))
                    }
                    last = match.output
                    key = nil
                }
                if let last { return String(last.prefix(120)) }
            }
            let source = String(line).trimmingCharacters(in: .whitespaces)
            if kind == "markdown", let rendered = try? AttributedString(markdown: source) {
                return String(rendered.characters.prefix(120))
            }
            return String(source.prefix(120))
        }
    }

    package let path: String
    package let baselineID: String
    package let current: [ArtifactSection]
    package let changes: [Change]

    package var acknowledged: ReadingChanges {
        ReadingChanges(path: path, baselineID: baselineID, current: current, changes: [])
    }

    private struct Line {
        let text: Substring
        let section: Int
    }

    private static func lines(_ sections: [ArtifactSection]) -> [Line] {
        sections.enumerated().flatMap { index, section in
            section.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map {
                Line(text: $0, section: index)
            }
        }
    }

    // Align unchanged lines across inserted headings and page breaks. Split edits at
    // section boundaries so each destination belongs to the displayed version.
    private static func compare(_ old: [ArtifactSection], _ new: [ArtifactSection]) throws -> [Change] {
        if old.count == new.count, zip(old, new).allSatisfy({ $0.text == $1.text }) { return [] }
        let a = lines(old), b = lines(new)
        var start = 0, endA = a.count, endB = b.count
        while start < min(endA, endB), a[start].text == b[start].text { start += 1 }
        while start < min(endA, endB), a[endA - 1].text == b[endB - 1].text {
            endA -= 1
            endB -= 1
        }
        guard start != endA || start != endB else { return [] }
        try Task.checkCancellation()
        var removed = IndexSet(), added = IndexSet()
        // Bound the worst case of CollectionDifference on unrelated long documents.
        if endA - start + endB - start > 3000 {
            // Keep ordered common lines even when distant edits span thousands of lines.
            var positions = [Substring: [Int]]()
            for index in (start..<endB).reversed() where !b[index].text.isEmpty {
                positions[b[index].text, default: []].append(index)
            }
            var cursor = start
            for index in start..<endA {
                try Task.checkCancellation()
                let key = a[index].text
                if cursor < endB, key == b[cursor].text { cursor += 1; continue }
                while let next = positions[key]?.last, next < cursor { positions[key]?.removeLast() }
                if let match = positions[key]?.popLast(), match - cursor < 100 {
                    added.insert(integersIn: cursor..<match)
                    cursor = match + 1
                } else {
                    removed.insert(index)
                }
            }
            added.insert(integersIn: cursor..<endB)
        } else {
            let diff = b[start..<endB].map(\.text).difference(from: a[start..<endA].map(\.text))
            for edit in diff {
                switch edit {
                case .remove(let offset, _, _): removed.insert(start + offset)
                case .insert(let offset, _, _): added.insert(start + offset)
                }
            }
        }
        var i = start, j = start, result = [Change]()
        func take(_ source: [Line], _ index: inout Int, _ edits: IndexSet) -> String {
            let first = index
            while edits.contains(index), source[index].section == source[first].section { index += 1 }
            return source[first..<index].map(\.text).joined(separator: "\n")
        }
        while i < endA || j < endB {
            try Task.checkCancellation()
            if !removed.contains(i), !added.contains(j) {
                i += 1
                j += 1
                continue
            }
            let x = i, y = j
            let before = take(a, &i, removed), after = take(b, &j, added)
            if before.isEmpty && after.isEmpty { continue }
            let section = y < j ? new[b[y].section] : old[a[x].section]
            result.append(Change(before: before, after: after, section: section, removed: y == j))
        }
        return result
    }

    package static func load(_ document: DocumentData, path: String, extractor: any ArtifactExtracting,
                             store: any ReadingSnapshotStoring) async throws -> ReadingChanges {
        try Task.checkCancellation()
        let current = extractor.sections(for: document)
        if document.kind == "pdf", current.allSatisfy({ $0.text.isEmpty }) { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        let baseline = try await store.baseline(path: path, initial: current)
        return try ReadingChanges(path: path, baselineID: baseline.id, current: current,
                                  changes: compare(baseline.sections, current))
    }
}
