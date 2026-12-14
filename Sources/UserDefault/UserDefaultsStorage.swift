import CryptoKit
import Foundation
import Keychain
import Storage

/// A `Storage` implementation backed by `UserDefaults`, using `DelegatedStorage` for encrypted property values.
///
/// This type is not a `UserDefaults` subclass. Its low-level `data(forKey:)` and `set(_:forKey:)` methods access
/// backing bytes directly; the property wrappers and higher-level value methods use `DelegatedStorage`.
open class UserDefaultsStorage: Storage {
    /// `UserDefaultsStorage` shared instance.
    open class var standard: UserDefaultsStorage { shared }
    private static let shared = UserDefaultsStorage.withKeychainKey()
    private var storage: DelegatedStorage!
    private let userDefaults: UserDefaults

    /// Error closure to handle encryption and decoding errors of the stored values.
    open var errorClosure: StorageErrorClosure? {
        get { storage.errorClosure }
        set { storage.errorClosure = newValue }
    }

    /**
     Create a `UserDefaultsStorage`.

     - Parameter authenticationTag: Custom additional `Data` to be authenticated.
     */
    @available(*, deprecated, message: "Use UserDefaultsStorage.withKeychainKey() to avoid a temporary key on Keychain failure.")
    public convenience init(authenticationTag: Data? = nil) {
        self.init(suiteName: nil, symmetricKey: SymmetricKey.generate(), authenticationTag: authenticationTag)!
    }

    /// Create a storage that loads its persistent key on demand and retries after a Keychain failure.
    public static func withKeychainKey(authenticationTag: Data? = nil) -> UserDefaultsStorage {
        withKeychainKey(entryAuthentication: .legacy, authenticationTag: authenticationTag)
    }

    /// Create storage with a deferred Keychain key and an explicit entry authentication policy.
    public static func withKeychainKey(entryAuthentication: EntryAuthentication,
                                      authenticationTag: Data? = nil) -> UserDefaultsStorage {
        // Construct the base class through its existing initializer to preserve initializer inheritance.
        // The construction key is discarded before exposing the instance or accessing backing data.
        let instance = UserDefaultsStorage(suiteName: nil, symmetricKey: SymmetricKey(size: .bits256))!
        instance.storage = DelegatedStorage(UserDefaultsDelegate(instance),
                                            symmetricKeyProvider: { try SymmetricKey.loadOrGenerate() },
                                            entryAuthentication: entryAuthentication,
                                            authenticationTag: authenticationTag)
        return instance
    }

    /**
     Create a `UserDefaultsStorage`.

     - Parameter suiteName: The domain identifier of the search list.
     - Parameter symmetricKey: A cryptographic key used to seal the message.
     - Parameter authenticationTag: Custom additional `Data` to be authenticated.
     */
    public init?(suiteName suitename: String?,
                 symmetricKey: SymmetricKey,
                 authenticationTag: Data? = nil) {
        guard
            let userDefaults = UserDefaults(suiteName: suitename)
        else {
            return nil
        }
        self.userDefaults = userDefaults
        storage = DelegatedStorage(UserDefaultsDelegate(self),
                                   symmetricKey: symmetricKey,
                                   authenticationTag: authenticationTag)
    }

    /// Create storage in a supplied suite with an explicit key and entry authentication policy.
    public convenience init?(suiteName: String?,
                             symmetricKey: SymmetricKey,
                             entryAuthentication: EntryAuthentication,
                             authenticationTag: Data? = nil) {
        self.init(suiteName: suiteName, symmetricKey: symmetricKey, authenticationTag: authenticationTag)
        storage = DelegatedStorage(UserDefaultsDelegate(self), symmetricKey: symmetricKey,
                                   entryAuthentication: entryAuthentication, authenticationTag: authenticationTag)
    }

    /// Authenticate and migrate one legacy entry. See `DelegatedStorage.migrateEntry(forKey:)`.
    @discardableResult
    public func migrateEntry(forKey key: StoreKey) throws -> Bool {
        try storage.migrateEntry(forKey: key)
    }

    /**
     Read backing bytes directly. Use `readEncryptedData(forKey:)` for encrypted `Data` values.
     `readRawData(forKey:)` is the explicit equivalent for bytes written to the backing store.

     - Parameter key: A `StoreKey` in storage.
     */
    @available(*, deprecated, message: "Use readEncryptedData(forKey:) for encrypted bytes or readRawData(forKey:) for backing bytes.")
    open func data<D: StorageData>(forKey key: StoreKey) -> D? {
        userDefaults.data(forKey: key) as? D
    }

    /**
     Write backing bytes directly. Use `setEncryptedData(_:forKey:)` for sensitive `Data` values.
     `setRawData(_:forKey:)` is the explicit equivalent for bytes written to the backing store.

     - Parameter data: `StorageData` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    @available(*, deprecated, message: "Use setEncryptedData(_:forKey:) for sensitive bytes or setRawData(_:forKey:) for backing bytes.")
    open func set(_ data: (some StorageData)?, forKey defaultName: StoreKey) {
        userDefaults.set(data, forKey: defaultName)
    }

    /// Read and decrypt bytes previously written by `setEncryptedData(_:forKey:)`.
    /// A missing entry returns `nil`; key access and authentication failures are thrown to the caller.
    public func readEncryptedData(forKey key: StoreKey) throws -> Data? {
        try storage.readAuthenticatedData(forKey: key)
    }

    /// Encrypt and authenticate raw bytes before storing them. Pass `nil` to remove the encrypted entry.
    public func setEncryptedData(_ data: Data?, forKey key: StoreKey) throws {
        try storage.set(data, forKey: key)
    }

    /// Read the backing bytes under the exact supplied name without using the encrypted storage layer.
    public func readRawData(forKey key: StoreKey) throws -> Data? {
        try (self as StorageDelegate).data(forKey: key)
    }

    /// Write bytes directly to UserDefaults under the supplied name. Use `setEncryptedData` for secrets.
    public func setRawData(_ data: Data?, forKey key: StoreKey) throws {
        try (self as StorageDelegate).set(data, forKey: key)
    }

    fileprivate func hasBackingEntry(forKey key: StoreKey) -> Bool {
        userDefaults.object(forKey: key) != nil
    }

    /**
     Removes the value of the specified `StoreKey`.

     - Parameter key: The `StoreKey` whose value you want to remove.
     */
    open func remove(forKey key: StoreKey) {
        userDefaults.removeObject(forKey: key)
    }

