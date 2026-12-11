import CryptoKit
import Foundation
import Storage

extension SymmetricKey: StorageData {
    /**
     Create a `SymmetricKey`.

     - Parameter bytes: `StorageData` of `SymmetricKey`.

     - Throws: `CipherError` errors.
     */
    public init(bytes: some StorageData) throws {
        self.init(data: bytes)
    }

    /**
     Load a symmetric key from Keychain, or generate and store a new 256-bit key when the item is missing.

     Keychain items default to `kSecAttrAccessibleWhenUnlocked` with synchronization disabled.
     If Keychain access fails, this method falls back to a newly generated, unpersisted key instead of throwing.
     The fallback key cannot decrypt values encrypted with a different key, and values encrypted with it may
     become unreadable when the temporary key is lost. Supply your own symmetric key to the storage initializer
     when your application requires explicit key-lifecycle or failure handling.
     */
    public static func generate(key: String = "SecurePropertyStorage.SymmetricKey",
                                accessible: CFString = kSecAttrAccessibleWhenUnlocked,
                                accessGroup: String? = nil,
                                synchronizable: Bool = false,
                                secClass: CFString = kSecClassGenericPassword) -> SymmetricKey {
        let keychainStorage = KeychainStorageDelegate()
        do {
            guard let symmetricKey: SymmetricKey = try keychainStorage.read(key: key,
                                                                            accessGroup: accessGroup,
                                                                            synchronizable: synchronizable,
                                                                            secClass: secClass) else {
                let symmetricKey = SymmetricKey(size: .bits256)
                try keychainStorage.store(symmetricKey,
                                          key: key,
                                          accessible: accessible,
                                          accessGroup: accessGroup,
                                          synchronizable: synchronizable,
                                          secClass: secClass)
                return symmetricKey
            }
            return symmetricKey
        } catch {
            if let error = error as? KeychainError {
                print(error.description)
            } else {
                assertionFailure(error.localizedDescription)
            }
            return SymmetricKey(size: .bits256)
        }
    }
}
