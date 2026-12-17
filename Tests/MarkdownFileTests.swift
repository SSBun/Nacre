import Foundation
import XCTest
import NacreDomain
@testable import NacreInfrastructure

final class MarkdownFileTests: XCTestCase {
    func testPreviewAndSavePreserveBOMAndUneditedSource() async throws {
        try await withFile { file, access in
            let source = "# Before\r\n\r\n| A | B |\r\n$$x^2$$\r\n```mermaid\r\ngraph LR\r\n```\r\n"
            let prefix = Data([0xef, 0xbb, 0xbf])
            let original = prefix + Data(source.utf8)
            try original.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
            _ = try await access.select(file.path)
            let baseline = try await access.markdownForEditing(file.path)
            XCTAssertEqual(baseline.source, source)

            let revised = source.replacingOccurrences(of: "Before", with: "修改后")
            let expected = prefix + Data(revised.utf8)
            XCTAssertEqual(baseline.preview(of: revised).contents, expected)
            XCTAssertEqual(try Data(contentsOf: file), original)
            let saved = try await access.saveMarkdown(revised, basedOn: baseline)
            XCTAssertEqual(saved.source, revised)
            XCTAssertEqual(try Data(contentsOf: file), expected)
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640)
            _ = try await access.saveMarkdown("# Next\r\n", basedOn: saved)
            XCTAssertEqual(try Data(contentsOf: file), prefix + Data("# Next\r\n".utf8))
        }
    }

    func testExternalEditWithSameLengthPreservesDiskContents() async throws {
        try await withFile { file, access in
            try Data("# AAA\n".utf8).write(to: file)
            _ = try await access.select(file.path)
            let baseline = try await access.markdownForEditing(file.path)
            let external = Data("# BBB\n".utf8)
            try external.write(to: file)
            do {
                _ = try await access.saveMarkdown("# CCC\n", basedOn: baseline)
                XCTFail("The save should refuse an externally edited file")
            } catch {
                XCTAssertEqual(try Data(contentsOf: file), external)
            }
        }
    }

    func testChecksFileIdentityWhenPathIsReplaced() async throws {
        try await withFile { file, access in
            let original = Data("# Original\n".utf8)
            try original.write(to: file)
            _ = try await access.select(file.path)
            let baseline = try await access.markdownForEditing(file.path)
            let displaced = file.deletingLastPathComponent().appendingPathComponent("displaced.md")
            try FileManager.default.moveItem(at: file, to: displaced)
            try original.write(to: file)
            do {
                _ = try await access.saveMarkdown("# Draft\n", basedOn: baseline)
                XCTFail("The save should refuse a replacement inode even with the same contents")
            } catch {
                XCTAssertEqual(try Data(contentsOf: file), original)
                XCTAssertEqual(try Data(contentsOf: displaced), original)
            }
        }
    }

    func testRejectsReplacementSymlinkInsideReadGrant() async throws {
        try await withFile { file, access in
            let original = Data("# Original\n".utf8)
            try original.write(to: file)
            let folder = file.deletingLastPathComponent()
            _ = try await access.select(folder.path)
            let baseline = try await access.markdownForEditing(file.path)
            let sibling = folder.appendingPathComponent("Sibling.md")
            try FileManager.default.moveItem(at: file, to: sibling)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: sibling)
            do {
                _ = try await access.saveMarkdown("# Draft\n", basedOn: baseline)
                XCTFail("The save should refuse to follow a replaced destination")
            } catch {
                XCTAssertEqual(try Data(contentsOf: sibling), original)
                XCTAssertNoThrow(try FileManager.default.destinationOfSymbolicLink(atPath: file.path))
            }
        }
    }

    func testDoesNotWriteToReadOnlyFile() async throws {
        try await withFile { file, access in
            let original = Data("# Original".utf8)
            try original.write(to: file)
            _ = try await access.select(file.path)
            let baseline = try await access.markdownForEditing(file.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            do {
                _ = try await access.saveMarkdown("# Draft", basedOn: baseline)
                XCTFail("The save should refuse a file the process cannot open for writing")
            } catch {
                XCTAssertEqual(try Data(contentsOf: file), original)
            }
        }
    }

    func testRejectsUnauthorizedMarkdownAndOtherFormats() async throws {
        try await withFile { file, access in
            try Data("# Original".utf8).write(to: file)
            do {
                _ = try await access.markdownForEditing(file.path)
                XCTFail("Editing must respect read grants")
            } catch {
                XCTAssertEqual(try Data(contentsOf: file), Data("# Original".utf8))
            }
            let json = file.deletingLastPathComponent().appendingPathComponent("other.json")
            try Data("{}".utf8).write(to: json)
            _ = try await access.select(json.path)
            do {
                _ = try await access.markdownForEditing(json.path)
                XCTFail("Editing should only open Markdown files")
            } catch {
                XCTAssertEqual(try Data(contentsOf: json), Data("{}".utf8))
            }
        }
    }

    private func withFile(_ check: (URL, FileAccess) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let access = FileAccess(grantsAt: directory.appendingPathComponent("grants.json"))
        try await check(directory.appendingPathComponent("Draft.md"), access)
    }
}
