import CryptoKit
import Foundation

// Persisted representations:
// - Software private keys: `integrityCheckedRepresentation`, which detects corruption when restored
//   (the seed-only representation cannot).
// - Public keys: `rawRepresentation`.
// - Secure Enclave private keys: an algorithm tag + the opaque `dataRepresentation`, which only works on the
//   device (and Secure Enclave) that created it. X-Wing has no Secure Enclave implementation in CryptoKit.
// Each algorithm has its own Swift type and representation validation; Secure Enclave blobs also carry an algorithm tag.

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLKEM768.PrivateKey: StorageKeyConvertible {
    /// Integrity-checked private key representation.
    public var storageRepresentation: Data { integrityCheckedRepresentation }

    /// Restore from `integrityCheckedRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(integrityCheckedRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLKEM1024.PrivateKey: StorageKeyConvertible {
    /// Integrity-checked private key representation.
    public var storageRepresentation: Data { integrityCheckedRepresentation }

    /// Restore from `integrityCheckedRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(integrityCheckedRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLDSA65.PrivateKey: StorageKeyConvertible {
    /// Integrity-checked private key representation.
    public var storageRepresentation: Data { integrityCheckedRepresentation }

    /// Restore from `integrityCheckedRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(integrityCheckedRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLDSA87.PrivateKey: StorageKeyConvertible {
    /// Integrity-checked private key representation.
    public var storageRepresentation: Data { integrityCheckedRepresentation }

    /// Restore from `integrityCheckedRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(integrityCheckedRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension XWingMLKEM768X25519.PrivateKey: StorageKeyConvertible {
    /// Integrity-checked private key representation.
    public var storageRepresentation: Data { integrityCheckedRepresentation }

    /// Restore from `integrityCheckedRepresentation`.
    ///
    /// The length is validated first: on iOS, CryptoKit traps instead of throwing when this initializer receives
    /// more than 64 bytes (observed on the iOS 27.2 simulator; macOS throws).
    ///
    /// - Throws: `StorageKeyError.invalidRepresentation` when the length is not 64 bytes.
    public init(storageRepresentation: Data) throws {
        guard storageRepresentation.count == 64 else {
            throw StorageKeyError.invalidRepresentation
        }
        try self.init(integrityCheckedRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLKEM768.PublicKey: StorageKeyConvertible {
    /// Raw public key representation.
    public var storageRepresentation: Data { rawRepresentation }

    /// Restore from `rawRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(rawRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLKEM1024.PublicKey: StorageKeyConvertible {
    /// Raw public key representation.
    public var storageRepresentation: Data { rawRepresentation }

    /// Restore from `rawRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(rawRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLDSA65.PublicKey: StorageKeyConvertible {
    /// Raw public key representation.
    public var storageRepresentation: Data { rawRepresentation }

    /// Restore from `rawRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(rawRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension MLDSA87.PublicKey: StorageKeyConvertible {
    /// Raw public key representation.
    public var storageRepresentation: Data { rawRepresentation }

    /// Restore from `rawRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(rawRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension XWingMLKEM768X25519.PublicKey: StorageKeyConvertible {
    /// Raw public key representation.
    public var storageRepresentation: Data { rawRepresentation }

    /// Restore from `rawRepresentation`.
    public init(storageRepresentation: Data) throws {
        try self.init(rawRepresentation: storageRepresentation)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SecureEnclave.MLKEM768.PrivateKey: StorageKeyConvertible {
    private static var storageTag: Data { Data("SecureEnclave.MLKEM768:".utf8) }

    /// Algorithm tag followed by the opaque, device-bound Secure Enclave key representation.
    public var storageRepresentation: Data { Self.storageTag + dataRepresentation }

    /// Restore from a tagged `dataRepresentation`.
    ///
    /// The tag is verified before calling CryptoKit, because CryptoKit traps (`try!`) when a valid Secure Enclave
    /// blob of another ML-DSA algorithm is restored with the wrong type.
    ///
    /// - Throws: `StorageKeyError.algorithmMismatch` when the tag does not match this algorithm.
    public init(storageRepresentation: Data) throws {
        guard storageRepresentation.starts(with: Self.storageTag) else {
            throw StorageKeyError.algorithmMismatch
        }
        try self.init(dataRepresentation: storageRepresentation.dropFirst(Self.storageTag.count))
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SecureEnclave.MLKEM1024.PrivateKey: StorageKeyConvertible {
    private static var storageTag: Data { Data("SecureEnclave.MLKEM1024:".utf8) }

    /// Algorithm tag followed by the opaque, device-bound Secure Enclave key representation.
    public var storageRepresentation: Data { Self.storageTag + dataRepresentation }

    /// Restore from a tagged `dataRepresentation`.
    ///
    /// The tag is verified before calling CryptoKit, because CryptoKit traps (`try!`) when a valid Secure Enclave
    /// blob of another ML-DSA algorithm is restored with the wrong type.
    ///
    /// - Throws: `StorageKeyError.algorithmMismatch` when the tag does not match this algorithm.
    public init(storageRepresentation: Data) throws {
        guard storageRepresentation.starts(with: Self.storageTag) else {
            throw StorageKeyError.algorithmMismatch
        }
        try self.init(dataRepresentation: storageRepresentation.dropFirst(Self.storageTag.count))
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SecureEnclave.MLDSA65.PrivateKey: StorageKeyConvertible {
    private static var storageTag: Data { Data("SecureEnclave.MLDSA65:".utf8) }

    /// Algorithm tag followed by the opaque, device-bound Secure Enclave key representation.
    public var storageRepresentation: Data { Self.storageTag + dataRepresentation }

    /// Restore from a tagged `dataRepresentation`.
    ///
    /// The tag is verified before calling CryptoKit, because CryptoKit traps (`try!`) when a valid Secure Enclave
    /// blob of another ML-DSA algorithm is restored with the wrong type.
    ///
    /// - Throws: `StorageKeyError.algorithmMismatch` when the tag does not match this algorithm.
    public init(storageRepresentation: Data) throws {
        guard storageRepresentation.starts(with: Self.storageTag) else {
            throw StorageKeyError.algorithmMismatch
        }
        try self.init(dataRepresentation: storageRepresentation.dropFirst(Self.storageTag.count))
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SecureEnclave.MLDSA87.PrivateKey: StorageKeyConvertible {
    private static var storageTag: Data { Data("SecureEnclave.MLDSA87:".utf8) }

    /// Algorithm tag followed by the opaque, device-bound Secure Enclave key representation.
    public var storageRepresentation: Data { Self.storageTag + dataRepresentation }

    /// Restore from a tagged `dataRepresentation`.
    ///
    /// The tag is verified before calling CryptoKit, because CryptoKit traps (`try!`) when a valid Secure Enclave
    /// blob of another ML-DSA algorithm is restored with the wrong type.
    ///
    /// - Throws: `StorageKeyError.algorithmMismatch` when the tag does not match this algorithm.
    public init(storageRepresentation: Data) throws {
        guard storageRepresentation.starts(with: Self.storageTag) else {
            throw StorageKeyError.algorithmMismatch
        }
        try self.init(dataRepresentation: storageRepresentation.dropFirst(Self.storageTag.count))
    }
}
