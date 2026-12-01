import Foundation

public enum SerializableException: Error {
    case illegalArgumentException(reason: String)
    case illegalGraphStructureException(reason: String)
    case validationException(reason: String)
    case invalidForeignKeyException(reason: ForeignKey)
    /// `ZTronSchema.makeMigrations` could not bring the database schema up to date. `underlying` is the
    /// `MigrationError` or `SQLite.Result` that stopped it, when one did.
    case migrationException(reason: String, underlying: (any Error)?)
}

public enum ForeignKey: Sendable {
    case studio
    case game
    case map
    case tab
    case tool
    case gallery
    case image
}
