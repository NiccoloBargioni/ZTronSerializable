import Foundation
import SQLite
import ZTronDataModel
import ZTronMigrations
import os

extension ZTronSchema {
    /// What `makeMigrations` finds in a database before it runs.
    public enum DatabaseState: Equatable, Sendable {
        /// No table of the domain model and no history table: a new install. `0001_initial` creates everything.
        case fresh

        /// Some tables exist but the history table does not: a database written by `ZTronDataModel`'s `DBMS.make()`
        /// before this method existed. The tables and triggers it lacks are created first, as `make()` would have,
        /// then `0001_initial` is recorded without running; `userVersion` is the `PRAGMA user_version`
        /// `SchemaMigrator` left behind, 0 or 1, which `0002_schema_version_1_fixes` evens out.
        case legacy(userVersion: Int32)

        /// `makeMigrations` has run on this database before. Only the migrations added since then run.
        case migrated
    }


    private static let logger: os.Logger = .init(subsystem: "ZTronSerializable", category: "ZTronSchema")


    /// Brings the schema of the database up to date, whatever state it is in, by applying the migrations of
    /// `ZTronSchema.migrations` that are not applied yet. The equivalent of `ZTronDataModel`'s `DBMS.make()` plus
    /// `SchemaMigrator`, on ZTronMigrations.
    ///
    /// Run it once per launch, or at every app version change, before the data reconciliation of the serializable
    /// routers (`deleteDanglingReferencesOn`, `writeTo`, `updateOn`): those assume the current schema.
    ///
    ///     let db = try DBMS.openDB(caller: #function)
    ///     try ZTronSchema.makeMigrations(on: db)
    ///     try DBMS.transaction(#function) { db in
    ///         try root.deleteDanglingReferencesOn(db: db, with: fk, propagate: true)
    ///         try root.writeTo(db: db, with: fk, shouldValidateFK: true)
    ///         try root.updateOn(db: db, with: fk, propagate: true)
    ///         return .commit
    ///     }
    ///
    /// In Django's terms this is `migrate --fake-initial`, not `makemigrations`: a new database gets every
    /// migration; a database that already has the tables (`DatabaseState.legacy`) gets `0001_initial` recorded
    /// without running and the later migrations applied; a database that was migrated before gets only the new
    /// ones, and nothing at all when it is up to date, at the cost of a few reads and no write lock.
    ///
    /// A legacy database written by an app version that predates one of the tables or triggers (one that never ran
    /// `DBMS.make()` since) gets the missing objects created first, from the statements the migrations themselves
    /// produce, so that `0001_initial` can be recorded. `DBMS.make()` does not need to run before this method.
    ///
    /// Each migration runs in a transaction of its own together with its history row, so a failure leaves the
    /// schema, the rows and the history exactly as they were before that migration, and the call can be retried.
    ///
    /// - Parameter db: The connection to migrate. Must not be inside a transaction: `PRAGMA foreign_keys` cannot be
    ///   changed inside one, and the migrations need it off. The connection's `foreign_keys`, `recursive_triggers`
    ///   and `legacy_alter_table` are left as they were.
    /// - Returns: The migrations that were applied, in order. Empty when the schema was already up to date.
    /// - Throws: `SerializableException.migrationException` with the `MigrationError` or `SQLite.Result` that
    ///   stopped the run as `underlying`, or with no `underlying` when called inside a transaction.
    @discardableResult
    public static func makeMigrations(on db: Connection) throws -> [MigrationStep] {
        guard !db.isInTransaction else {
            throw SerializableException.migrationException(
                reason: "ZTronSchema.makeMigrations must run outside a transaction: PRAGMA foreign_keys cannot be changed inside one. Call it before DBMS.transaction, not from within it.",
                underlying: nil
            )
        }

        let state = try Self.databaseState(of: db)
        Self.logger.info("Database schema state before migrating: \(String(describing: state), privacy: .public)")

        let steps: [MigrationStep]

        do {
            switch state {
            case .fresh:
                break
            case .legacy:
                try Self.createMissingObjects(in: db)
            case .migrated:
                try Self.warnAboutUnknownAppliedMigrations(on: db)
            }

            steps = try Self.migrator.fakeInitial().migrate(db)
        } catch let error as SerializableException {
            throw error
        } catch {
            throw SerializableException.migrationException(
                reason: "Could not bring the database schema up to date: \(error)",
                underlying: error
            )
        }

        if steps.isEmpty {
            Self.logger.info("Database schema is up to date")
        } else {
            Self.logger.info("Applied schema migrations: \(steps.map(\.description).joined(separator: ", "), privacy: .public)")
        }

        return steps
    }


