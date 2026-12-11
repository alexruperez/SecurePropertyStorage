import Foundation

/// A cryptographic key that is persisted through its serialized representation instead of raw `ContiguousBytes`.
///
/// Post-quantum keys are not plain byte containers: private keys have an integrity-checked serialization and
/// Secure Enclave keys are opaque, device-bound blobs. Conforming to `StorageKeyConvertible` lets such keys be
/// used with any `DelegatedStorage` (and therefore `@Keychain`, `@Store`, `@UserDefault`, `@Singleton`, ...)
/// while keeping the existing AES-GCM encryption at rest.
public protocol StorageKeyConvertible {
    /// Serialized representation for storage. Encryption and persistence depend on the storage path used.
    var storageRepresentation: Data { get }

    /**
     Restore a key from its persisted representation.

     - Parameter storageRepresentation: Bytes previously returned by `storageRepresentation`.

     - Throws: An error from the conforming key type, including `CryptoKit` errors or `StorageKeyError` when validation fails.
     */
    init(storageRepresentation: Data) throws
}

/// Errors thrown while restoring a `StorageKeyConvertible` key.
public enum StorageKeyError: Error, Equatable {
    /// The stored representation belongs to a different key type or algorithm.
    case algorithmMismatch
    /// The stored representation has an invalid size for this key type.
    case invalidRepresentation
}
