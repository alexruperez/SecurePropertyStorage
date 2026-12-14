import CryptoKit
import Foundation

/// Error closure to handle `StorageDelegate` errors.
public typealias StorageErrorClosure = (Error) -> Void

/// Errors reported by `DelegatedStorage`.
public enum StorageError: Error, Equatable {
    /// The storage has no symmetric key, so values can't be sealed or opened.
    case missingSymmetricKey
}

/// Storage that hashes entry names with SHA-512 and encrypts and authenticates serialized values with AES-GCM.
///
/// Encryption uses the supplied symmetric key. The delegate receives hashed names and sealed representations;
/// calling a delegate directly does not apply this encryption or hashing. Post-quantum key conformances extend
/// the representations this storage can persist without changing the symmetric encryption format.
open class DelegatedStorage: Storage {
    /// `StorageDelegate` that stores `StorageData`.
    public let delegate: StorageDelegate?
    private let symmetricKey: SymmetricKey?
    private let authenticationTag: Data?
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
        self.authenticationTag = authenticationTag
        self.errorClosure = errorClosure
    }

    open func register(defaults registrationDictionary: [StoreKey: Any]) {
        for (key, value) in registrationDictionary {
            if let _: Data = data(forKey: key) {
                continue
            }
            set(value, forKey: key)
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
            guard let data: Data = try delegate?.data(forKey: hash(key)) else {
                return nil
            }
            guard let symmetricKey else {
                throw StorageError.missingSymmetricKey
            }
            let sealedBox = try AES.GCM.SealedBox(combined: data)
            if let authenticationTag {
                return try AES.GCM.open(sealedBox,
                                        using: symmetricKey,
                                        authenticating: authenticationTag) as? D
            }
            return try AES.GCM.open(sealedBox,
                                    using: symmetricKey) as? D
        } catch {
            errorClosure?(error)
            return nil
        }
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
        do {
            if let storageKey = value as? StorageKeyConvertible {
                try set(storageKey.storageRepresentation, forKey: key)
                return
            }
            try set(object: value, forKey: key)
        } catch {
            guard let encodable = value as? Encodable else {
                errorClosure?(error)
                return
            }
            set(encodable: encodable, forKey: key)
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
        let data = try NSKeyedArchiver.archivedData(withRootObject: object,
                                                    requiringSecureCoding: object is NSSecureCoding)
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
        guard let symmetricKey else {
            throw StorageError.missingSymmetricKey
        }
        if let authenticationTag {
            let sealedBox = try AES.GCM.seal(bytes.data,
                                             using: symmetricKey,
                                             authenticating: authenticationTag)
            try delegate?.set(sealedBox.combined, forKey: hash(key))
        } else {
            let sealedBox = try AES.GCM.seal(bytes.data,
                                             using: symmetricKey)
            try delegate?.set(sealedBox.combined, forKey: hash(key))
        }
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
