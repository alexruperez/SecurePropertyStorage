import CryptoKit
import Foundation

/// Error closure to handle `StorageDelegate` errors.
public typealias StorageErrorClosure = (Error) -> Void

/// Errors reported by `DelegatedStorage`.
public enum StorageError: Error, Equatable {
    /// The storage has no symmetric key, so values can't be sealed or opened.
    case missingSymmetricKey
    /// The configured symmetric key is not a valid AES key size.
    case invalidSymmetricKeySize
    /// Replacement was refused because the existing entry could not be authenticated with this configuration.
    case existingEntryCannotBeAuthenticated
    /// Strict name binding requires the entry to be migrated before use.
    case legacyEntryRequiresMigration
    /// A legacy writer cannot replace an entry written in a name-bound format.
    case entryRequiresBoundAuthentication
    /// The entry uses an unsupported version of the name-bound envelope.
    case unsupportedEntryFormat
    /// A sealed box could not be represented in the persisted combined form.
    case unavailableCombinedRepresentation
    /// A backing entry exists but does not contain a sealed byte representation.
    case invalidBackingRepresentation
    /// Explicit migration requires a storage configured with `.migrateLegacy`.
    case entryMigrationRequiresMigrationMode
}

/// Selects how entry names are authenticated by the encrypted storage format.
public enum EntryAuthentication: Sendable, Equatable {
    /// Keep the existing format and its original additional authenticated data.
    case legacy
    /// Read and write name-bound entries. Legacy entries must be migrated explicitly first.
    case bound
    /// Read legacy entries and write name-bound entries. Use only during migration.
    case migrateLegacy
}

/// Storage that hashes entry names with SHA-512 and encrypts and authenticates serialized values with AES-GCM.
///
/// Encryption uses the supplied symmetric key. The delegate receives hashed names and sealed representations;
/// calling a delegate directly does not apply this encryption or hashing. Post-quantum key conformances extend
/// the representations this storage can persist without changing the symmetric encryption format.
open class DelegatedStorage: Storage {
    /// `StorageDelegate` that stores `StorageData`.
    public let delegate: StorageDelegate?
    private var symmetricKey: SymmetricKey?
    private var symmetricKeyProvider: (() throws -> SymmetricKey)?
    private let authenticationTag: Data?
    private var entryAuthentication = EntryAuthentication.legacy
    private static let envelopeMagic = Data("SecurePropStore!".utf8)
    private static let envelopeVersion: UInt8 = 1
    private static let boundKeyContext = Data("SecurePropertyStorage:entry-encryption:v1".utf8)

    // A generic write may fall back to Codable if archiving fails. The marker is scoped
    // to the synchronous call on this storage so the open object setter remains usable.
    private var objectKeyWithFallback: StoreKey?
    /// Error closure to handle encryption, decoding and `StorageDelegate` errors.
    open var errorClosure: StorageErrorClosure?

    /**
     Create a `DelegatedStorage`.

     - Parameter delegate: `StorageDelegate` that stores `StorageData`.
     - Parameter symmetricKey: A cryptographic key used to seal the message. Without it, values can't be stored or
       read: those operations report `StorageError.missingSymmetricKey` and leave stored values untouched.
     - Parameter authenticationTag: Custom additional `Data` to be authenticated.
     - Parameter errorClosure: Closure to handle encryption, decoding and `StorageDelegate` errors.
     */
    public init(_ delegate: StorageDelegate? = nil,
                symmetricKey: SymmetricKey? = nil,
                authenticationTag: Data? = nil,
                errorClosure: StorageErrorClosure? = nil) {
        self.delegate = delegate
        self.symmetricKey = symmetricKey
        symmetricKeyProvider = nil
        self.authenticationTag = authenticationTag
        self.errorClosure = errorClosure
    }

    /// Create storage that resolves its symmetric key on demand. A successful load is cached;
    /// failures are reported by storage operations and retried on subsequent access.
    public convenience init(_ delegate: StorageDelegate,
                            symmetricKeyProvider: @escaping () throws -> SymmetricKey,
                            authenticationTag: Data? = nil,
                            errorClosure: StorageErrorClosure? = nil) {
        self.init(delegate, authenticationTag: authenticationTag, errorClosure: errorClosure)
        self.symmetricKeyProvider = symmetricKeyProvider
    }

