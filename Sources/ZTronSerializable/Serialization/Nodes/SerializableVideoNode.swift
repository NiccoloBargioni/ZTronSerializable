import Foundation
import SQLite
import ZTronDataModel

/// Its attachments receive `SerializableImageOverlayForeignKeys`, which reference this video: it is a visual media like
/// images, identified by its name in the gallery.
public class SerializableVideoNode: SerializableVisualMediaNode, SerializableNodeHost {
    public typealias AttachmentForeignKeys = SerializableImageOverlayForeignKeys

    private let name: String
    private let `extension`: String
    private let description: String
    private let position: Int
    private let searchLabel: String?
    public let attachments: SerializableAttachments

    public init(
        name: String,
        extension: String,
        description: String,
        position: Int,
        searchLabel: String? = nil,
        attachments: [any SerializableNode] = []
    ) {
        self.name = name
        self.extension = `extension`
        self.description = description
        self.position = position
        self.searchLabel = searchLabel
        self.attachments = .init(attachments)
    }
    
    public func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool = false) throws {
        guard let foreignKeys = foreignKeys as? SerializableImageForeignKeys else {
            throw SerializableException.illegalArgumentException(
                reason: "foreignKeys expected to be of type SerializableImageForeignKeys in \(#function) on type \(#file)"
            )
        }
        
        if shouldValidateFK {
            let firstInvalidFK = try foreignKeys.validate(on: db)
            
            if let firstInvalidFK = firstInvalidFK {
                throw SerializableException.invalidForeignKeyException(reason: firstInvalidFK)
            }
        }
                        
        try CRUD.insertIntoVisualMedia(
            or: .ignore,
            for: db,
            type: .video,
            format: self.extension,
            name: self.name,
            description: self.description,
            position: self.position,
            searchLabel: self.searchLabel,
            game: foreignKeys.getGame(),
            map: foreignKeys.getMap(),
            tab: foreignKeys.getTab(),
            tool: foreignKeys.getTool(),
            gallery: foreignKeys.getGallery()
        )
        
        try self.attachments.writeTo(db: db, with: SerializableImageOverlayForeignKeys(image: self.name, imageFK: foreignKeys), shouldValidateFK: shouldValidateFK)
    }
    
    public func existsOn(db: Connection, with foreignKeys: SerializableForeignKeys, propagate: Bool) throws -> Bool {
        guard let foreignKeys = foreignKeys as? SerializableImageForeignKeys else {
            throw SerializableException.illegalArgumentException(
                reason: "foreignKeys expected to be of type SerializableImageForeignKeys in \(#function) on type \(#file)"
            )
        }

        let videoExists = try CRUD.videoExists(
            for: db,
            image: self.name,
            game: foreignKeys.getGame(),
            map: foreignKeys.getMap(),
            tab: foreignKeys.getTab(),
            tool: foreignKeys.getTool(),
            gallery: foreignKeys.getGallery()
        )
        
        if videoExists && propagate {
            return try self.attachments.existsOn(db: db, with: SerializableImageOverlayForeignKeys(image: self.name, imageFK: foreignKeys), propagate: propagate)
        }
        
        return videoExists
    }
    
    public func getName() -> String {
        return self.name
    }
    
    public func getDescription() -> String {
        return self.description
    }
    
    public func getPosition() -> Int {
        return self.position
    }
    
    public func getExtension() -> String {
        return self.extension
    }
    
    public func getSearchLabel() -> String? {
        return self.searchLabel
    }
    
    public func toString() -> String {
        return """
            VIDEO(
                name: \(self.name),
                extension: \(self.extension),
                description: \(self.description),
                position: \(self.position),
                searchLabel: \(String(describing: self.searchLabel))
            )
        """
    }
    
    
    /// - Note: At the time no cleanup is necessary for video nodes, other than what their attachments do.
    public func deleteDanglingReferencesOn(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        guard let foreignKeys = foreignKeys as? SerializableImageForeignKeys else {
            throw SerializableException.illegalArgumentException(
                reason: "foreignKeys expected to be of type SerializableImageForeignKeys in \(#function) on type \(#file)"
            )
        }
        
        try self.attachments.deleteDanglingReferencesOn(db: db, with: SerializableImageOverlayForeignKeys(image: self.name, imageFK: foreignKeys), propagate: propagate)
    }
    
    /// - Note: At the time no update is necessary for video nodes, other than what their attachments do.
    public func updateOn(db: SQLite.Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        guard let foreignKeys = foreignKeys as? SerializableImageForeignKeys else {
            throw SerializableException.illegalArgumentException(
                reason: "foreignKeys expected to be of type SerializableImageForeignKeys in \(#function) on type \(#file)"
            )
        }
        
        try self.attachments.updateOn(db: db, with: SerializableImageOverlayForeignKeys(image: self.name, imageFK: foreignKeys), propagate: propagate)
    }

}
