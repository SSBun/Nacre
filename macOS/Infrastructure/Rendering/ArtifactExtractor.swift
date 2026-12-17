import Foundation
import NacreDomain
import PDFKit

package struct ArtifactExtractor: ArtifactExtracting {
    package init() {}

    package func sections(for document: DocumentData) -> [ArtifactSection] {
        let name = document.url.lastPathComponent
        if document.kind == "pdf" {
            guard let pdf = PDFDocument(data: document.contents) else { return [] }
            return (0..<pdf.pageCount).map { index in
                ArtifactSection(title: String(localized: "Page \(index + 1)"), text: pdf.page(at: index)?.string ?? "",
                                heading: nil, page: index)
            }
        }
        guard var text = document.text else { return [] }
        switch document.kind {
        case "image": return []
        case "markdown": return markdown(text, name: name)
        case "html":
            for pattern in [#"(?s)<!--.*?(?:-->|$)"#,
                            #"(?is)<(script|style)\b[^>]*>.*?(?:</\1\s*>|$)"#,
                            #"<[^>]+>"#] {
                text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
            }
            for (key, value) in [("nbsp", " "), ("lt", "<"), ("gt", ">"), ("quot", "\""),
                                 ("#39", "'"), ("apos", "'")] {
                text = text.replacingOccurrences(of: "&\(key);", with: value)
            }
            text = text.replacing(#/&#([xX][0-9a-fA-F]+|[0-9]+);/#) { match in
                let digits = match.1
                let hex = digits.first == "x" || digits.first == "X"
                guard let code = UInt32(digits.dropFirst(hex ? 1 : 0), radix: hex ? 16 : 10),
                      let scalar = Unicode.Scalar(code), code != 0 else { return "\u{FFFD}" }
                return String(scalar)
            }
            text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: "&amp;", with: "&")
        default: break
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [ArtifactSection(title: name, text: text, heading: nil, page: nil)]
    }

    private func markdown(_ text: String, name: String) -> [ArtifactSection] {
        var result = [ArtifactSection]()
        var title = name, lines = [Substring]()
        var heading: Int?, fence: Substring?
        func flush() {
            let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                result.append(ArtifactSection(title: title, text: body, heading: heading, page: nil))
            }
            lines.removeAll(keepingCapacity: true)
        }
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if let run = line.wholeMatch(of: #/[ ]{0,3}(`{3,}|~{3,})(.*)/#) {
                if let open = fence {
                    if run.1.hasPrefix(open), run.2.allSatisfy({ $0 == " " || $0 == "\t" }) {
                        fence = nil
                    }
                } else if run.1.first == "~" || !run.2.contains("`") {
                    fence = run.1
                }
            } else if fence == nil, let match = line.wholeMatch(of: #/[ ]{0,3}#{1,6}([ \t].*)?/#) {
                flush()
                heading = (heading ?? -1) + 1
                title = String(match.1 ?? "").replacingOccurrences(of: #"[ \t]+#+[ \t]*$"#,
                    with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            }
            lines.append(line)
        }
        flush()
        return result
    }
}
