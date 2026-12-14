# Security Policy

## Supported Versions

The following table lists the versions of SecurePropertyStorage that are currently supported with security updates.

Use the latest stable release for new integrations. Post-quantum key storage was introduced in 1.0.0; earlier versions cannot restore these key types.

| Version | Security updates |
| ------- | ---------------- |
| 1.1.x | Supported |
| Earlier versions | Upgrade to the latest stable release |

## Reporting a Vulnerability

Report suspected vulnerabilities privately through [GitHub Security Advisories](https://github.com/alexruperez/SecurePropertyStorage/security/advisories). Include affected versions, preconditions and observed impact.

> [!IMPORTANT]  
> Please note that we had a known vulnerability in versions prior to 0.4.0. This issue was related to key recovery attacks on GCM, as detailed in this [Elttam blog post](https://www.elttam.com/blog/key-recovery-attacks-on-gcm/#content). This vulnerability has been addressed in versions 0.4.0 and later. For more information, see the related [GitHub issue #13](https://github.com/alexruperez/SecurePropertyStorage/issues/13).

Thank you for helping us keep SecurePropertyStorage secure!

## Storage protection and key management

- The default `@UserDefault`, `@Keychain` and `@Singleton` storages hash entry names (`StoreKey`) with SHA-512 and encrypt and authenticate serialized values with AES-GCM. A `StoreKey` is an entry identifier, not a cryptographic key. Hashing names does not make predictable identifiers secret.
- `SymmetricKey.loadOrGenerate()` loads the persisted key or creates and persists a new 256-bit key. This throwing API retains existing valid AES keys and reports invalid key data. `UserDefaultsStorage.standard`, `UserDefaultsStorage.withKeychainKey()` and the default `KeychainStorage` initializer retry after Keychain failure and report read and write errors through `errorClosure`, when configured. An ordinary write through these built-in paths leaves an existing entry in place when it cannot be authenticated. Authentication failure during replacement reports `StorageError.existingEntryCannotBeAuthenticated`. Consult the [recovery instructions](README.md#recovering-unreadable-entries) before resetting a value.
- The deprecated `SymmetricKey.generate()` and `UserDefaultsStorage(authenticationTag:)` convenience initializer can still use an unpersisted key after a Keychain failure. Use the throwing key API, `UserDefaultsStorage.withKeychainKey()`, or an explicitly managed key. A temporary key cannot decrypt values encrypted with a different key, and values sealed with it may become unreadable once it is lost.
- AES-GCM authenticates the sealed bytes and configured additional data. The default format does not bind entries to their names. The opt-in `.bound` format authenticates each entry name and rejects the legacy format. `.migrateLegacy` retains legacy reads while the app explicitly migrates entries and must be discontinued when strict name binding is required. Neither format detects replay of a previous value stored under the same name. The sealed size also reflects plaintext length. Applications requiring freshness or trusted entry identity must enforce those properties outside the backing store.
- `KeychainStorage` item attributes and the symmetric encryption key are configured separately. Changing a storage item's accessibility, access group or synchronization does not reconfigure its encryption key. Applications needing custom key management should supply and retain their own symmetric key.
- `@Singleton` holds encrypted values in memory; they do not survive process termination. `@Inject` holds dependency instances in memory without serializing or encrypting them.
- Low-level delegates expose backing data directly and do not add `DelegatedStorage` encryption or name hashing. The deprecated low-level UserDefaults overloads still access backing bytes directly, including when called through generic `Storage` code. Deprecation warnings apply to the concrete `UserDefaultsStorage` API. Use `readEncryptedData` and `setEncryptedData` for sensitive data, or the explicitly named raw methods for unencrypted backing data.
- `object(forKey:)` uses `NSKeyedUnarchiver` with `requiresSecureCoding = false`. An archived class conforming to `NSSecureCoding` does not change that decoding policy. Use `secureObject(ofClasses:forKey:)` for archived object graphs with a known allowlist, or use the `Codable` wrappers for explicitly typed models.

## Post-quantum key storage: scope and limitations

- SecurePropertyStorage persists CryptoKit ML-KEM, ML-DSA and X-Wing keys; CryptoKit provides their cryptographic operations. Post-quantum key support requires Apple OS versions 26.0 or later and does not change existing deployment targets or the AES-GCM storage format.
- Persisting a post-quantum key does not make an application post-quantum secure. Security also depends on the protocol, peers, key lifecycle and surrounding system. The library does not use RSA for storage encryption.
- Software private keys use `integrityCheckedRepresentation`; public keys use `rawRepresentation`. Validation depends on the CryptoKit algorithm and representation. Representations remain sensitive data, and validation is not a substitute for authenticated storage.
- Keys stored through property wrappers or `DelegatedStorage` receive the configured AES-GCM protection. The standalone X-Wing and ML-DSA-65 `loadOrGenerate()` helpers store their representation directly in Keychain, without this additional encryption or entry-name hashing. Their Keychain accounts are separate from property-wrapper entries.
- Software keys remain exportable representations protected by the configured storage and OS access controls. `SecureEnclave.*` keys use opaque, device-bound representations; their hardware protection comes from Secure Enclave. Losing a representation can make its key unavailable, and it cannot be migrated to another device.
- Keychain items default to `kSecAttrAccessibleWhenUnlocked` with synchronization disabled. Keep synchronization disabled for device-bound Secure Enclave keys.
- ML-KEM decapsulation uses implicit rejection: a tampered ciphertext can produce a different shared secret rather than an error. Authenticate the exchange at protocol level.
- The X-Wing and ML-DSA-65 `loadOrGenerate()` helpers throw on Keychain or representation-validation failure and do not replace an existing stored item on failure. They do not use the temporary-key fallback of `SymmetricKey.generate()`.
- Crypto-agility requires explicit algorithm choices and a migration plan for stored keys and protocols. Selecting another Swift type does not convert an existing key or guarantee protection against future attacks.
