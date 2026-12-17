import Foundation

/// The file identity and bytes captured when a Markdown draft was opened or saved.
package struct MarkdownFile: Sendable {
    package let document: DocumentData
    package let source: String
    package let device: dev_t
    package let inode: ino_t

    package init(document: DocumentData, source: String, device: dev_t, inode: ino_t) {
        self.document = document
        self.source = source
        self.device = device
        self.inode = inode
    }

    package var path: String { document.url.path }

    /// Encodes the draft and retains the source file's UTF-8 byte order mark.
    package func contents(with source: String) -> Data {
        let byteOrderMark: [UInt8] = [0xef, 0xbb, 0xbf]
        var data = document.contents.starts(with: byteOrderMark) ? Data(byteOrderMark) : Data()
        data.append(contentsOf: source.utf8)
        return data
    }

    /// Supplies the draft to the existing reader without writing it to disk.
    package func preview(of source: String) -> DocumentData {
        DocumentData(url: document.url, kind: document.kind, revision: document.revision, contents: contents(with: source))
    }
}
