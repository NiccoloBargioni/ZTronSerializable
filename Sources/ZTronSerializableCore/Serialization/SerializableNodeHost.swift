import Foundation
import SQLite

/// A node that serializes, along with its own row and subtree, nodes attached to it from outside the module that defines it.
///
/// This is how a package hooks its own tables into a tree it does not own: it defines a `SerializableNode` for its table and
/// attaches it to the node whose row the table references. In `ZTronSerializable`, studios, games, maps, tabs, tools,
/// galleries, images and videos are hosts.
///
/// A host passes every operation on to its attachments, after its own work, with `AttachmentForeignKeys`: foreign keys
/// that reference the host's own row.
///
/// - `writeTo` writes the attachments after the host's row and subtree, so they can reference either.
/// - `existsOn` with `propagate == true` also requires every attachment to exist, checked with `propagate == true`. With
///   `propagate == false` only the host is checked, as for its own subtree.
/// - `deleteDanglingReferencesOn` and `updateOn` reach every attachment, with the `propagate` flag the host received: each
///   attachment decides how deep to go.
///
/// ```swift
/// tool.attach(SolverStateNode(...)) // receives SerializableToolNode.AttachmentForeignKeys
/// ```
public protocol SerializableNodeHost: SerializableNode {
    /// The foreign keys this host passes to its attachments. They reference the host's own row.
    associatedtype AttachmentForeignKeys: SerializableForeignKeys

    /// The nodes attached to this one.
    var attachments: SerializableAttachments { get }
}

extension SerializableNodeHost {
    /// Attaches `node` to this host: from now on every operation on the host reaches `node` too, with
    /// `AttachmentForeignKeys`.
    public func attach(_ node: any SerializableNode) {
        self.attachments.append(node)
    }
}


/// The nodes attached to a `SerializableNodeHost`, in the order they were attached.
///
/// It is a node itself: every operation reaches each attached node in turn, with the same foreign keys, so it can also
/// group sibling nodes that share their foreign keys.
public final class SerializableAttachments: SerializableNode {
    public private(set) var nodes: [any SerializableNode]

    public init(_ nodes: [any SerializableNode] = []) {
        self.nodes = nodes
    }

    public var isEmpty: Bool {
        return self.nodes.isEmpty
    }

    public func append(_ node: any SerializableNode) {
        self.nodes.append(node)
    }

    public func writeTo(db: Connection, with foreignKeys: any SerializableForeignKeys, shouldValidateFK: Bool) throws {
        for node in self.nodes {
            try node.writeTo(db: db, with: foreignKeys, shouldValidateFK: shouldValidateFK)
        }
    }

    /// - Returns: `true` if every attached node exists on `db`, which is the case when there is none.
    public func existsOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws -> Bool {
        for node in self.nodes {
            if !(try node.existsOn(db: db, with: foreignKeys, propagate: propagate)) {
                return false
            }
        }

        return true
    }

    public func deleteDanglingReferencesOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        for node in self.nodes {
            try node.deleteDanglingReferencesOn(db: db, with: foreignKeys, propagate: propagate)
        }
    }

    public func updateOn(db: Connection, with foreignKeys: any SerializableForeignKeys, propagate: Bool) throws {
        for node in self.nodes {
            try node.updateOn(db: db, with: foreignKeys, propagate: propagate)
        }
    }

    public func toString() -> String {
        return "ATTACHMENTS(\(self.nodes.map { $0.toString() }.joined(separator: ", ")))"
    }
}
