import Foundation

/// Extracts a single preview from a bounded Markdown prefix without parsing the entire document.
package enum MarkdownSummary {
    package static func extract(from prefix: String) -> String {
        let text = prefix.hasPrefix("\u{FEFF}") ? String(prefix.dropFirst()) : prefix
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var body = lines[...]
        if body.first?.trimmingCharacters(in: .whitespaces) == "---" {
            body = body.dropFirst()
            let fields = body.prefix { !["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }
            if let summary = description(in: fields), !summary.isEmpty { return summary }
            // A truncated header must not expose metadata as prose.
            body = body.dropFirst(fields.count + 1)
        }

        var fence: Substring?
        var inComment = false
        var paragraph: [String] = []
        for index in body.indices {
            let raw = body[index]
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let opening = fence {
                if line.hasPrefix(opening), line.allSatisfy({ $0 == opening.first }) { fence = nil }
                continue
            }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if !paragraph.isEmpty { break }
                fence = line.prefix { $0 == line.first }
                continue
            }
            if inComment || line.hasPrefix("<!--") {
                if !paragraph.isEmpty { break }
                inComment = !line.contains("-->")
                continue
            }
            let next = body.index(after: index)
            let underline = next < body.endIndex ? body[next].trimmingCharacters(in: .whitespaces) : ""
            let setext = !underline.isEmpty && (underline.allSatisfy { $0 == "=" } || underline.allSatisfy { $0 == "-" })
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("![") ||
                line.hasPrefix("|") || raw.hasPrefix("    ") || raw.hasPrefix("\t") || setext ||
                line.range(of: #"^(?:[-=*_]{3,}|(?:allowed-tools|tools|name|model|agent|tags|title):.*)$"#, options: .regularExpression) != nil {
                if !paragraph.isEmpty { break }
                continue
            }
            let prose = line.trimmingCharacters(in: CharacterSet(charactersIn: ">*- `\t"))
            if !prose.isEmpty { paragraph.append(prose) }
        }
        return paragraph.joined(separator: " ")
    }

    private static func description(in fields: ArraySlice<Substring>) -> String? {
        guard let index = fields.firstIndex(where: { $0.hasPrefix("description:") }) else { return nil }
        let value = fields[index].dropFirst("description:".count).trimmingCharacters(in: .whitespaces)
        if [">", "|", ">-", "|-", ">+", "|+", ""].contains(value) {
            return fields.dropFirst(index - fields.startIndex + 1)
                .prefix { $0.isEmpty || $0.first?.isWhitespace == true }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        if value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" {
            return String(value.dropFirst().dropLast())
        }
        guard !value.hasPrefix("#"), !["null", "~", "[]", "{}"].contains(value) else { return nil }
        return value.components(separatedBy: " #").first
    }
}
