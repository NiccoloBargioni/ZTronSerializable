import Foundation
import SQLite
import ZTronDataModel
import os

/// - `STUDIO(name, position, assetsImageName)`
/// - `PK(name)`
///
/// Its attachments receive `SerializableGameForeignKeys`, which reference this studio.
public final class SerializableStudioNode: SerializableNodeHost {
    public typealias AttachmentForeignKeys = SerializableGameForeignKeys

    @Lowercased private var name: String
    private let position: Int
    private let games: SerializableGamesRouter
    public let attachments: SerializableAttachments
    private static let logger: os.Logger = .init(subsystem: "ZTronSerializable", category: "SerializableStudioNode")
    
    public init(name: String, position: Int, games: SerializableGamesRouter, attachments: [any SerializableNode] = []) {
        self.name = name
        self.position = position
        self.games = games
        self.attachments = .init(attachments)
    }
    
    
    public func writeTo(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        guard let _ = foreignKeys as? ZTronSerializable.EmptyFK else {
            throw SerializableException.illegalArgumentException(
                reason: "Expected foreign keys of type \(String(describing: ZTronSerializable.EmptyFK.self)) in \(#function) @ \(#file) for game \(self.toString())"
            )
        }
        
        // FIXME: CURRENTLY SUPPRESSED
        /*
        let positions = self.games.router.map { $1.getPosition() }
        
        if !Validator.validatePositions(positions) {
            throw SerializableException.illegalArgumentException(
                reason: "Unable to validate positions \(String(describing: positions)) for studio \(self.toString()) with foreign keys \(foreignKeys.toString())"
            )
        }
        */

        try CRUD.insertIntoStudio(
            or: .ignore,
            for: db,
            name: self.name,
            position: self.position,
        )
        
        try self.games.router.forEach { _ , game in
            try game.writeTo(
                db: db,
                with: SerializableGameForeignKeys(studio: self.name),
                shouldValidateFK: shouldValidateFK
            )
        }

        try self.attachments.writeTo(db: db, with: SerializableGameForeignKeys(studio: self.name), shouldValidateFK: shouldValidateFK)
    }
    
    public func existsOn(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        let studioExists = try CRUD.studioExists(for: db, studio: self.name)
        
        #if DEBUG
        if studioExists {
            Self.logger.info("Studio \(self.toString()) exists on db")
        }
        #endif
        
        if studioExists && propagate {
            return try self.attachments.existsOn(db: db, with: SerializableGameForeignKeys(studio: self.name), propagate: propagate)
        }
        
        return studioExists
    }
    
    public func toString() -> String {
        return """
        STUDIO(
            name: \(self.name),
            position: \(self.position),
        )
        """
    }
    
    public func getPosition() -> Int {
        return self.position
    }
    
    
    public func deleteDanglingReferencesOn(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        guard let _ = foreignKeys as? ZTronSerializable.EmptyFK else {
            throw SerializableException.illegalArgumentException(
                reason: "Expected foreign keys of type \(String(describing: ZTronSerializable.EmptyFK.self)) in \(#function) @ \(#file) for game \(self.toString())"
            )
        }

        try self.games.deleteDanglingReferencesOn(db: db, with: SerializableGameForeignKeys(studio: self.name), propagate: propagate)
        try self.attachments.deleteDanglingReferencesOn(db: db, with: SerializableGameForeignKeys(studio: self.name), propagate: propagate)
    }
    
    
    public func updateOn(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        guard let _ = foreignKeys as? ZTronSerializable.EmptyFK else {
            throw SerializableException.illegalArgumentException(
                reason: "Expected foreign keys of type \(String(describing: ZTronSerializable.EmptyFK.self)) in \(#function) @ \(#file) for game \(self.toString())"
            )
        }

        try self.games.updateOn(db: db, with: SerializableGameForeignKeys(studio: self.name), propagate: propagate)
        try self.attachments.updateOn(db: db, with: SerializableGameForeignKeys(studio: self.name), propagate: propagate)
    }
}
