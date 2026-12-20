import Foundation

public enum SerializableException: Error {
    case illegalArgumentException(reason: String)
    case illegalGraphStructureException(reason: String)
    case validationException(reason: String)
    case invalidForeignKeyException(reason: ForeignKey)
    /// A schema migration, such as `ZTronSchema.makeMigrations`, could not bring the database schema up to date.
    /// `underlying` is the `MigrationError` or `SQLite.Result` that stopped it, when one did.
    case migrationException(reason: String, underlying: (any Error)?)
}

/// Names the entity that a foreign key failed to reference, as returned by `SerializableForeignKeys.validate(on:)`.
///
/// It is open: each module declares the names of its own entities as static members, the way `ZTronSerializable` declares
/// `.studio`, `.game`, `.map`, `.tab`, `.tool`, `.gallery` and `.image`.
///
/// ```swift
/// extension ForeignKey {
///     static let favorite = ForeignKey("favorite")
/// }
/// ```
///
/// - Note: Before `ForeignKey` was opened to extension it was an enum of the ZTron entities. A `switch` over it now needs a
/// `default` case.
public struct ForeignKey: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.init(rawValue: rawValue)
    }

    public var description: String {
        return self.rawValue
    }
}
