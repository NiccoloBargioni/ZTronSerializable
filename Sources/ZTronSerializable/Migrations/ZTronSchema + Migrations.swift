import Foundation
import SQLite
import ZTronMigrations

extension ZTronSchema {
    /// Creates the 14 tables and the 15 triggers of the schema at `SchemaMigrator` version 1 of `ZTronDataModel`.
    ///
    /// On a database that already has the tables (one written by `DBMS.make()`), `makeMigrations` records this
    /// migration without running it. Fake-initial looks at table names only, so the triggers and `CHECK`s such a
    /// database has may still be the version 0 ones: `0002_schema_version_1_fixes` takes care of that.
    public static let migration0001Initial: Migration = {
        var migration = Migration("0001_initial").initial()

        for model in Self.models {
            migration = migration.createModel(model)
        }

        for trigger in Self.triggers {
            migration = migration.createTrigger(
                trigger.name, on: trigger.table, trigger.timing, trigger.event, when: trigger.condition, dependsOn: trigger.dependsOn
            ) {
                trigger.body
            }
        }

        return migration
    }()


    /// The equivalent of `SchemaMigrator` version 1 of `ZTronDataModel`: replaces the triggers and the `OUTLINE`
    /// `CHECK` that schema version 0 got wrong, and deletes the subtrees the old cascades left behind.
    ///
    /// It runs once on every database, whatever its origin, and changes nothing on one that is already right, so
    /// a fresh database, a version 0 database and a version 1 database all end up the same. See `SchemaVersion1Fixes`.
    public static let migration0002SchemaVersion1Fixes: Migration = Migration("0002_schema_version_1_fixes")
        .after("0001_initial")
        .runSwift(MigrationCode("SchemaVersion1Fixes.apply", SchemaVersion1Fixes.apply), reverse: .noop)


    /// The migrations of the app, from oldest to newest. Append new ones here.
    public static let migrations: [Migration] = [
        migration0001Initial,
        migration0002SchemaVersion1Fixes,
    ]


    /// The migrator `makeMigrations` runs: the migrations, plus the models and triggers as they are declared now, so
    /// that `ZTronMigrationsAuthoring` can write the next migration from the difference.
    public static let migrator: Migrator = {
        var migrator = Migrator()
            .historyTable(Self.historyTable)
            .app(Self.appLabel, Self.migrations)
            .models(Self.appLabel, Self.models)

        for trigger in Self.triggers {
            migrator = migrator.trigger(
                Self.appLabel, trigger.name, on: trigger.table, trigger.timing, trigger.event, when: trigger.condition, dependsOn: trigger.dependsOn
            ) {
                trigger.body
            }
        }

        return migrator
    }()
}