    /**
     Adds the contents of the specified dictionary to the registration domain.

     - Parameter defaults: The dictionary of keys and values you want to register.
     */
    open func register(defaults registrationDictionary: [StoreKey: Any]) {
        storage.register(defaults: registrationDictionary)
    }

    open func register(encodable: Encodable, forKey key: StoreKey) {
        storage.register(encodable: encodable, forKey: key)
    }

    /**
     Returns the generic value associated with the specified `StoreKey`.

     - Parameter key: A `StoreKey` in storage.
     */
    open func value<V>(forKey key: StoreKey) -> V? {
        storage.value(forKey: key)
    }

    /**
     Returns the `Decodable` associated with the specified `StoreKey`.

     - Parameter key: A `StoreKey` in storage.
     */
    open func decodable<D: Decodable>(forKey key: StoreKey) -> D? {
        storage.decodable(forKey: key)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `String`.

     - Parameter string: `String` to store.
     - Parameter key: The `StoreKey` with which to associate the value.
     */
    open func set(_ string: String, forKey key: StoreKey) {
        storage.set(string, forKey: key)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified generic value.

     - Parameter value: Generic value to store.
     - Parameter key: The `StoreKey` with which to associate the value.
     */
    open func set(_ value: (some Any)?, forKey key: StoreKey) {
        storage.set(value, forKey: key)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `Encodable`.

     - Parameter encodable: `Encodable` to store.
     - Parameter key: The `StoreKey` with which to associate the value.
     */
    open func set(encodable: Encodable?, forKey key: StoreKey) {
        storage.set(encodable: encodable, forKey: key)
    }

    /**
     Returns the `String` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func string(forKey defaultName: StoreKey) -> String? {
        storage.string(forKey: defaultName)
    }

    /**
     Returns the `[Any]` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func array(forKey defaultName: StoreKey) -> [Any]? {
        storage.array(forKey: defaultName)
    }

    /**
     Returns the `Set<AnyHashable>` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func set(forKey defaultName: StoreKey) -> Set<AnyHashable>? {
        storage.set(forKey: defaultName)
    }

    /**
     Returns the `[String: Any]` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func dictionary(forKey defaultName: StoreKey) -> [String: Any]? {
        storage.dictionary(forKey: defaultName)
    }

    /**
     Returns the `[String]` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func stringArray(forKey defaultName: StoreKey) -> [String]? {
        storage.stringArray(forKey: defaultName)
    }

    /**
     Returns the `Int` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func integer(forKey defaultName: StoreKey) -> Int {
        storage.integer(forKey: defaultName)
    }

    /**
     Returns the `Float` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func float(forKey defaultName: StoreKey) -> Float {
        storage.float(forKey: defaultName)
    }

    /**
     Returns the `Double` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func double(forKey defaultName: StoreKey) -> Double {
        storage.double(forKey: defaultName)
    }

    /**
     Returns the `Bool` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func bool(forKey defaultName: StoreKey) -> Bool {
        storage.bool(forKey: defaultName)
    }

    /**
     Returns the `URL` associated with the specified `StoreKey`.

     - Parameter defaultName: A `StoreKey` in storage.
     */
    open func url(forKey defaultName: StoreKey) -> URL? {
        storage.url(forKey: defaultName)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `Int`.

     - Parameter value: `Int` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    open func set(_ value: Int, forKey defaultName: StoreKey) {
        storage.set(value, forKey: defaultName)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `Float`.

     - Parameter value: `Float` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    open func set(_ value: Float, forKey defaultName: StoreKey) {
        storage.set(value, forKey: defaultName)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `Double`.

     - Parameter value: `Double` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    open func set(_ value: Double, forKey defaultName: StoreKey) {
        storage.set(value, forKey: defaultName)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `Bool`.

     - Parameter value: `Bool` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    open func set(_ value: Bool, forKey defaultName: StoreKey) {
        storage.set(value, forKey: defaultName)
    }

    /**
     Sets the value of the specified `StoreKey` to the specified `URL`.

     - Parameter url: `URL` to store.
     - Parameter defaultName: The `StoreKey` with which to associate the value.
     */
    open func set(_ url: URL?, forKey defaultName: StoreKey) {
        storage.set(url, forKey: defaultName)
    }
}


@StorageActor
private final class UserDefaultsDelegate: StorageDelegate {
    private weak var owner: UserDefaultsStorage?

    init(_ owner: UserDefaultsStorage) { self.owner = owner }

    func data<D: StorageData>(forKey key: StoreKey) throws -> D? {
        guard let owner else { return nil }
        let backing: StorageDelegate = owner
        let data: D? = try backing.data(forKey: key)
        if data == nil, owner.hasBackingEntry(forKey: key) {
            throw StorageError.invalidBackingRepresentation
        }
        return data
    }

    func set(_ data: (some StorageData)?, forKey key: StoreKey) throws {
        let backing: StorageDelegate? = owner
        try backing?.set(data, forKey: key)
    }

    func remove(forKey key: StoreKey) { owner?.remove(forKey: key) }
}
