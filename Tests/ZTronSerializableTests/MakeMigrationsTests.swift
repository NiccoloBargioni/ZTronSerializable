import Foundation
import Testing
import SQLite
import ZTronDataModel
import ZTronMigrations
@testable import ZTronSerializable

/// `ZTronSchema.makeMigrations` on the three kinds of database the app can find: a new one, one written by
/// `ZTronDataModel`'s `DBMS.make()` (at schema version 0, the production dump, and at version 1), and one it already
/// migrated. Every path must end with the same schema, and that schema must be the one `DBMS.make()` creates today.
@Suite struct MakeMigrationsTests {
    private static let allMigrations = ["0001_initial", "0002_schema_version_1_fixes"]


    @Test func declarationsAreValid() throws {
        try ZTronSchema.migrator.validate()
        #expect(ZTronSchema.models.count == 14)
        #expect(ZTronSchema.triggers.count == 15)
    }


    @Test func freshDatabaseGetsTheWholeSchema() throws {
        let db = try Self.inMemoryDatabase()
        #expect(try ZTronSchema.databaseState(of: db) == .fresh)

        let steps = try ZTronSchema.makeMigrations(on: db)

        #expect(steps.map(\.key.name) == Self.allMigrations)
        #expect(steps.allSatisfy { $0.key.app == ZTronSchema.appLabel && !$0.backwards })
        #expect(Set(try SchemaSnapshot.tableNames(of: db)) == Set(ZTronSchema.Tables.allNames))
        #expect(Set(try SchemaSnapshot.triggerNames(of: db)) == Set(ZTronSchema.triggers.map(\.name)))
        #expect(try ZTronSchema.databaseState(of: db) == .migrated)

        // The pragmas are left as they were.
        #expect(db.foreignKeys)
        #expect(db.recursiveTriggers)

        // A second run has nothing to do.
        #expect(try ZTronSchema.makeMigrations(on: db).isEmpty)
    }


    /// The gate of section 11 of `ZTRON_MIGRATIONS_DESIGN.md`: a database created by `0001_initial` and `0002` must
    /// be the one `DBMS.make()` creates, structurally and, for the triggers, textually. Fake-initial only checks
    /// table names, so this is what makes recording `0001_initial` on an existing database sound.
    @Test func freshSchemaMatchesZTronDataModel() throws {
        try ReferenceDBMS.withFreshDatabase { reference in
            let migrated = try Self.inMemoryDatabase()
            try ZTronSchema.makeMigrations(on: migrated)

            Self.expectSameStructure(try SchemaSnapshot.structure(of: reference), try SchemaSnapshot.structure(of: migrated))
            #expect(try SchemaSnapshot.triggerStatements(of: reference) == SchemaSnapshot.triggerStatements(of: migrated))
        }
    }


    @Test func legacyVersion0DatabaseIsRecordedThenFixed() throws {
        try Self.withProductionDump { legacy in
            #expect(try ZTronSchema.databaseState(of: legacy) == .legacy(userVersion: 0))
            let rowsBefore = try SchemaSnapshot.rowCounts(of: legacy)

            let steps = try ZTronSchema.makeMigrations(on: legacy)

            #expect(steps.map(\.key.name) == Self.allMigrations)
            #expect(try ZTronSchema.databaseState(of: legacy) == .migrated)

            // Same schema as a fresh database, and the replaced triggers read the same.
            let fresh = try Self.inMemoryDatabase()
            try ZTronSchema.makeMigrations(on: fresh)
            Self.expectSameStructure(try SchemaSnapshot.structure(of: legacy), try SchemaSnapshot.structure(of: fresh))

            let legacyTriggers = try SchemaSnapshot.triggerStatements(of: legacy)
            let freshTriggers = try SchemaSnapshot.triggerStatements(of: fresh)
            for name in ZTronSchema.triggersReplacedByVersion1 {
                #expect(legacyTriggers[name] == freshTriggers[name], "\(name) differs")
            }

            // The data above the gallery level is untouched, the rest is consistent.
            let rowsAfter = try SchemaSnapshot.rowCounts(of: legacy)
            for table in ["STUDIO", "GAME", "MAP", "TAB", "TOOL"] {
                #expect(rowsAfter[table] == rowsBefore[table], "\(table) lost rows")
                #expect((rowsAfter[table] ?? 0) > 0, "\(table) is empty")
            }
            #expect((rowsAfter["VISUAL_MEDIA"] ?? 0) > 2000)
            #expect(try SchemaSnapshot.foreignKeyViolations(of: legacy) == 0)

            // A second run has nothing to do.
            #expect(try ZTronSchema.makeMigrations(on: legacy).isEmpty)
        }
    }


