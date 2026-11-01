import Testing
import SQLite
import ZTronDataModel
@testable import ZTronSerializable

/// Reproduces the scenario where a data source that previously had `tabA`, `tabB` at positions `[0, 1]`
/// is updated to `tab0`, `tabA`, `tabB` at positions `[0, 1, 2]`.
@Suite struct TabsPositionUpdateTests {
    private static let game = "g"
    private static let map = "m"

    /// Creates an in-memory database with only the `TAB` and `TOOL` tables, mirroring the schema in ZTronDataModel.
    private static func makeInMemoryDB() throws -> Connection {
        let db = try Connection(.inMemory)

        try db.run("""
            CREATE TABLE IF NOT EXISTS TAB (
                name TEXT NOT NULL,
                position INT NOT NULL CHECK(position >= 0),
                rating INT NOT NULL,
                game TEXT NOT NULL,
                map TEXT NOT NULL,
                PRIMARY KEY (name, map, game)
            )
        """)

        try db.run("""
            CREATE TABLE IF NOT EXISTS TOOL (
                name TEXT NOT NULL,
                position INT NOT NULL CHECK(position >= 0),
                assetsImageName TEXT NOT NULL,
                isSolver INT NOT NULL,
                tab TEXT NOT NULL,
                game TEXT NOT NULL,
                map TEXT NOT NULL,
                PRIMARY KEY (name, tab, map, game)
            )
        """)

        return db
    }

    private static func makeRouter(_ tabs: [(name: String, position: Int)]) -> SerializableTabsRouter {
        let tabsRouter = SerializableTabsRouter()

        for tab in tabs {
            tabsRouter.router.register(
                SerializableTabNode(name: tab.name, position: tab.position, rating: 0, tools: SerializableToolsRouter()),
                at: [">", tab.name]
            )
        }

        return tabsRouter
    }

    private static func readOrderedTabNames(_ db: Connection) throws -> [(name: String, position: Int)] {
        return try CRUD.readTabsForMap(for: db, game: Self.game, map: Self.map).map { tab in
            return (name: tab.getName(), position: tab.getPosition())
        }
    }

    @Test func writeThenUpdatePlacesNewTabFirst() throws {
        let db = try Self.makeInMemoryDB()
        let foreignKeys = SerializableTabForeignKeys(map: Self.map, game: Self.game)

        // Old data source: tabA, tabB at [0, 1]
        try Self.makeRouter([("taba", 0), ("tabb", 1)])
            .writeTo(db: db, with: foreignKeys, shouldValidateFK: false)

        // New data source: tab0, tabA, tabB at [0, 1, 2]
        let updatedRouter = Self.makeRouter([("tab0", 0), ("taba", 1), ("tabb", 2)])

        try updatedRouter.writeTo(db: db, with: foreignKeys, shouldValidateFK: false)
        try updatedRouter.updateOn(db: db, with: foreignKeys, propagate: true)

        let result = try Self.readOrderedTabNames(db)

        #expect(result.map(\.name) == ["tab0", "taba", "tabb"])
        #expect(result.map(\.position) == [0, 1, 2])
    }

    @Test func writeWithoutUpdateLeavesNewTabSecond() throws {
        let db = try Self.makeInMemoryDB()
        let foreignKeys = SerializableTabForeignKeys(map: Self.map, game: Self.game)

        try Self.makeRouter([("taba", 0), ("tabb", 1)])
            .writeTo(db: db, with: foreignKeys, shouldValidateFK: false)

        // Only the write pass runs: existing rows are ignored, so tabA keeps position 0 and ties with tab0.
        try Self.makeRouter([("tab0", 0), ("taba", 1), ("tabb", 2)])
            .writeTo(db: db, with: foreignKeys, shouldValidateFK: false)

        let result = try Self.readOrderedTabNames(db)

        #expect(result.map(\.position) == [0, 0, 1])
        #expect(result.map(\.name) == ["taba", "tab0", "tabb"])
    }
}
