import AppKit
import XCTest
import NacreDomain
@testable import NacrePresentation

final class MarkdownEditorTests: XCTestCase {
    @MainActor
    func testReplacingAndDeletingSelectionUsesRawSource() async throws {
        _ = NSApplication.shared
        let original = "# Title\n\n- Item\n> Quote\n"
        let editor = MarkdownEditor(source: original)
        let scroll = try XCTUnwrap(editor.view as? NSScrollView)
        let text = try XCTUnwrap(scroll.documentView as? NSTextView)

        text.selectAll(nil)
        XCTAssertEqual(text.selectedRange(), NSRange(location: 0, length: original.utf16.count))
        let replacement = "## 修订\n\n| A | B |\n\nFormula $y^3$.\n```mermaid\ngraph LR\n  A --> B\n```\n"
        text.insertText(replacement, replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.source, replacement)

        text.selectAll(nil)
        text.deleteBackward(nil)
        XCTAssertTrue(editor.source.isEmpty)
    }
}
