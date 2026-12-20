import Testing
import SQLite
import ZTronRouter
import ZTronSerializable

/// A table of another package that references ZTron tabs and tools:
///
/// - `NOTE(body, game, map, tab, tool)`, `PK(body)`
/// - `FK(tab, map, game) REFERENCES TAB(name, map, game) ON DELETE CASCADE`
private final class NoteNode: SerializableNode {
    private let body: String

    init(body: String) {
        self.body = body
    }

    func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        if shouldValidateFK, let invalidForeignKey = try foreignKeys.validate(on: db) {
            throw SerializableException.invalidForeignKeyException(reason: invalidForeignKey)
        }

        if let tab = foreignKeys as? SerializableTabNode.AttachmentForeignKeys {
            try db.run(
                "INSERT OR IGNORE INTO NOTE (body, game, map, tab, tool) VALUES (?, ?, ?, ?, NULL)",
                self.body, tab.getGame(), tab.getMap(), tab.getTab()
            )
        } else if let tool = foreignKeys as? SerializableToolNode.AttachmentForeignKeys {
            try db.run(
                "INSERT OR IGNORE INTO NOTE (body, game, map, tab, tool) VALUES (?, ?, ?, ?, ?)",
                self.body, tool.getGame(), tool.getMap(), tool.getTab(), tool.getTool()
            )
        } else {
            throw SerializableException.illegalArgumentException(reason: "Notes attach to tabs and tools, got \(foreignKeys.toString())")
        }
    }

    func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        return try (db.scalar("SELECT COUNT(*) FROM NOTE WHERE body = ?", self.body) as? Int64) == 1
    }

    func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws { }

    func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws { }

    func toString() -> String {
        return "NOTE(body: \(self.body))"
    }
}

/// Records the operations that reach it, with the foreign keys it received.
private final class RecordingNode: SerializableNode {
    var entries: [String] = []

    func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        self.entries.append("write \(Self.describe(foreignKeys))")
    }

    func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        self.entries.append("exists \(Self.describe(foreignKeys)) propagate: \(propagate)")
        return true
    }

    func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        self.entries.append("delete \(Self.describe(foreignKeys)) propagate: \(propagate)")
    }

    func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        self.entries.append("update \(Self.describe(foreignKeys)) propagate: \(propagate)")
    }

    func toString() -> String {
        return "RECORDING"
    }

    private static func describe(_ foreignKeys: any SerializableForeignKeys) -> String {
        guard let foreignKeys = foreignKeys as? SerializableTabNode.AttachmentForeignKeys else {
            return String(describing: type(of: foreignKeys))
        }

        return "tab \(foreignKeys.getTab()) of \(foreignKeys.getMap()) in \(foreignKeys.getGame())"
    }
}


@Suite struct AttachmentsTests {
    /// A database with the whole ZTron schema and the `NOTE` table.
    private static func makeDatabase() throws -> Connection {
        let db = try Connection(.inMemory)
        db.foreignKeys = true
        db.recursiveTriggers = true

        try ZTronSchema.makeMigrations(on: db)

        try db.run("""
            CREATE TABLE NOTE (
                body TEXT NOT NULL PRIMARY KEY,
                game TEXT NOT NULL,
                map TEXT NOT NULL,
                tab TEXT NOT NULL,
                tool TEXT,
                FOREIGN KEY (tab, map, game) REFERENCES TAB(name, map, game) ON DELETE CASCADE
            )
        """)

        return db
    }

    /// `Studio > Game > Map > Tab > Tool`, with a note attached to the tab through its initializer.
    private static func makeTree() -> (studio: SerializableStudioNode, tab: SerializableTabNode, tool: SerializableToolNode) {
        let tool = SerializableToolNode(name: "Tool", position: 0, assetsImageName: "tool.icon", galleryRouter: nil)
        let tools = SerializableToolsRouter()
        tools.router.register(tool, at: [">", "tool"])

        let tab = SerializableTabNode(name: "Tab", position: 0, rating: 0, tools: tools, attachments: [NoteNode(body: "on the tab")])
        let tabs = SerializableTabsRouter()
        tabs.router.register(tab, at: [">", "tab"])

        let map = SerializableMapNode(name: "Map", position: 0, tabs: tabs)
        let maps = SerializableMapsRouter()
        maps.router.register(map, at: [">", "map"])

        let game = SerializableGameNode(name: "Game", position: 0, maps: maps)
        let games = SerializableGamesRouter()
        games.router.register(game, at: [">", "game"])

        return (SerializableStudioNode(name: "Studio", position: 0, games: games), tab, tool)
    }

    private static func notes(_ db: Connection) throws -> [String] {
        return try db.prepare("SELECT body, game, map, tab, tool FROM NOTE ORDER BY body").map { row in
            return [row[0], row[1], row[2], row[3], row[4]].map { ($0 as? String) ?? "-" }.joined(separator: "|")
        }
    }


    @Test func attachmentsAreWrittenWithTheForeignKeysOfTheirHost() throws {
        let db = try Self.makeDatabase()
        let tree = Self.makeTree()
        tree.tool.attach(NoteNode(body: "on the tool"))

        try tree.studio.writeTo(db: db, with: EmptyFK(), shouldValidateFK: true)

        #expect(try Self.notes(db) == [
            "on the tab|game|map|tab|-",
            "on the tool|game|map|tab|tool",
        ])
    }


    @Test func hostExistsOnlyIfItsAttachmentsDoWhenPropagating() throws {
        let db = try Self.makeDatabase()
        let tree = Self.makeTree()
        let tabForeignKeys = SerializableTabForeignKeys(map: "map", game: "game")

        try tree.studio.writeTo(db: db, with: EmptyFK(), shouldValidateFK: true)
        #expect(try tree.tab.existsOn(db: db, with: tabForeignKeys, propagate: true))

        try db.run("DELETE FROM NOTE")

        #expect(try tree.tab.existsOn(db: db, with: tabForeignKeys, propagate: false))
        #expect(try !tree.tab.existsOn(db: db, with: tabForeignKeys, propagate: true))
    }


    @Test func everyOperationReachesTheAttachments() throws {
        let db = try Self.makeDatabase()
        let tree = Self.makeTree()
        let recorder = RecordingNode()
        tree.tab.attach(recorder)
        let tabForeignKeys = SerializableTabForeignKeys(map: "Map", game: "Game")

        try tree.studio.writeTo(db: db, with: EmptyFK(), shouldValidateFK: true)
        _ = try tree.tab.existsOn(db: db, with: tabForeignKeys, propagate: true)
        _ = try tree.tab.existsOn(db: db, with: tabForeignKeys, propagate: false)
        try tree.tab.updateOn(db: db, with: tabForeignKeys, propagate: true)
        try tree.tab.deleteDanglingReferencesOn(db: db, with: tabForeignKeys, propagate: false)

        #expect(recorder.entries == [
            "write tab tab of map in game",
            "exists tab tab of map in game propagate: true",
            "update tab tab of map in game propagate: true",
            "delete tab tab of map in game propagate: false",
        ])
    }


    @Test func invalidForeignKeyNamesTheMissingZTronEntity() throws {
        let db = try Self.makeDatabase()
        let tree = Self.makeTree()

        let error = #expect(throws: SerializableException.self) {
            try tree.tab.writeTo(db: db, with: SerializableTabForeignKeys(map: "map", game: "game"), shouldValidateFK: true)
        }

        guard case .invalidForeignKeyException(let foreignKey) = error else {
            Issue.record("Expected an invalid foreign key, got \(String(describing: error))")
            return
        }

        #expect(foreignKey == .game)
    }
}
