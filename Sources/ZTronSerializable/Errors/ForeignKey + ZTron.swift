import Foundation
import ZTronSerializableCore

/// The ZTron entities a foreign key can reference.
extension ForeignKey {
    public static let studio = ForeignKey("studio")
    public static let game = ForeignKey("game")
    public static let map = ForeignKey("map")
    public static let tab = ForeignKey("tab")
    public static let tool = ForeignKey("tool")
    public static let gallery = ForeignKey("gallery")
    public static let image = ForeignKey("image")
}
