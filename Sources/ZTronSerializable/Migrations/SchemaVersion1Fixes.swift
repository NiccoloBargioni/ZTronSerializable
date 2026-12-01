import Foundation
import SQLite
import ZTronMigrations
import os

/// The Swift code of `0002_schema_version_1_fixes`: the port of `SchemaMigrator.fixTriggerAndCheckBugs` of
/// `ZTronDataModel`, written so that it can run on any database the app may find.
///
/// Schema version 0 got these wrong:
///
/// 1. `forbid_label_on_video` fired on `OUTLINE` instead of `LABEL`.
/// 2. `forbid_bounding_circle_on_video`, `forbid_outline_on_video` and `forbid_label_on_video` checked the type of an
///    arbitrary visual media that already had an overlay, instead of the one the new row references.
/// 3. `cascade_master_delete_from_gallery` and `cascade_master_delete_from_image` looked the deleted row up by name
///    after it was gone, so they cascaded to the slaves of its namesakes and never to its own.
/// 4. `forbid_attaching_image_to_master` and `forbid_master_containing_images` compared the gallery name only.
/// 5. The CHECK of `OUTLINE.boundingBoxHeight` tested `boundingBoxWidth`.
/// 6. Renaming a gallery or a visual media did not update the `master` of its subgalleries or variants.
///    `cascade_master_rename_from_gallery` and `cascade_master_rename_from_image` were added.
///
/// Every step is idempotent: on a database that is already right (a fresh one, or one `SchemaMigrator` brought to
/// version 1) it recreates the same objects and deletes nothing.
///
/// - Important: ZTronMigrations runs a migration with `PRAGMA foreign_keys` off, as Django does, so `ON DELETE
/// CASCADE` does not fire here. The rows a cascade would have removed are found with `PRAGMA foreign_key_check`
/// and deleted explicitly, pass after pass, until no row references a missing parent. The session then checks the
/// whole database for foreign key violations before it commits, so a database this code leaves behind is consistent.
internal enum SchemaVersion1Fixes {
    private typealias C = ZTronSchema.Columns
    private typealias T = ZTronSchema.Tables

    private static let logger: os.Logger = .init(subsystem: "ZTronSerializable", category: "SchemaVersion1Fixes")

    /// The maximum number of `foreign_key_check` passes before giving up. Every pass deletes at least one row, so
    /// the loop ends by itself; the cap only guards against a mistake in this code.
    private static let maximumSweepPasses: Int = 64


    /// The body of the `runSwift` operation.
    static let apply: @Sendable (MigrationContext) throws -> Void = { context in
        let db = context.connection

        // The cascade triggers reach past the first level only through recursive triggers.
        let hadRecursiveTriggers = db.recursiveTriggers
        db.recursiveTriggers = true
        defer { db.recursiveTriggers = hadRecursiveTriggers }

        guard db.recursiveTriggers else {
            throw SerializableException.migrationException(
                reason: "recursive_triggers must be on to run \(String(describing: Self.self))",
                underlying: nil
            )
        }

        try Self.dropReplacedTriggers(context)
        try Self.rebuildOutline(context)
        try Self.recreateReplacedTriggers(context)
        try Self.deleteOrphanedSubtrees(db)
        try Self.deleteForeignKeyViolations(db)
    }


    // MARK: - Triggers

    private static func dropReplacedTriggers(_ context: MigrationContext) throws {
        for name in ZTronSchema.triggersReplacedByVersion1 {
            try context.execute("DROP TRIGGER IF EXISTS \(Self.quote(name))")
        }
    }


    /// Recreates the replaced triggers from the same statements `0001_initial` uses, in the order `0001_initial` uses.
    private static func recreateReplacedTriggers(_ context: MigrationContext) throws {
        let replaced = Set(ZTronSchema.triggersReplacedByVersion1)

        for trigger in ZTronSchema.triggers where replaced.contains(trigger.name) {
            try context.execute(trigger.sql)
        }
    }


    // MARK: - OUTLINE

