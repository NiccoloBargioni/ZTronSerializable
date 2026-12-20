import Testing
import SQLite
import ZTronSerializableCore

// Nodes of a schema that has nothing to do with ZTron, defined with ZTronSerializableCore alone:
//
// - `FOLDER(name)`, `PK(name)`
// - `NOTE(title, folder)`, `PK(title, folder)`, `FK(folder) REFERENCES FOLDER(name)`

extension ForeignKey {
    static let folder = ForeignKey("folder")
}

private final class NoteForeignKeys: SerializableForeignKeys {
    let folder: String

    init(folder: String) {
        self.folder = folder
    }

    func validate(on db: Connection) throws -> ForeignKey? {
        let count = try db.scalar("SELECT COUNT(*) FROM FOLDER WHERE name = ?", self.folder) as? Int64
        return count == 1 ? nil : .folder
    }

    func toString() -> String {
        return "NOTE_FK(folder: \(self.folder))"
    }
}

private final class NoteNode: SerializableNode {
    @Lowercased private var title: String

    init(title: String) {
        self.title = title
    }

    func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        guard let foreignKeys = foreignKeys as? FolderNode.AttachmentForeignKeys else {
            throw SerializableException.illegalArgumentException(reason: "Expected NoteForeignKeys for \(self.toString())")
        }

        if shouldValidateFK, let invalidForeignKey = try foreignKeys.validate(on: db) {
            throw SerializableException.invalidForeignKeyException(reason: invalidForeignKey)
        }

        try db.run("INSERT OR IGNORE INTO NOTE (title, folder) VALUES (?, ?)", self.title, foreignKeys.folder)
    }

    func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        guard let foreignKeys = foreignKeys as? NoteForeignKeys else {
            throw SerializableException.illegalArgumentException(reason: "Expected NoteForeignKeys for \(self.toString())")
        }

        let count = try db.scalar(
            "SELECT COUNT(*) FROM NOTE WHERE title = ? AND folder = ?", self.title, foreignKeys.folder
        ) as? Int64

        return count == 1
    }

    func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws { }

    func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws { }

    func toString() -> String {
        return "NOTE(title: \(self.title))"
    }
}

/// A host of this module's own: its notes are attachments.
private final class FolderNode: SerializableNodeHost {
    typealias AttachmentForeignKeys = NoteForeignKeys

    @Lowercased private var name: String
    let attachments: SerializableAttachments

    init(name: String, notes: [NoteNode]) {
        self.name = name
        self.attachments = .init(notes)
    }

    func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        try db.run("INSERT OR IGNORE INTO FOLDER (name) VALUES (?)", self.name)
        try self.attachments.writeTo(db: db, with: NoteForeignKeys(folder: self.name), shouldValidateFK: shouldValidateFK)
    }

    func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        let count = try db.scalar("SELECT COUNT(*) FROM FOLDER WHERE name = ?", self.name) as? Int64

        guard count == 1 else { return false }
        guard propagate else { return true }

        return try self.attachments.existsOn(db: db, with: NoteForeignKeys(folder: self.name), propagate: propagate)
    }

    func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        try self.attachments.deleteDanglingReferencesOn(db: db, with: NoteForeignKeys(folder: self.name), propagate: propagate)
    }

    func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        try self.attachments.updateOn(db: db, with: NoteForeignKeys(folder: self.name), propagate: propagate)
    }

    func toString() -> String {
        return "FOLDER(name: \(self.name))"
    }
}

/// Records the operations that reach it.
private final class RecordingNode: SerializableNode {
    private let name: String
    private let log: Log

    final class Log {
        var entries: [String] = []
    }

    init(_ name: String, log: Log) {
        self.name = name
        self.log = log
    }

    func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        self.log.entries.append("write \(self.name) \(foreignKeys.toString()) validate: \(shouldValidateFK)")
    }

    func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        self.log.entries.append("exists \(self.name) \(foreignKeys.toString()) propagate: \(propagate)")
        return true
    }

    func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        self.log.entries.append("delete \(self.name) \(foreignKeys.toString()) propagate: \(propagate)")
    }

    func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        self.log.entries.append("update \(self.name) \(foreignKeys.toString()) propagate: \(propagate)")
    }

    func toString() -> String {
        return "RECORDING(\(self.name))"
    }
}