    /// A device whose database `SchemaMigrator` already brought to version 1, before this method existed.
    @Test func legacyVersion1DatabaseIsLeftAsItIs() throws {
        let db = try Self.inMemoryDatabase()
        try ZTronSchema.makeMigrations(on: db)
        let before = try SchemaSnapshot.structure(of: db)
        let triggersBefore = try SchemaSnapshot.triggerStatements(of: db)

        // Forget the history, keep the schema: what `DBMS.make()` at version 1 leaves behind.
        try db.run("DROP TABLE \"\(ZTronSchema.historyTable)\"")
        db.userVersion = 1
        #expect(try ZTronSchema.databaseState(of: db) == .legacy(userVersion: 1))

        let steps = try ZTronSchema.makeMigrations(on: db)

        #expect(steps.map(\.key.name) == Self.allMigrations)
        Self.expectSameStructure(before, try SchemaSnapshot.structure(of: db))
        #expect(try SchemaSnapshot.triggerStatements(of: db) == triggersBefore)
    }


    /// A device that never ran `DBMS.make()` since a table and some triggers were added: they must be created before
    /// `0001_initial` can be recorded, without `make()`.
    @Test func legacyDatabaseMissingObjectsIsCompletedFirst() throws {
        try Self.withProductionDump { legacy in
            try legacy.run("DROP TABLE \"HAS_SUBMAP\"")
            try legacy.run("DROP TRIGGER \"forbid_empty_extension_for_video\"")   // not among the ones 0002 replaces
            try legacy.run("DROP TRIGGER \"cascade_master_delete_from_image\"")   // among the ones 0002 replaces
            #expect(try ZTronSchema.databaseState(of: legacy) == .legacy(userVersion: 0))

            let steps = try ZTronSchema.makeMigrations(on: legacy)

            #expect(steps.map(\.key.name) == Self.allMigrations)

            let fresh = try Self.inMemoryDatabase()
            try ZTronSchema.makeMigrations(on: fresh)
            Self.expectSameStructure(try SchemaSnapshot.structure(of: legacy), try SchemaSnapshot.structure(of: fresh))

            let legacyTriggers = try SchemaSnapshot.triggerStatements(of: legacy)
            let freshTriggers = try SchemaSnapshot.triggerStatements(of: fresh)
            for name in ["forbid_empty_extension_for_video", "cascade_master_delete_from_image"] {
                #expect(legacyTriggers[name] == freshTriggers[name], "\(name) differs")
            }
            #expect(try SchemaSnapshot.foreignKeyViolations(of: legacy) == 0)
        }
    }


    @Test func refusesToRunInsideATransaction() throws {
        let db = try Self.inMemoryDatabase()

        #expect(throws: SerializableException.self) {
            try db.transaction {
                try ZTronSchema.makeMigrations(on: db)
            }
        }