    /// Rebuilds `OUTLINE` with the right `CHECK` on `boundingBoxHeight`, with SQLite's procedure for the schema changes
    /// `ALTER TABLE` cannot make (https://sqlite.org/lang_altertable.html#otheralter): create the new table under a
    /// temporary name, copy the rows, drop the old table, rename the new one. No other table references `OUTLINE`,
    /// and `OUTLINE` has no index besides its primary key. `forbid_outline_on_video` goes with the old table and is
    /// recreated by `recreateReplacedTriggers`.
    ///
    /// Rows the new table cannot hold are adapted instead of failing the migration: a `boundingBoxHeight` outside
    /// `[0, 1]`, which the old CHECK accepted, is clamped into it; a row whose visual media does not exist (possible
    /// only in a file written with foreign keys off) is left out, as the `ON DELETE CASCADE` of its foreign key would
    /// have removed it. Both are logged.
    private static func rebuildOutline(_ context: MigrationContext) throws {
        let db = context.connection
        let outlines = T.outline
        let media = T.visualMedia
        let rebuilt = Table("OUTLINE_new")

        let height = C.boundingBoxHeight
        let heightInRange = (0.0...1.0) ~= height
        let clampedHeight = caseWhen(height < 0.0, then: 0.0).when(height > 1.0, then: 1.0).else(height)

        let mediaExists = media.filter(
            media[C.name] == outlines[C.image] &&
            media[C.gallery] == outlines[C.gallery] &&
            media[C.tool] == outlines[C.tool] &&
            media[C.tab] == outlines[C.tab] &&
            media[C.map] == outlines[C.map] &&
            media[C.game] == outlines[C.game]
        ).exists.condition

        let columns: [Expressible] = [
            C.resourceName, C.colorHex, C.isActive, C.opacity,
            C.boundingBoxOriginX, C.boundingBoxOriginY, C.boundingBoxWidth, C.boundingBoxHeight,
            C.image, C.gallery, C.tab, C.tool, C.map, C.game,
        ]

        let copiedValues: [Expressible] = columns.map { column in
            column.expression.template == height.expression.template ? clampedHeight : column
        }

        let originalCount = try db.scalar(outlines.count)
        let orphanCount = try db.scalar(outlines.filter(!mediaExists).count)
        let clampedCount = try db.scalar(outlines.filter(mediaExists && !heightInRange).count)

        try db.run(rebuilt.drop(ifExists: true))
        try db.run(Self.outlineCreateStatement(for: rebuilt))
        try db.run(rebuilt.insert(columns: columns, outlines.select(copiedValues).filter(mediaExists)))

        let copiedCount = try db.scalar(rebuilt.count)
        guard copiedCount == originalCount - orphanCount else {
            throw SerializableException.migrationException(
                reason: "Rebuilding OUTLINE copied \(copiedCount) rows out of \(originalCount - orphanCount)",
                underlying: nil
            )
        }

        try db.run(outlines.drop())

        // With legacy_alter_table off, RENAME validates the whole schema and fails on any object that referenced the
        // old OUTLINE while it is missing (a view created by an app, say). Nothing references OUTLINE_new, so legacy
        // mode renames just as well, without that check. The flag belongs to the connection, so put it back.
        let wasLegacyAlterTable = db.legacyAlterTable
        db.legacyAlterTable = true
        defer { db.legacyAlterTable = wasLegacyAlterTable }

        try db.run(rebuilt.rename(outlines))

        if clampedCount > 0 {
            Self.logger.warning("Clamped boundingBoxHeight into [0, 1] for \(clampedCount) rows of OUTLINE")
        }

        if orphanCount > 0 {
            Self.logger.warning("Left out \(orphanCount) rows of OUTLINE whose visual media does not exist")
        }
    }


    /// The `CREATE TABLE` of `OUTLINE` for a table named like `table`: the columns, key and checks of
    /// `ZTronSchema.outline`, written with the same calls `ZTronDataModel`'s `Outline.createTableStatement` uses.
    private static func outlineCreateStatement(for table: Table) -> String {
        return table.create { t in
            t.column(C.resourceName)
            t.column(C.colorHex)
            t.column(C.isActive)
            t.column(C.opacity, check: (0.0...1.0) ~= C.opacity)
            t.column(C.boundingBoxOriginX, check: (0.0...1.0) ~= C.boundingBoxOriginX)
            t.column(C.boundingBoxOriginY, check: (0.0...1.0) ~= C.boundingBoxOriginY)
            t.column(C.boundingBoxWidth, check: (0.0...1.0) ~= C.boundingBoxWidth)
            t.column(C.boundingBoxHeight, check: (0.0...1.0) ~= C.boundingBoxHeight)
            t.column(C.image)
            t.column(C.gallery)
            t.column(C.tab)
            t.column(C.tool)
            t.column(C.map)
            t.column(C.game)
            t.primaryKey([C.image, C.gallery, C.tab, C.tool, C.map, C.game])
            t.foreignKey(
                [C.image, C.gallery, C.tab, C.tool, C.map, C.game],
                references: T.visualMedia,
                [C.name, C.gallery, C.tab, C.tool, C.map, C.game],
                update: .cascade,
                delete: .cascade
            )
        }
    }


    // MARK: - Orphans

