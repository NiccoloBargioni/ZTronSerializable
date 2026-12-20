// ZTronSerializable was a single module before the protocols that open it to extension moved to their own product,
// ZTronSerializableCore. Re-exporting them keeps `import ZTronSerializable` enough for apps that use `SerializableNode`,
// `SerializableForeignKeys`, `SerializableException` and `Validator.validatePositions`, and keeps names such as
// `ZTronSerializable.EmptyFK` resolving.
@_exported import ZTronSerializableCore