        #expect(try ZTronSchema.databaseState(of: db) == .fresh)
    }


    // MARK: - Helpers

    /// A connection configured as `ZTronDataModel` configures the app's.
    private static func inMemoryDatabase() throws -> Connection {
        let db = try Connection(.inMemory)
        db.foreignKeys = true
        db.recursiveTriggers = true
        return db
    }


    private static func expectSameStructure(_ expected: [String], _ actual: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for line in Set(expected).symmetricDifference(actual).sorted() {
            Issue.record("\(expected.contains(line) ? "Only in expected" : "Only in actual"): \(line)", sourceLocation: sourceLocation)
        }
        #expect(expected == actual, sourceLocation: sourceLocation)
        #expect(expected.count > 100, sourceLocation: sourceLocation)
    }


    /// Runs `body` on a copy of `Dump/ztron_dump.sqlite3`, a slice of a production database at schema version 0.
    private static func withProductionDump(_ body: (Connection) throws -> Void) throws {
        let dump = try #require(Bundle.module.url(forResource: "ztron_dump", withExtension: "sqlite3", subdirectory: "Dump"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZTronSerializableTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let copy = folder.appendingPathComponent("ztron_dump.sqlite3")
        try FileManager.default.copyItem(at: dump, to: copy)

        let db = try Connection(copy.path)
        db.foreignKeys = true
        db.recursiveTriggers = true
        try body(db)
    }
}


/// A `DBMSService` whose database is a temporary file, so that `make()` of `ZTronDataModel` can create the reference
/// schema without touching the app's database. One scope at a time.
private enum ReferenceDBMS: DBMSService {
    static let DB_NAME: String = "ztron_reference.sqlite3"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: Connection?

    static func openDB(caller: String) throws -> Connection {
        guard let current = Self.current else {
            throw SQLQueryError.ioException(reason: "ReferenceDBMS.openDB(caller: \(caller)) called outside withFreshDatabase")
        }
        return current
    }

    /// Creates the schema with `DBMS.make()` in a new temporary file and runs `body` on it.
    static func withFreshDatabase(_ body: (Connection) throws -> Void) throws {
        Self.lock.lock()
        defer { Self.lock.unlock() }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZTronSerializableTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let db = try Connection(folder.appendingPathComponent(Self.DB_NAME).path)
        db.foreignKeys = true
        db.recursiveTriggers = true

        Self.current = db
        defer { Self.current = nil }

        try Self.make()
        try body(db)
    }
}


/// Reads a schema back in a form that can be compared between two databases, whatever the text of their statements.
private enum SchemaSnapshot {
    /// Objects that one database has and the other has not by design: ZTronMigrations' history and its sequence.
    private static let ignoredObjects: Set<String> = [ZTronSchema.historyTable, "sqlite_sequence"]

    static func tableNames(of db: Connection) throws -> [String] {
        return try db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            .compactMap { $0[0] as? String }
            .filter { !Self.ignoredObjects.contains($0) }
    }

    static func triggerNames(of db: Connection) throws -> [String] {
        return try db.prepare("SELECT name FROM sqlite_master WHERE type = 'trigger' ORDER BY name").compactMap { $0[0] as? String }
    }

    /// The `CREATE TRIGGER` statements by trigger name, with `IF NOT EXISTS` and whitespace differences removed.
    static func triggerStatements(of db: Connection) throws -> [String: String] {
        var statements: [String: String] = [:]
        for row in try db.prepare("SELECT name, sql FROM sqlite_master WHERE type = 'trigger'") {
            guard let name = row[0] as? String, let sql = row[1] as? String else { continue }
            statements[name] = sql
                .replacingOccurrences(of: "IF NOT EXISTS ", with: "")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        }
        return statements
    }

    static func rowCounts(of db: Connection) throws -> [String: Int64] {
        var counts: [String: Int64] = [:]
        for table in try Self.tableNames(of: db) {
            counts[table] = try db.scalar("SELECT COUNT(*) FROM \"\(table)\"") as? Int64
        }
        return counts
    }

    static func foreignKeyViolations(of db: Connection) throws -> Int {
        return try db.prepare("PRAGMA foreign_key_check").reduce(0) { count, _ in count + 1 }
    }

