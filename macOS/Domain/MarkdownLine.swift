import Foundation

/// The Markdown syntax a source line can render without changing its text.
package struct MarkdownLine: Equatable {
    package enum Style: Equatable {
        case heading(Int)
        case bullet
        case orderedList
        case quote
    }

    package let range: NSRange
    package let style: Style
    package let marker: NSRange
    package let closingMarker: NSRange?

    private static let heading = try! NSRegularExpression(pattern: #"^ {0,3}(#{1,6})(?:[ \t]+|$)"#)
    private static let headingEnd = try! NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#)
    private static let list = try! NSRegularExpression(pattern: #"^ {0,3}([-+*]|[0-9]{1,9}[.)])[ \t]+"#)
    private static let quote = try! NSRegularExpression(pattern: #"^ {0,3}>[ \t]?"#)
    private static let fence = try! NSRegularExpression(pattern: #"^ {0,3}(`{3,}|~{3,})(.*)$"#)
    private static let frontMatter = try! NSRegularExpression(
        pattern: #"\A---[ \t]*\r?\n[\s\S]*?^(?:---|\.\.\.)[ \t]*(?:\r?\n|\z)"#, options: .anchorsMatchLines
    )

    /// Finds decorations in UTF-16 coordinates, leaving opaque Markdown blocks as source.
    package static func scan(_ source: String) -> [Self] {
        let text = source as NSString
        let extent = NSRange(location: 0, length: text.length)
        var offset = frontMatter.firstMatch(in: source, range: extent)?.range.upperBound ?? 0
        var openingFence: String?
        var inMath = false
        var lines: [Self] = []

        while offset < text.length {
            var end = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: offset, length: 0))
            let range = NSRange(location: offset, length: end - offset)
            let contentsRange = NSRange(location: offset, length: contentsEnd - offset)
            let line = text.substring(with: contentsRange)
            offset = end

            func match(_ pattern: NSRegularExpression) -> NSTextCheckingResult? {
                pattern.firstMatch(in: line, range: NSRange(location: 0, length: contentsRange.length))
            }

            if !inMath, let delimiter = match(fence) {
                let prefix = (line as NSString).substring(with: delimiter.range(at: 1))
                let tail = (line as NSString).substring(with: delimiter.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if let opening = openingFence {
                    if prefix.first == opening.first, prefix.count >= opening.count, tail.isEmpty { openingFence = nil }
                } else if prefix.first == "~" || !tail.contains("`") {
                    openingFence = prefix
                }
                continue
            }
            guard openingFence == nil else { continue }
            if line.trimmingCharacters(in: .whitespaces) == "$$" { inMath.toggle(); continue }
            guard !inMath else { continue }

            let start = range.location
            if let syntax = match(heading) {
                let closing = match(headingEnd)?.range
                let suffix = closing.flatMap { $0.location >= syntax.range.upperBound ? NSRange(location: start + $0.location, length: $0.length) : nil }
                lines.append(Self(range: range, style: .heading(syntax.range(at: 1).length),
                                  marker: NSRange(location: start, length: syntax.range.length), closingMarker: suffix))
            } else if let syntax = match(list) {
                let marker = syntax.range(at: 1)
                lines.append(Self(range: range, style: marker.length == 1 ? .bullet : .orderedList,
                                  marker: NSRange(location: start + marker.location, length: marker.length), closingMarker: nil))
            } else if let syntax = match(quote) {
                lines.append(Self(range: range, style: .quote,
                                  marker: NSRange(location: start, length: syntax.range.length), closingMarker: nil))
            }
        }
        return lines
    }
}
