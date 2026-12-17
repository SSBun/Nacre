import Foundation
import SQLite3
import NacreDomain

package actor ArtifactStore: ArtifactStoring {
    private final class Connection {
        let db: OpaquePointer

        init(_ url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                   withIntermediateDirectories: true)
            var handle: OpaquePointer?
            guard sqlite3_open(url.path, &handle) == SQLITE_OK, let handle else {
                sqlite3_close(handle)
                throw CocoaError(.fileWriteUnknown)
            }
            db = handle
            sqlite3_busy_timeout(db, 5000)
        }

        deinit { sqlite3_close(db) }

        func run(_ sql: String, _ args: [String] = [],
                 row: (OpaquePointer) throws -> Bool = { _ in true }) throws {
            func error() -> NSError {
                NSError(domain: "SQLite", code: Int(sqlite3_errcode(db)), userInfo: [
                    NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))
                ])
            }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else { throw error() }
            defer { sqlite3_finalize(statement) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (i, value) in args.enumerated() {
                guard sqlite3_bind_text(statement, Int32(i + 1), value, -1, transient) == SQLITE_OK
                else { throw error() }
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW: if try !row(statement) { return }
                case SQLITE_DONE: return
                default: throw error()
                }
            }
        }
    }

    private let url: URL
    private var connection: Connection?

    package init(url: URL) { self.url = url }

    private func open() throws -> Connection {
        if let connection { return connection }
        let c = try Connection(url)
        try c.run("""
            CREATE TABLE IF NOT EXISTS artifacts(
                path TEXT PRIMARY KEY, id TEXT NOT NULL, stamp TEXT NOT NULL, sections TEXT NOT NULL)
            """)
        connection = c
        return c
    }

    private func text(_ s: OpaquePointer, _ index: Int32) -> String {
        String(cString: sqlite3_column_text(s, index))
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    private func sections(_ s: OpaquePointer) throws -> [ArtifactSection] {
        try JSONDecoder().decode([ArtifactSection].self, from: Data(text(s, 0).utf8))
    }

    package func cached() throws -> [String: String] {
        var result = [String: String]()
        try open().run("SELECT path, stamp FROM artifacts") { s in
            result[text(s, 0)] = text(s, 1)
            return true
        }
        return result
    }

    // Each mutation is a single SQLite transaction, including all sections.
    package func put(path: String, stamp: String, sections: [ArtifactSection]) throws {
        try open().run("""
            INSERT INTO artifacts(path,id,stamp,sections) VALUES(?,?,?,?)
            ON CONFLICT(path) DO UPDATE SET stamp=excluded.stamp, sections=excluded.sections
            """, [path, UUID().uuidString, stamp, encode(sections)])
    }

    package func prune(keeping: Set<String>) throws {
        try open().run("DELETE FROM artifacts WHERE path NOT IN (SELECT value FROM json_each(?))",
                       [encode(keeping)])
    }

    package func overview(_ path: String) throws -> [ArtifactSection] {
        var result = [ArtifactSection]()
        try open().run("SELECT sections FROM artifacts WHERE path=?", [path]) { s in
            result = try sections(s)
            return false
        }
        return result
    }

    package func search(_ query: String, limit: Int) throws -> [ArtifactHit] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard limit > 0, !terms.isEmpty else { return [] }
        var hits = [ArtifactHit]()
        let probe = terms.first { $0.unicodeScalars.allSatisfy { $0.isASCII || (0x4E00...0x9FFF).contains($0.value) } } ?? ""
        try open().run("""
            SELECT sections,path,id FROM artifacts
            WHERE instr(lower(path), ?) OR EXISTS (
                SELECT 1 FROM json_each(sections) AS part
                WHERE instr(lower(json_extract(part.value, '$.text')), ?)
                   OR instr(lower(json_extract(part.value, '$.title')), ?))
            ORDER BY path
            """, [probe, probe, probe]) { s in
            try Task.checkCancellation()
            let path = text(s, 1)
            let name = (path as NSString).lastPathComponent.lowercased()
            let remaining = terms.filter { !name.contains($0) }
            for section in try sections(s) {
                let body = (section.title + "\n" + section.text).lowercased()
                guard remaining.allSatisfy({ body.contains($0) }) else { continue }
                hits.append(ArtifactHit(id: text(s, 2), path: path, section: section))
                if hits.count == limit { return false }
                if remaining.isEmpty { break }
            }
            return true
        }
        return hits
    }
}