    /// `makeMigrations(on:)` on the app database of `ZTronDataModel`'s `DBMS`.
    @discardableResult
    public static func makeMigrations() throws -> [MigrationStep] {
        return try Self.makeMigrations(on: DBMS.openDB(caller: #function))
    }


    /// What `makeMigrations` would find in the database: see `DatabaseState`.
    public static func databaseState(of db: Connection) throws -> DatabaseState {
        if try Self.tableExists(Self.historyTable, in: db) {
            return .migrated
        }

        for table in Tables.allNames where try Self.tableExists(table, in: db) {
            return .legacy(userVersion: db.userVersion ?? 0)
        }

        return .fresh
    }


    // MARK: - Private

    private static func tableExists(_ name: String, in db: Connection) throws -> Bool {
        let count = try db.scalar("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?", name) as? Int64
        return (count ?? 0) > 0
    }


    /// Names of the objects of `type` in `sqlite_master`, folded to upper case: SQLite ignores the case of names.
    private static func objectNames(ofType type: String, in db: Connection) throws -> Set<String> {
        return Set(try db.prepare("SELECT name FROM sqlite_master WHERE type = ?", type).compactMap { ($0[0] as? String)?.uppercased() })
    }


    /// What `DBMS.make()` did for a database written by an older version: creates the tables and the triggers of the
    /// current schema that the database lacks, and nothing else, so that fake-initial finds every table of
    /// `0001_initial` and `0002` can run. A trigger that exists under its name is left alone even when its body is
    /// the old one: `0002` replaces those.
    ///
    /// The statements come from a scratch in-memory database that the same migrator brings to the current schema,
    /// so they are the ones the migrations produce, not a second hand-written copy. Nothing is done, and no scratch
    /// database is built, when nothing is missing.
    private static func createMissingObjects(in db: Connection) throws {
        let existingTables = try Self.objectNames(ofType: "table", in: db)
        let existingTriggers = try Self.objectNames(ofType: "trigger", in: db)

        let missingTables = Tables.allNames.filter { !existingTables.contains($0.uppercased()) }
        let missingTriggers = Self.triggers.map(\.name).filter { !existingTriggers.contains($0.uppercased()) }

        guard !missingTables.isEmpty || !missingTriggers.isEmpty else {
            return
        }

        let scratch = try Connection(.inMemory)
        try Self.migrator.migrate(scratch)

        var statements: [String] = []

        for (type, names) in [("table", missingTables), ("trigger", missingTriggers)] {
            for name in names {
                guard let sql = try scratch.scalar("SELECT sql FROM sqlite_master WHERE type = ? AND name = ?", type, name) as? String else {
                    throw SerializableException.migrationException(
                        reason: "The current schema has no \(type) named \(name) to create on the legacy database",
                        underlying: nil
                    )
                }
                statements.append(sql)
            }
        }

        try db.transaction {
            for statement in statements {
                try db.run(statement)
            }
        }

        Self.logger.warning(
            "Created the objects the legacy database lacked: tables \(missingTables, privacy: .public), triggers \(missingTriggers, privacy: .public)"
        )
    }


    /// Logs the migrations the history records that this version does not declare: the database was last migrated
    /// by a newer version of the app, so its schema may be ahead of what this version expects. Nothing is undone.
    private static func warnAboutUnknownAppliedMigrations(on db: Connection) throws {
        let declared = Set(try Self.migrator.status(db).map(\.key.name))
        var unknown: [String] = []

        for row in try db.prepare("SELECT name FROM \"\(Self.historyTable)\" WHERE app = ? ORDER BY name", Self.appLabel) {
            if let name = row[0] as? String, !declared.contains(name) {
                unknown.append(name)
            }
        }

        if !unknown.isEmpty {
            Self.logger.warning(
                "The database records migrations this version does not know (\(unknown.joined(separator: ", "), privacy: .public)): it was last migrated by a newer version, and its schema may be ahead of this one."
            )
        }
    }
}