    /// Create storage with an explicit name-binding or migration policy.
    public convenience init(_ delegate: StorageDelegate,
                            symmetricKey: SymmetricKey,
                            entryAuthentication: EntryAuthentication,
                            authenticationTag: Data? = nil,
                            errorClosure: StorageErrorClosure? = nil) {
        self.init(delegate, symmetricKey: symmetricKey, authenticationTag: authenticationTag, errorClosure: errorClosure)
        self.entryAuthentication = entryAuthentication
    }

    /// Create storage with a deferred key and an explicit name-binding or migration policy.
    public convenience init(_ delegate: StorageDelegate,
                            symmetricKeyProvider: @escaping () throws -> SymmetricKey,
                            entryAuthentication: EntryAuthentication,
                            authenticationTag: Data? = nil,
                            errorClosure: StorageErrorClosure? = nil) {
        self.init(delegate, symmetricKeyProvider: symmetricKeyProvider,
                  authenticationTag: authenticationTag, errorClosure: errorClosure)
        self.entryAuthentication = entryAuthentication
    }

    private func resolvedSymmetricKey() throws -> SymmetricKey {
        let key: SymmetricKey
        if let symmetricKey {
            key = symmetricKey
        } else if let symmetricKeyProvider {
            key = try symmetricKeyProvider()
        } else {
            throw StorageError.missingSymmetricKey
        }
        guard [128, 192, 256].contains(key.bitCount) else { throw StorageError.invalidSymmetricKeySize }
        symmetricKey = key
        return key
    }

    open func register(defaults registrationDictionary: [StoreKey: Any]) {
        guard let delegate else {
            for (key, value) in registrationDictionary {
                if (data(forKey: key) as Data?) == nil { set(value, forKey: key) }
            }
            return
        }
        for (key, value) in registrationDictionary {
            registerIfMissing(key, in: delegate) { set(value, forKey: key) }
        }
    }

    open func register(encodable: Encodable, forKey key: StoreKey) {
        guard let delegate else { return }
        registerIfMissing(key, in: delegate) { set(encodable: encodable, forKey: key) }
    }

    private func registerIfMissing(_ key: StoreKey, in delegate: StorageDelegate, write: () -> Void) {
        reportErrors {
            let existing: Data? = try delegate.data(forKey: hash(key))
            if existing == nil { write() }
        }
    }

    open func value<V>(forKey key: StoreKey) -> V? {
        do {
            if let keyType = V.self as? StorageKeyConvertible.Type {
                guard let data: Data = data(forKey: key) else {
                    return nil
                }
                return try keyType.init(storageRepresentation: data) as? V
            }
            return try object(forKey: key) as? V
        } catch {
            errorClosure?(error)
            return nil
        }
    }

    /**
     Returns the `NSCoding` conforming object associated with the specified `StoreKey`.

     - Parameter key: A `StoreKey` in storage.
     */
    open func object(forKey key: StoreKey) throws -> Any? {
        guard let data: Data = data(forKey: key) else {
            return nil
        }
        // Equivalent to the deprecated `unarchiveTopLevelObjectWithData(_:)`: the archived object graph
        // may contain arbitrary classes, so secure coding can't be enforced here.
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.requiresSecureCoding = false
        defer { unarchiver.finishDecoding() }
        return try unarchiver.decodeTopLevelObject(forKey: NSKeyedArchiveRootObjectKey)
    }