    /// Deletes the galleries and the visual media whose master no longer exists. Through the fixed cascade triggers
    /// this takes their whole subtrees out of `GALLERY` and `VISUAL_MEDIA`; what hangs off those rows in the other
    /// tables is removed by `deleteForeignKeyViolations`.
    ///
    /// `HAS_SUBGALLERY` and `IMAGE_VARIANT` have no foreign key on `master`, and the app deletes a gallery or an image
    /// by deleting the root of its subtree only, relying on `cascade_master_delete_from_*` for the rest. Before
    /// version 1 those triggers missed the subtree, which stayed in the database, unreachable from any master.
    ///
    /// - Important: Before version 1, renaming a master did not rewrite the `master` of its slaves either. Such a
    /// slave looks the same as one whose master was deleted, and is deleted too.
    private static func deleteOrphanedSubtrees(_ db: Connection) throws {
        let galleries = T.gallery
        let media = T.visualMedia
        let G = galleries.alias("G")
        let S = T.hasSubgallery.alias("S")
        let M = media.alias("M")
        let V = T.imageVariant.alias("V")

        let galleryMasterExists = G.filter(
            G[C.name] == S[C.master] &&
            G[C.tool] == S[C.tool] &&
            G[C.tab] == S[C.tab] &&
            G[C.map] == S[C.map] &&
            G[C.game] == S[C.game]
        ).exists.condition

        let orphanedGalleries = S
            .select(S[C.slave], S[C.tool], S[C.tab], S[C.map], S[C.game])
            .filter(!galleryMasterExists)

        let galleryKey = RowValue(C.name, C.tool, C.tab, C.map, C.game)

        let imageMasterExists = M.filter(
            M[C.name] == V[C.master] &&
            M[C.gallery] == V[C.gallery] &&
            M[C.tool] == V[C.tool] &&
            M[C.tab] == V[C.tab] &&
            M[C.map] == V[C.map] &&
            M[C.game] == V[C.game]
        ).exists.condition

        let orphanedMedia = V
            .select(V[C.slave], V[C.gallery], V[C.tool], V[C.tab], V[C.map], V[C.game])
            .filter(!imageMasterExists)

        let mediaKey = RowValue(C.name, C.gallery, C.tool, C.tab, C.map, C.game)

        let galleriesBefore = try db.scalar(galleries.count)
        let mediaBefore = try db.scalar(media.count)

        // One pass reaches every orphan, since the cascades take whole subtrees; the loop only guards against a pass
        // that leaves new orphans behind.
        while try db.run(galleries.filter(galleryKey.in(orphanedGalleries)).delete()) > 0 { }
        while try db.run(media.filter(mediaKey.in(orphanedMedia)).delete()) > 0 { }

        let deletedGalleries = galleriesBefore - (try db.scalar(galleries.count))
        let deletedMedia = mediaBefore - (try db.scalar(media.count))

        if deletedGalleries > 0 || deletedMedia > 0 {
            Self.logger.warning(
                "Deleted orphaned subtrees: \(deletedGalleries) rows of GALLERY, \(deletedMedia) rows of VISUAL_MEDIA"
            )
        }
    }


    /// Deletes every row that references a missing parent, until `PRAGMA foreign_key_check` finds none.
    ///
    /// With foreign keys off, this is what `ON DELETE CASCADE` would have done for the rows `deleteOrphanedSubtrees`
    /// and the cascade triggers removed: the search tokens and media of a deleted gallery, then the variants and
    /// overlays of a deleted media, one level per pass. It also removes rows that violated a foreign key before this
    /// migration ran, which the session would otherwise refuse to commit.
    private static func deleteForeignKeyViolations(_ db: Connection) throws {
        var deletedByTable: [String: Int] = [:]

        for _ in 0..<Self.maximumSweepPasses {
            var violations: [(table: String, rowId: Int64)] = []

            for row in try db.prepare("PRAGMA foreign_key_check") {
                // (table, rowid, parent, fkid); rowid is NULL for a WITHOUT ROWID table, which the schema has none of.
                guard let table = row[0] as? String, let rowId = row[1] as? Int64 else { continue }
                violations.append((table, rowId))
            }

            if violations.isEmpty {
                break
            }

            for violation in violations {
                try db.run("DELETE FROM \(Self.quote(violation.table)) WHERE rowid = ?", violation.rowId)
                deletedByTable[violation.table, default: 0] += db.changes
            }
        }

        if try db.prepare("PRAGMA foreign_key_check").makeIterator().next() != nil {
            throw SerializableException.migrationException(
                reason: "Foreign key violations remain after \(Self.maximumSweepPasses) passes",
                underlying: nil
            )
        }

        if !deletedByTable.isEmpty {
            let summary = deletedByTable.keys.sorted().map { "\(deletedByTable[$0] ?? 0) rows of \($0)" }.joined(separator: ", ")
            Self.logger.warning("Deleted rows that referenced a missing parent: \(summary)")
        }
    }


    private static func quote(_ identifier: String) -> String {
        return "\"" + identifier.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
