import CryptoKit
import Foundation
import Storage

// Post-quantum defaults for asymmetric keys, mirroring `SymmetricKey.generate(...)`.
//
// The library itself never used RSA or any other classical asymmetric algorithm. For apps that need an asymmetric key
// pair, these helpers make a post-quantum algorithm the library's default: X-Wing (hybrid ML-KEM-768 + X25519) for key
// encapsulation and ML-DSA-65 for signatures. They are also the crypto-agility entry point: the algorithm is part of
// the Swift type, so moving to another one (e.g. ML-KEM-1024 / ML-DSA-87) is an explicit, compile-checked change.
//
// Unlike `SymmetricKey.generate`, they never fall back to an ephemeral key: if the Keychain fails or the stored value
// is corrupted, they throw and leave the stored item untouched, so a key is never silently replaced.

private func loadOrGenerateKey<Key: StorageKeyConvertible>(key: String,
                                                           accessible: CFString,
                                                           accessGroup: String?,
                                                           synchronizable: Bool,
                                                           generate: () throws -> Key) throws -> Key {
    let keychainStorage = KeychainStorageDelegate()
    if let stored: Data = try keychainStorage.read(key: key,
                                                   accessGroup: accessGroup,
                                                   synchronizable: synchronizable) {
        return try Key(storageRepresentation: stored)
    }
    let generated = try generate()
    try keychainStorage.store(generated.storageRepresentation,
                              key: key,
                              accessible: accessible,
                              accessGroup: accessGroup,
                              synchronizable: synchronizable)
    return generated
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
public extension XWingMLKEM768X25519.PrivateKey {
    /**
     Load the default post-quantum (hybrid) key-encapsulation key from the keychain, generating and storing it
     the first time.

     The serialized representation is stored directly in Keychain under the supplied account name, without
     `DelegatedStorage` encryption or entry-name hashing. This entry is separate from `@Keychain` property values;
     it does not replace the symmetric key used to encrypt those values.

     - Parameter key: Keychain account name.
     - Parameter accessible: When the keychain item is accessible.
     - Parameter accessGroup: Access group where the key is in.
     - Parameter synchronizable: Whether the key can be synchronized. Defaults to `false`.

     - Throws: `KeychainError` on Keychain failure, or a representation-validation error from CryptoKit or `StorageKeyError`.
       The stored item is never replaced on failure.
     */
    static func loadOrGenerate(key: String = "SecurePropertyStorage.XWingMLKEM768X25519.PrivateKey",
                               accessible: CFString = kSecAttrAccessibleWhenUnlocked,
                               accessGroup: String? = nil,
                               synchronizable: Bool = false) throws -> Self {
        try loadOrGenerateKey(key: key,
                              accessible: accessible,
                              accessGroup: accessGroup,
                              synchronizable: synchronizable) { try Self.generate() }
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
public extension MLDSA65.PrivateKey {
    /**
     Load the default post-quantum signing key from the keychain, generating and storing it the first time.

     The serialized representation is stored directly in Keychain under the supplied account name, without
     `DelegatedStorage` encryption or entry-name hashing. This entry is separate from `@Keychain` property values;
     it does not replace the symmetric key used to encrypt those values.

     - Parameter key: Keychain account name.
     - Parameter accessible: When the keychain item is accessible.
     - Parameter accessGroup: Access group where the key is in.
     - Parameter synchronizable: Whether the key can be synchronized. Defaults to `false`.

     - Throws: `KeychainError` on Keychain failure, or a representation-validation error from CryptoKit or `StorageKeyError`.
       The stored item is never replaced on failure.
     */
    static func loadOrGenerate(key: String = "SecurePropertyStorage.MLDSA65.PrivateKey",
                               accessible: CFString = kSecAttrAccessibleWhenUnlocked,
                               accessGroup: String? = nil,
                               synchronizable: Bool = false) throws -> Self {
        try loadOrGenerateKey(key: key,
                              accessible: accessible,
                              accessGroup: accessGroup,
                              synchronizable: synchronizable) { try Self() }
    }
}
