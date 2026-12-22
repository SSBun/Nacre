import Foundation
import SQLite3
import NacreDomain

package actor ArtifactStore: ArtifactStoring, ReadingSnapshotStoring {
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
        try c.run("""
            CREATE VIRTUAL TABLE IF NOT EXISTS passages USING fts5(
                path UNINDEXED, ordinal UNINDEXED, name, title, body, tokenize='trigram')
            """)
        try c.run("CREATE TABLE IF NOT EXISTS passageRanges(path TEXT PRIMARY KEY, firstID INTEGER, lastID INTEGER)")
        try c.run("""
            CREATE TRIGGER IF NOT EXISTS removePassages AFTER DELETE ON artifacts BEGIN
                DELETE FROM passages WHERE rowid BETWEEN
                    (SELECT firstID FROM passageRanges WHERE path=old.path) AND
                    (SELECT lastID FROM passageRanges WHERE path=old.path);
                DELETE FROM passageRanges WHERE path=old.path;
            END
            """)
        try c.run("CREATE TABLE IF NOT EXISTS readingSnapshots(path TEXT PRIMARY KEY, id TEXT NOT NULL, sections TEXT NOT NULL)")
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

    // Search refreshes can replace or prune passages without advancing a read snapshot.
    package func baseline(path: String, initial: [ArtifactSection]) throws -> (id: String, sections: [ArtifactSection]) {
        let c = try open()
        var saved: (String, [ArtifactSection])?
        func load() throws {
            try c.run("SELECT sections,id FROM readingSnapshots WHERE path=?", [path]) { row in
                saved = (text(row, 1), try sections(row))
                return false
            }
        }
        try load()
        if let saved { return saved }
        try Task.checkCancellation()
        try c.run("INSERT OR IGNORE INTO readingSnapshots(path,id,sections) VALUES(?,?,?)",
                  [path, UUID().uuidString, try encode(initial)])
        try load()
        guard let saved else { throw CocoaError(.fileReadUnknown) }
        return saved
    }

    package func acknowledge(path: String, replacing id: String, sections: [ArtifactSection]) throws -> Bool {
        let c = try open()
        try c.run("UPDATE readingSnapshots SET id=?, sections=? WHERE path=? AND id=?",
                  [UUID().uuidString, try encode(sections), path, id])
        return sqlite3_changes(c.db) == 1
    }

    package func cached() throws -> [String: String] {
        var result = [String: String]()
        // Older caches have no FTS rows. Re-extract once, preserving each artifact ID.
        try open().run("SELECT path, stamp FROM artifacts JOIN passageRanges USING(path)") { s in
            result[text(s, 0)] = text(s, 1)
            return true
        }
        return result
    }

    // Allocate one contiguous row range per document inside the write transaction.
    package func put(path: String, stamp: String, sections: [ArtifactSection]) throws {
        let c = try open()
        let name = (path as NSString).lastPathComponent
        // Keep a filename-only hit for documents without extractable text.
        let indexed = sections.isEmpty
            ? [ArtifactSection(title: name, text: "", heading: nil, page: nil)] : sections
        try c.run("BEGIN IMMEDIATE")
        do {
            try c.run("""
                INSERT INTO artifacts(path,id,stamp,sections) VALUES(?,?,?,?)
                ON CONFLICT(path) DO UPDATE SET stamp=excluded.stamp, sections=excluded.sections
                """, [path, UUID().uuidString, stamp, encode(indexed)])
            try c.run("""
                DELETE FROM passages WHERE rowid BETWEEN
                    (SELECT firstID FROM passageRanges WHERE path=?) AND
                    (SELECT lastID FROM passageRanges WHERE path=?)
                """, [path, path])
            var first: Int64 = 0
            for (ordinal, section) in indexed.enumerated() {
                try Task.checkCancellation()
                try c.run("INSERT INTO passages(path,ordinal,name,title,body) VALUES(?,?,?,?,?)",
                          [path, String(ordinal), name.lowercased(), section.title.lowercased(), section.text.lowercased()])
                if ordinal == 0 { first = sqlite3_last_insert_rowid(c.db) }
            }
            try c.run("INSERT OR REPLACE INTO passageRanges VALUES(?,?,?)",
                      [path, String(first), String(first + Int64(indexed.count) - 1)])
            try c.run("COMMIT")
        } catch {
            try? c.run("ROLLBACK")
            throw error
        }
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

    package func search(_ query: String, paths: Set<String>, limit: Int) throws -> [ArtifactHit] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard limit > 0, !terms.isEmpty, !paths.isEmpty else { return [] }
        // Short terms (notably two-character Chinese words) have no trigrams.
        let expression = terms.filter { $0.unicodeScalars.count >= 3 }.map {
            "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: " AND ")
        let clause = expression.isEmpty ? "" : "AND passages MATCH ?"
        let rank = expression.isEmpty ? "0.0" : "bm25(passages,0,0,10,5,1)"
        let short = terms.filter { $0.unicodeScalars.count < 3 }
        let narrow = short.isEmpty ? "" : """
            AND NOT EXISTS (SELECT 1 FROM json_each(?) t WHERE instr(p.name,t.value)=0
                AND instr(p.title,t.value)=0 AND instr(p.body,t.value)=0)
            """
        var args = [try encode(paths)] + (expression.isEmpty ? [] : [expression])
        if !short.isEmpty { args.append(try encode(short)) }
        args += [try encode(terms), try encode(terms)]
        var hits = [ArtifactHit]()
        let c = try open()
        var lastPath = ""
        var content = [ArtifactSection]()
        var filenames = Set<String>()
        try c.run("""
            SELECT p.path, a.id, p.ordinal, p.name, p.title, p.body, \(rank) AS score
            FROM passages p JOIN artifacts a ON a.path=p.path
            WHERE p.path IN (SELECT value FROM json_each(?)) \(clause) \(narrow)
            ORDER BY (SELECT count(*) FROM json_each(?) t WHERE instr(p.name,t.value)>0) DESC,
                     (SELECT count(*) FROM json_each(?) t WHERE instr(p.title,t.value)>0) DESC,
                     score, p.path, CAST(p.ordinal AS INTEGER)
            """, args) { s in
            try Task.checkCancellation()
            let path = text(s, 0)
            guard !filenames.contains(path) else { return true }
            let name = text(s, 3).lowercased()
            let remaining = terms.filter { !name.contains($0) }
            let body = (text(s, 4) + "\n" + text(s, 5)).lowercased()
            guard remaining.allSatisfy({ body.contains($0) }) else { return true }
            if remaining.isEmpty { filenames.insert(path) }
            if path != lastPath {
                content = try overview(path)
                lastPath = path
            }
            let ordinal = Int(sqlite3_column_int64(s, 2))
            guard content.indices.contains(ordinal) else { return true }
            hits.append(ArtifactHit(id: text(s, 1), path: path, section: content[ordinal]))
            return hits.count < limit
        }
        return hits
    }
}