    /// Tables, columns (affinity, nullability, default, key position), foreign keys with their actions, indexes,
    /// `CHECK` expressions, and triggers with their table, timing and event. Sorted, one fact per line.
    static func structure(of db: Connection) throws -> [String] {
        var lines: [String] = []

        for table in try Self.tableNames(of: db) {
            for column in try db.prepare("SELECT cid, name, type, \"notnull\", dflt_value, pk FROM pragma_table_info(?)", table) {
                lines.append(
                    "table \(table) column cid=\(Self.text(column[0])) name=\(Self.text(column[1])) affinity=\(Self.affinity(of: Self.text(column[2]))) " +
                    "notnull=\(Self.text(column[3])) default=\(Self.text(column[4])) pk=\(Self.text(column[5]))"
                )
            }

            for key in try db.prepare("SELECT id, seq, \"table\", \"from\", \"to\", on_update, on_delete FROM pragma_foreign_key_list(?)", table) {
                lines.append("table \(table) foreign_key " + key.map(Self.text).joined(separator: "|"))
            }

            for index in try db.prepare("SELECT name, \"unique\", origin, partial FROM pragma_index_list(?)", table) {
                let name = Self.text(index[0])
                lines.append("table \(table) index \(index.map(Self.text).joined(separator: "|"))")
                for column in try db.prepare("SELECT seqno, name FROM pragma_index_info(?)", name) {
                    lines.append("table \(table) index \(name) column \(column.map(Self.text).joined(separator: "|"))")
                }
            }

            let sql = try db.scalar("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?", table) as? String ?? ""
            for check in Self.checkConstraints(in: sql) {
                lines.append("table \(table) check \(check)")
            }
        }

        for trigger in try db.prepare("SELECT name, tbl_name, sql FROM sqlite_master WHERE type = 'trigger'") {
            lines.append("trigger \(Self.text(trigger[0])) on \(Self.text(trigger[1])) fires \(Self.timingAndEvent(of: Self.text(trigger[2])))")
        }

        return lines.sorted()
    }

    private static func text(_ value: Binding?) -> String {
        switch value {
        case .none: return "NULL"
        case .some(let value): return "\(value)"
        }
    }

    // https://sqlite.org/datatype3.html#determination_of_column_affinity
    private static func affinity(of declaredType: String) -> String {
        let type = declaredType.uppercased()
        if type.contains("INT") { return "INTEGER" }
        if type.contains("CHAR") || type.contains("CLOB") || type.contains("TEXT") { return "TEXT" }
        if type.contains("BLOB") || type.isEmpty { return "BLOB" }
        if type.contains("REAL") || type.contains("FLOA") || type.contains("DOUB") { return "REAL" }
        return "NUMERIC"
    }

    /// The expressions of the `CHECK` constraints of a `CREATE TABLE`, with whitespace normalized and sorted, so that
    /// a column-level `CHECK` and a named table-level one with the same expression compare equal.
    private static func checkConstraints(in sql: String) -> [String] {
        var checks: [String] = []
        var searchRange = sql.startIndex..<sql.endIndex

        while let keyword = sql.range(of: "CHECK", options: [.caseInsensitive], range: searchRange) {
            var index = keyword.upperBound
            while index < sql.endIndex, sql[index].isWhitespace { index = sql.index(after: index) }
            guard index < sql.endIndex, sql[index] == "(" else {
                searchRange = keyword.upperBound..<sql.endIndex
                continue
            }

            var depth = 0
            var end = index
            while end < sql.endIndex {
                if sql[end] == "(" { depth += 1 }
                if sql[end] == ")" { depth -= 1 }
                end = sql.index(after: end)
                if depth == 0 { break }
            }

            // The production dump has hand-written checks (`"position">=0`, `BETWEEN 0 AND 1`); the builders write
            // `"position" >= 0` and `BETWEEN 0.0 AND 1.0`. Same constraint, so whitespace and `.0` are dropped.
            let check = sql[index..<end]
                .filter { !$0.isWhitespace }
                .replacingOccurrences(of: #"(\d+)\.0+(?!\d)"#, with: "$1", options: .regularExpression)
            checks.append(check)
            searchRange = end..<sql.endIndex
        }

        return checks.sorted()
    }

    private static func timingAndEvent(of sql: String) -> String {
        let normalized = sql.split(whereSeparator: \.isWhitespace).joined(separator: " ").uppercased()
        for candidate in ["BEFORE INSERT", "BEFORE UPDATE", "BEFORE DELETE", "AFTER INSERT", "AFTER UPDATE", "AFTER DELETE"]
        where normalized.contains(candidate) {
            return candidate
        }
        return "UNKNOWN"
    }
}