    /// Decode an archived object using an explicit allowlist of classes. The list must include
    /// the allowed classes used anywhere in the object graph. The original object API remains
    /// available for existing archives whose classes do not implement `NSSecureCoding`.
    public func secureObject(ofClasses classes: [AnyClass], forKey key: StoreKey) throws -> Any? {
        guard let data: Data = data(forKey: key) else { return nil }
        return try NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data)
    }

    open func decodable<D: Decodable>(forKey key: StoreKey) -> D? {
        do {
            guard let data: Data = data(forKey: key) else {
                return nil
            }
            return try data.decode(D.self)
        } catch {
            errorClosure?(error)
            return nil
        }
    }

    open func string(forKey key: StoreKey) -> String? {
        guard let data: Data = data(forKey: key),
              let string = String(data) else {
            return nil
        }
        return string
    }

    open func array(forKey key: StoreKey) -> [Any]? {
        value(forKey: key)
    }

    open func set(forKey key: StoreKey) -> Set<AnyHashable>? {
        value(forKey: key)
    }

    open func dictionary(forKey key: StoreKey) -> [String: Any]? {
        value(forKey: key)
    }

    open func stringArray(forKey key: StoreKey) -> [String]? {
        value(forKey: key)
    }

    open func integer(forKey key: StoreKey) -> Int {
        guard let data: Data = data(forKey: key),
              let integer = Int(data) else {
            return 0
        }
        return integer
    }

    open func float(forKey key: StoreKey) -> Float {
        guard let data: Data = data(forKey: key),
              let float = Float(data) else {
            return 0
        }
        return float
    }

    open func double(forKey key: StoreKey) -> Double {
        guard let data: Data = data(forKey: key),
              let double = Double(data) else {
            return 0
        }
        return double
    }

    open func bool(forKey key: StoreKey) -> Bool {
        guard let data: Data = data(forKey: key),
              let bool = Bool(data) else {
            return false
        }
        return bool
    }

    open func url(forKey key: StoreKey) -> URL? {
        guard let data: Data = data(forKey: key) else {
            return nil
        }
        return URL(dataRepresentation: data, relativeTo: nil)
    }

    open func data<D: StorageData>(forKey key: StoreKey) -> D? {
        do {
            return try readAuthenticatedData(forKey: key) as? D
        } catch {
            errorClosure?(error)
            return nil
        }
    }

    /// Open a stored entry. Returns `nil` only when there is no entry, and throws when
    /// the backing store, key provider, or authenticated decryption fails.
    public func readAuthenticatedData(forKey key: StoreKey) throws -> Data? {
        let entryName = hash(key)
        guard let data: Data = try delegate?.data(forKey: entryName) else { return nil }
        return try openSealedData(data, entryName: entryName, using: resolvedSymmetricKey())
    }

    private func openSealedData(_ data: Data, entryName: String, using symmetricKey: SymmetricKey) throws -> Data {
        if entryAuthentication != .legacy, data.starts(with: Self.envelopeMagic) {
            let envelope = data.dropFirst(Self.envelopeMagic.count)
            guard envelope.first == Self.envelopeVersion else {
                throw StorageError.unsupportedEntryFormat
            }
            let sealedBox = try AES.GCM.SealedBox(combined: envelope.dropFirst())
            return try AES.GCM.open(sealedBox, using: boundKey(from: symmetricKey), authenticating: boundAAD(entryName))
        }
        guard entryAuthentication != .bound else { throw StorageError.legacyEntryRequiresMigration }
        let sealedBox = try AES.GCM.SealedBox(combined: data)
        if let authenticationTag {
            return try AES.GCM.open(sealedBox, using: symmetricKey, authenticating: authenticationTag)
        }
        return try AES.GCM.open(sealedBox, using: symmetricKey)
    }

    private func boundKey(from symmetricKey: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: symmetricKey, info: Self.boundKeyContext, outputByteCount: 32)
    }

    private func boundAAD(_ entryName: String) -> Data {
        // The SHA-512 entry name has a fixed length. The remaining bytes are caller-supplied AAD.
        Self.envelopeMagic + Data([Self.envelopeVersion]) + Data(entryName.utf8) + (authenticationTag ?? Data())
    }

    private func seal(_ bytes: Data, entryName: String, using symmetricKey: SymmetricKey) throws -> Data {
        let box: AES.GCM.SealedBox
        if entryAuthentication != .legacy {
            box = try AES.GCM.seal(bytes, using: boundKey(from: symmetricKey), authenticating: boundAAD(entryName))
        } else if let authenticationTag {
            box = try AES.GCM.seal(bytes, using: symmetricKey, authenticating: authenticationTag)
        } else {
            box = try AES.GCM.seal(bytes, using: symmetricKey)
        }
        guard let combined = box.combined else { throw StorageError.unavailableCombinedRepresentation }
        if entryAuthentication == .legacy { return combined }
        return Self.envelopeMagic + Data([Self.envelopeVersion]) + combined
    }

    /// Authenticate and re-seal one legacy entry under its original name while in `.migrateLegacy`.
    /// Returns `false` when the entry is missing or is already bound. Quiesce other writers while
    /// migrating a shared backend. A failed authentication leaves the entry untouched.
    @discardableResult
    public func migrateEntry(forKey key: StoreKey) throws -> Bool {
        guard entryAuthentication == .migrateLegacy else { throw StorageError.entryMigrationRequiresMigrationMode }
        let entryName = hash(key)
        guard let delegate, let data: Data = try delegate.data(forKey: entryName) else { return false }
        let key = try resolvedSymmetricKey()
        let plaintext = try openSealedData(data, entryName: entryName, using: key)
        guard !data.starts(with: Self.envelopeMagic) else { return false }
        try delegate.set(try seal(plaintext, entryName: entryName, using: key), forKey: entryName)
        return true
    }

    open func set(_ value: Int, forKey key: StoreKey) {
        reportErrors { try set(value.data, forKey: key) }
    }

    open func set(_ value: Float, forKey key: StoreKey) {
        reportErrors { try set(value.data, forKey: key) }
    }

    open func set(_ value: Double, forKey key: StoreKey) {
        reportErrors { try set(value.data, forKey: key) }
    }

    open func set(_ value: Bool, forKey key: StoreKey) {
        reportErrors { try set(value.data, forKey: key) }
    }

    open func set(_ url: URL?, forKey key: StoreKey) {
        reportErrors { try set(url?.dataRepresentation, forKey: key) }
    }

    open func set(_ string: String, forKey key: StoreKey) {
        reportErrors { try set(string.data, forKey: key) }
    }

    open func set(_ value: (some Any)?, forKey key: StoreKey) {
        reportErrors {
            if let storageKey = value as? StorageKeyConvertible {
                try set(storageKey.storageRepresentation, forKey: key)
            } else {
                let previousKey = objectKeyWithFallback
                objectKeyWithFallback = key
                defer { objectKeyWithFallback = previousKey }
                try set(object: value, forKey: key)
            }
        }
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `NSCoding` conforming object.

     - Parameter value: `NSCoding` conforming object.
     - Parameter key: The `StoreKey` with which to associate the value.
     */
    open func set(object: Any?, forKey key: StoreKey) throws {
        guard let object else {
            remove(forKey: key)
            return
        }
        let previousKey = objectKeyWithFallback
        objectKeyWithFallback = nil
        defer { objectKeyWithFallback = previousKey }
        let data: Data
        do {
            data = try NSKeyedArchiver.archivedData(withRootObject: object,
                                                   requiringSecureCoding: object is NSSecureCoding)
        } catch {
            guard previousKey == key, let encodable = object as? Encodable else { throw error }
            set(encodable: encodable, forKey: key)
            return
        }
        try set(data, forKey: key)
    }

    open func set(encodable: Encodable?, forKey key: StoreKey) {
        guard let encodable else {
            remove(forKey: key)
            return
        }
        do {
            let data = try encodable.encode()
            try set(data, forKey: key)
        } catch {
            errorClosure?(error)
        }
    }

    open func set(_ data: (some StorageData)?, forKey key: StoreKey) throws {
        guard let bytes = data else {
            remove(forKey: key)
            return
        }
        let symmetricKey = try resolvedSymmetricKey()
        let entryName = hash(key)
        if let existing: Data = try delegate?.data(forKey: entryName) {
            if entryAuthentication == .legacy, existing.starts(with: Self.envelopeMagic) {
                throw StorageError.entryRequiresBoundAuthentication
            }
            if symmetricKeyProvider != nil || entryAuthentication != .legacy {
                do {
                    _ = try openSealedData(existing, entryName: entryName, using: symmetricKey)
                } catch CryptoKitError.authenticationFailure {
                    throw StorageError.existingEntryCannotBeAuthenticated
                }
            }
        }
        try delegate?.set(try seal(bytes.data, entryName: entryName, using: symmetricKey), forKey: entryName)
    }

    open func remove(forKey key: StoreKey) {
        do {
            try delegate?.remove(forKey: hash(key))
        } catch {
            errorClosure?(error)
        }
    }

    /// Hash `StoreKey` using SHA-512.
    public func hash(_ key: StoreKey) -> String {
        SHA512.hash(string: key)
    }

    /// Run a throwing storage operation and report its error through `errorClosure`.
    private func reportErrors(_ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            errorClosure?(error)
        }
    }
}
