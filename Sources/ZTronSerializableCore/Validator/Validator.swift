import Foundation
import os

/// Contains utility validators to enforce constraints that are not trigger-checked at time of insertion.
public final class Validator: Sendable {
    /// Shared with the validators that `ZTronSerializable` adds in its own extensions of `Validator`.
    package static let logger = os.Logger(subsystem: "ZTronSerializable", category: "Validator")
    
    private init() { }
}