@Suite struct CustomNodesTests {
    private static func makeDatabase() throws -> Connection {
        let db = try Connection(.inMemory)
        db.foreignKeys = true

        try db.run("CREATE TABLE FOLDER (name TEXT NOT NULL PRIMARY KEY)")
        try db.run("""
            CREATE TABLE NOTE (
                title TEXT NOT NULL,
                folder TEXT NOT NULL REFERENCES FOLDER(name) ON DELETE CASCADE,
                PRIMARY KEY (title, folder)
            )
        """)

        return db
    }

    private static func notesCount(_ db: Connection) throws -> Int64? {
        return try db.scalar("SELECT COUNT(*) FROM NOTE") as? Int64
    }


    @Test func invalidForeignKeyNamesTheEntityOfThisModule() throws {
        let db = try Self.makeDatabase()

        let error = #expect(throws: SerializableException.self) {
            try NoteNode(title: "Groceries").writeTo(db: db, with: NoteForeignKeys(folder: "missing"), shouldValidateFK: true)
        }

        guard case .invalidForeignKeyException(let foreignKey) = error else {
            Issue.record("Expected an invalid foreign key, got \(String(describing: error))")
            return
        }

        #expect(foreignKey == .folder)
        #expect(foreignKey.rawValue == "folder")
        #expect(try Self.notesCount(db) == 0)
    }


    @Test func hostWritesItsAttachmentsWithItsForeignKeys() throws {
        let db = try Self.makeDatabase()
        let folder = FolderNode(name: "Home", notes: [NoteNode(title: "Groceries")])
        folder.attach(NoteNode(title: "Plants"))

        try folder.writeTo(db: db, with: EmptyFK(), shouldValidateFK: true)

        let rows = try db.prepare("SELECT title, folder FROM NOTE ORDER BY title").map { row in
            return "\(row[0] as? String ?? "")@\(row[1] as? String ?? "")"
        }

        #expect(rows == ["groceries@home", "plants@home"])
        #expect(folder.attachments.nodes.count == 2)
    }


    @Test func hostExistsOnlyIfItsAttachmentsDoWhenPropagating() throws {
        let db = try Self.makeDatabase()
        let folder = FolderNode(name: "Home", notes: [NoteNode(title: "Groceries")])

        try folder.writeIfNotExists(db: db, with: EmptyFK(), propagate: true)
        #expect(try folder.existsOn(db: db, with: EmptyFK(), propagate: true))

        try db.run("DELETE FROM NOTE")

        #expect(try folder.existsOn(db: db, with: EmptyFK(), propagate: false))
        #expect(try !folder.existsOn(db: db, with: EmptyFK(), propagate: true))

        // The missing attachment is what makes `writeIfNotExists` write again.
        try folder.writeIfNotExists(db: db, with: EmptyFK(), propagate: true)
        #expect(try Self.notesCount(db) == 1)
    }


    @Test func attachmentsPassEveryOperationOnInOrder() throws {
        let db = try Connection(.inMemory)
        let log = RecordingNode.Log()
        let attachments = SerializableAttachments([RecordingNode("a", log: log)])
        attachments.append(RecordingNode("b", log: log))

        try attachments.writeTo(db: db, with: EmptyFK(), shouldValidateFK: true)
        #expect(try attachments.existsOn(db: db, with: EmptyFK(), propagate: false))
        try attachments.updateOn(db: db, with: EmptyFK(), propagate: true)
        try attachments.deleteDanglingReferencesOn(db: db, with: EmptyFK(), propagate: false)

        #expect(log.entries == [
            "write a EMPTY_FK validate: true", "write b EMPTY_FK validate: true",
            "exists a EMPTY_FK propagate: false", "exists b EMPTY_FK propagate: false",
            "update a EMPTY_FK propagate: true", "update b EMPTY_FK propagate: true",
            "delete a EMPTY_FK propagate: false", "delete b EMPTY_FK propagate: false",
        ])
    }


    @Test func noAttachmentsExistTrivially() throws {
        let db = try Connection(.inMemory)
        let attachments = SerializableAttachments()

        #expect(attachments.isEmpty)
        #expect(try attachments.existsOn(db: db, with: EmptyFK(), propagate: true))
    }
}
