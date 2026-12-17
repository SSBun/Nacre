import Foundation
import XCTest
@testable import NacreDomain

final class MarkdownLineTests: XCTestCase {
    func testStylesHeadingsListsAndQuotes() {
        let source = "# Title\n\n- first\n2. second\n> quoted\nPlain text\n"
        let lines = MarkdownLine.scan(source)
        XCTAssertEqual(lines.map(\.style), [.heading(1), .bullet, .orderedList, .quote])
        XCTAssertEqual(lines.map { (source as NSString).substring(with: $0.marker) }, ["# ", "-", "2.", "> "])
    }

    func testSyntaxRangesUseUTF16AcrossEmojiAndCRLF() throws {
        let source = "✨😀\r\n## 标题 ###\r\n"
        let line = try XCTUnwrap(MarkdownLine.scan(source).first)
        let closingMarker = try XCTUnwrap(line.closingMarker)
        XCTAssertEqual(line.style, .heading(2))
        XCTAssertEqual((source as NSString).substring(with: line.range), "## 标题 ###\r\n")
        XCTAssertEqual((source as NSString).substring(with: line.marker), "## ")
        XCTAssertEqual((source as NSString).substring(with: closingMarker), " ###")
    }

    func testFrontMatterFencedCodeAndMathRemainSource() {
        let source = """
        ---
        # front matter comment
        ---
        ````markdown
        # fenced heading
        ```
        > still in fence
        ````
        $$
        - math source
        $$
        ## Preview
        | A | B |
        |---|---|
        """
        XCTAssertEqual(MarkdownLine.scan(source).map(\.style), [.heading(2)])
    }
}
