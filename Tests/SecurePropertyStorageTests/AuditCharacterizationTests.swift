// swiftformat:disable redundantAsync
// Test methods are `async` on purpose: it makes XCTest run them on `StorageActor` instead of the main thread.

import CryptoKit
@testable import Singleton
@testable import Storage
@testable import UserDefault
import XCTest

@StorageActor
private final class FailingWriteDelegate: StorageDelegate {
    struct WriteError: Error {}
    private(set) var writeAttempts = 0

    func data<D: StorageData>(forKey key: StoreKey) -> D? { nil }

    func set(_ data: (some StorageData)?, forKey key: StoreKey) throws {
        writeAttempts += 1
        throw WriteError()
    }

    func remove(forKey key: StoreKey) {}
}

@StorageActor
private final class ObservedObjectStorage: DelegatedStorage {
    private(set) var objectWrites = 0

    override func set(object: Any?, forKey key: StoreKey) throws {
        objectWrites += 1
        try super.set(object: object, forKey: key)
    }
}

@StorageActor
final class AuditCharacterizationTests: XCTestCase {
    private func makeStorage(delegate: StorageDelegate = SingletonStorageDelegate(),
                             symmetricKey: SymmetricKey = SymmetricKey(size: .bits256),
                             authenticationTag: Data? = nil) -> DelegatedStorage {
        DelegatedStorage(delegate, symmetricKey: symmetricKey, authenticationTag: authenticationTag)
    }


    /// Regression (H4, fixed): without a symmetric key, reading an existing value and writing a new one report
    /// `StorageError.missingSymmetricKey`, and the stored value is kept. Before the fix, the write deleted it and
    /// nothing was reported. Extends `StorageTests.testStorageWithoutSymmetricKeyStoresNothing`.
    func testStorageWithoutSymmetricKeyKeepsTheExistingValueAndReportsErrors() async {
        let backingStore = SingletonStorageDelegate()
        let keyed = makeStorage(delegate: backingStore)
        keyed.set("previous value", forKey: "key")
        let hashedKey = keyed.hash("key")
        let before: Data? = backingStore.data(forKey: hashedKey)
        XCTAssertNotNil(before)
        let keyless = DelegatedStorage(backingStore)
        var reportedErrors = [Error]()
        keyless.errorClosure = { reportedErrors.append($0) }
        XCTAssertNil(keyless.string(forKey: "missing"))
        XCTAssertTrue(reportedErrors.isEmpty, "Nothing is stored under this key, so there is nothing to report.")
        XCTAssertNil(keyless.string(forKey: "key"))
        keyless.set("new value", forKey: "key")
        let after: Data? = backingStore.data(forKey: hashedKey)
        // H4: the previous value is kept, and both the read and the write were reported.
        XCTAssertEqual(after, before)
        XCTAssertEqual(reportedErrors.compactMap { $0 as? StorageError }, [.missingSymmetricKey, .missingSymmetricKey])
        keyless.set(nil as String?, forKey: "key")
        let removed: Data? = backingStore.data(forKey: hashedKey)
        XCTAssertNil(removed, "Removing a value does not need a symmetric key.")
    }

    // MARK: H5 - Swallowed write errors

    /// Regression (H5, fixed): the primitive setters report delegate errors through `errorClosure`, like the
    /// generic setter used by the property wrappers. Before the fix, they used `try?` and reported nothing.
    func testPrimitiveSettersReportDelegateErrors() async {
        let storage = makeStorage(delegate: FailingWriteDelegate())
        var reportedErrors = [Error]()
        storage.errorClosure = { reportedErrors.append($0) }
        storage.set(1, forKey: "int")
        storage.set(Float(1), forKey: "float")
        storage.set(Double(1), forKey: "double")
        storage.set(true, forKey: "bool")
        storage.set(URL(string: "https://example.com"), forKey: "url")
        storage.set("text", forKey: "string")
        // H5: each of the six failed writes is reported.
        XCTAssertEqual(reportedErrors.count, 6)
        XCTAssertTrue(reportedErrors.allSatisfy { $0 is FailingWriteDelegate.WriteError })
        let generic: String? = "text"
        storage.set(generic, forKey: "generic")
        XCTAssertEqual(reportedErrors.count, 7)
    }

    /// Regression (H5, fixed): `UserDefaultsStorage` exposes `errorClosure`. Before the fix, its errors could not be
    /// observed at all.
    func testUserDefaultsStorageReportsErrorsThroughErrorClosure() async throws {
        let suite = "SecurePropertyStorage.AuditCharacterizationTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let writer = try XCTUnwrap(UserDefaultsStorage(suiteName: suite, symmetricKey: SymmetricKey(size: .bits256)))
        writer.set("value", forKey: "key")
        let reader = try XCTUnwrap(UserDefaultsStorage(suiteName: suite, symmetricKey: SymmetricKey(size: .bits256)))
        var reportedErrors = [Error]()
        reader.errorClosure = { reportedErrors.append($0) }
        // H5: reading a value sealed with another key is reported.
        XCTAssertNil(reader.string(forKey: "key"))
        XCTAssertEqual(reportedErrors.count, 1)
    }


    /// Guard: every write uses a fresh random nonce and the stored value keeps the `nonce | ciphertext | tag` layout.
    func testEveryWriteUsesAFreshNonceAndTheCombinedLayout() async throws {
        let backingStore = SingletonStorageDelegate()
        let symmetricKey = SymmetricKey(size: .bits256)
        let storage = makeStorage(delegate: backingStore, symmetricKey: symmetricKey)
        let hashedKey = storage.hash("key")
        let plaintext = "same value"
        var nonces = Set<Data>()
        for _ in 0 ..< 256 {
            storage.set(plaintext, forKey: "key")
            let sealed: Data = try XCTUnwrap(backingStore.data(forKey: hashedKey))
            XCTAssertEqual(sealed.count, 12 + plaintext.utf8.count + 16)
            // Opening the stored bytes as `nonce | ciphertext | tag` with the storage key only succeeds if that is
            // the actual layout, so the first 12 bytes are the nonce used for this write.
            let opened = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: symmetricKey)
            XCTAssertEqual(opened, Data(plaintext.utf8))
            nonces.insert(Data(sealed.prefix(12)))
        }
        XCTAssertEqual(nonces.count, 256)
    }

    func testDeferredKeyRetriesAndThenReadsExistingValues() async throws {
        let delegate = SingletonStorageDelegate()
        let key = SymmetricKey(size: .bits256)
        let original = makeStorage(delegate: delegate, symmetricKey: key)
        original.set("saved value", forKey: "entry")
        var keyIsAvailable = false
        var calls = 0
        var errors = 0
        let storage = DelegatedStorage(delegate, symmetricKeyProvider: {
            calls += 1
            guard keyIsAvailable else { throw FailingWriteDelegate.WriteError() }
            return key
        }, errorClosure: { _ in errors += 1 })

        storage.register(defaults: ["entry": "default"])
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(errors, 0)
        storage.set("pending", forKey: "entry")
        XCTAssertEqual(errors, 1)
        keyIsAvailable = true
        XCTAssertEqual(storage.string(forKey: "entry"), "saved value")
        storage.register(defaults: ["entry": "default", "new": "new default"])
        XCTAssertEqual(storage.string(forKey: "entry"), "saved value")
        let registered: String? = storage.value(forKey: "new")
        XCTAssertEqual(registered, "new default")
        XCTAssertEqual(calls, 2)
    }

    func testUserDefaultsStorageInstanceCanBeReleased() async throws {
        let suite = "SecurePropertyStorage.storage-lifetime.\(UUID().uuidString)"
        weak var observer: UserDefaultsStorage?
        do {
            let storage = try XCTUnwrap(UserDefaultsStorage(suiteName: suite,
                                                           symmetricKey: SymmetricKey(size: .bits256)))
            observer = storage
            XCTAssertNotNil(observer)
        }
        XCTAssertNil(observer)
    }


    func testGenericWriteReportsBackendFailureWithoutASecondWrite() async {
        let backing = FailingWriteDelegate()
        let storage = ObservedObjectStorage(backing, symmetricKey: SymmetricKey(size: .bits256))
        var errors: [Error] = []
        storage.errorClosure = { errors.append($0) }
        storage.set("value" as String?, forKey: "entry")
        XCTAssertEqual(storage.objectWrites, 1)
        XCTAssertEqual(backing.writeAttempts, 1)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors.first is FailingWriteDelegate.WriteError)
    }

    func testWrapperInitialValuesOnlyFillMissingEntries() async {
        let storage = makeStorage()
        let plain = Store(wrappedValue: "first", storage, "plain")
        plain.wrappedValue = "edited"
        XCTAssertEqual(Store(wrappedValue: "another default", storage, "plain").wrappedValue, "edited")
        let optional = Store(wrappedValue: nil as String?, storage, "plain")
        XCTAssertEqual(optional.wrappedValue, "edited")
        optional.wrappedValue = nil
        XCTAssertNil(plain.wrappedValue)

        let codable = CodableStore(wrappedValue: [1, 2], storage, "numbers")
        XCTAssertEqual(codable.wrappedValue, [1, 2])
        codable.wrappedValue = [3]
        XCTAssertEqual(CodableStore(wrappedValue: [4], storage, "numbers").wrappedValue, [3])
    }

    func testNameBindingRequiresExplicitMigrationForLegacyEntries() async throws {
        let backing = SingletonStorageDelegate()
        let key = SymmetricKey(size: .bits256)
        let callerTag = Data("account".utf8)
        let legacy = makeStorage(delegate: backing, symmetricKey: key, authenticationTag: callerTag)
        let bound = DelegatedStorage(backing, symmetricKey: key, entryAuthentication: .bound,
                                     authenticationTag: callerTag)
        let migration = DelegatedStorage(backing, symmetricKey: key, entryAuthentication: .migrateLegacy,
                                         authenticationTag: callerTag)
        var failures: [StorageError] = []
        bound.errorClosure = { if let error = $0 as? StorageError { failures.append(error) } }

        legacy.set("saved", forKey: "field")
        XCTAssertEqual(migration.string(forKey: "field"), "saved")
        XCTAssertNil(bound.string(forKey: "field"))
        XCTAssertEqual(failures, [.legacyEntryRequiresMigration])
        XCTAssertThrowsError(try bound.migrateEntry(forKey: "field"))
        XCTAssertTrue(try migration.migrateEntry(forKey: "field"))
        XCTAssertEqual(bound.string(forKey: "field"), "saved")
        XCTAssertFalse(try migration.migrateEntry(forKey: "field"))
        XCTAssertFalse(try migration.migrateEntry(forKey: "absent"))
        var legacyFailure: StorageError?
        legacy.errorClosure = { legacyFailure = $0 as? StorageError }
        legacy.set("new value", forKey: "field")
        XCTAssertEqual(legacyFailure, .entryRequiresBoundAuthentication)
        XCTAssertEqual(bound.string(forKey: "field"), "saved")

        bound.set("another", forKey: "other")
        XCTAssertEqual(migration.string(forKey: "other"), "another")
        let otherContext = DelegatedStorage(backing, symmetricKey: key, entryAuthentication: .migrateLegacy,
                                            authenticationTag: Data("other account".utf8))
        XCTAssertNil(otherContext.string(forKey: "field"))
        XCTAssertThrowsError(try otherContext.migrateEntry(forKey: "field"))
        XCTAssertEqual(bound.string(forKey: "field"), "saved")
    }

    func testExplicitUserDefaultsDataAPIsAddressSeparateEntries() async throws {
        let suite = "SecurePropertyStorage.Data.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let key = SymmetricKey(size: .bits256)
        let storage = try XCTUnwrap(UserDefaultsStorage(suiteName: suite, symmetricKey: key,
                                                        entryAuthentication: .bound))
        let raw = Data([1, 2])
        let encrypted = Data([3, 4])
        try storage.setRawData(raw, forKey: "entry")
        try storage.setEncryptedData(encrypted, forKey: "entry")
        XCTAssertEqual(try storage.readRawData(forKey: "entry"), raw)
        XCTAssertEqual(try storage.readEncryptedData(forKey: "entry"), encrypted)
        try storage.setEncryptedData(nil, forKey: "entry")
        XCTAssertNil(try storage.readEncryptedData(forKey: "entry"))
        XCTAssertEqual(try storage.readRawData(forKey: "entry"), raw)
    }

    func testSecureObjectReadsAllowedClassesFromExistingArchives() async throws {
        let storage = makeStorage()
        try storage.set(object: "stored" as NSString, forKey: "object")
        let value = try storage.secureObject(ofClasses: [NSString.self], forKey: "object") as? String
        XCTAssertEqual(value, "stored")
        XCTAssertNil(try storage.secureObject(ofClasses: [NSString.self], forKey: "missing"))
    }


    func testUserDefaultsRegistrationPreservesAnEntryWithAnUnexpectedBackingType() async throws {
        let suite = "SecurePropertyStorage.registration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let storage = try XCTUnwrap(UserDefaultsStorage(suiteName: suite,
                                                        symmetricKey: SymmetricKey(size: .bits256)))
        let entryName = makeStorage().hash("entry")
        defaults.set(42, forKey: entryName)
        var errors: [StorageError] = []
        storage.errorClosure = { if let error = $0 as? StorageError { errors.append(error) } }
        storage.register(defaults: ["entry": "default"])
        storage.register(encodable: [1, 2], forKey: "entry")
        XCTAssertEqual(defaults.integer(forKey: entryName), 42)
        XCTAssertEqual(errors, [.invalidBackingRepresentation, .invalidBackingRepresentation])
    }


    func testDeferredKeyWriteRequiresExplicitResetOfAnUnreadableEntry() async throws {
        let backing = SingletonStorageDelegate()
        let original = makeStorage(delegate: backing, symmetricKey: SymmetricKey(size: .bits256))
        let current = DelegatedStorage(backing, symmetricKeyProvider: { SymmetricKey(size: .bits256) })
        let key = "entry"
        let before = Data("original".utf8)
        let after = Data("replacement".utf8)
        try original.set(before, forKey: key)

        XCTAssertThrowsError(try current.set(after, forKey: key)) { error in
            XCTAssertEqual(error as? StorageError, .existingEntryCannotBeAuthenticated)
        }
        XCTAssertEqual(try original.readAuthenticatedData(forKey: key), before)

        try current.set(nil as Data?, forKey: key)
        XCTAssertNil(try current.readAuthenticatedData(forKey: key))
        try current.set(after, forKey: key)
        XCTAssertEqual(try current.readAuthenticatedData(forKey: key), after)
    }

    func testEncryptedUserDefaultsReadDistinguishesAbsenceFromAnAuthenticationFailure() async throws {
        let suite = "SecurePropertyStorage.Read.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let writer = try XCTUnwrap(UserDefaultsStorage(suiteName: suite,
                                                        symmetricKey: SymmetricKey(size: .bits256)))
        let reader = try XCTUnwrap(UserDefaultsStorage(suiteName: suite,
                                                        symmetricKey: SymmetricKey(size: .bits256)))
        let saved = Data([1, 2, 3])
        XCTAssertNil(try reader.readEncryptedData(forKey: "entry"))
        try writer.setEncryptedData(saved, forKey: "entry")
        XCTAssertThrowsError(try reader.readEncryptedData(forKey: "entry"))
        XCTAssertEqual(try writer.readEncryptedData(forKey: "entry"), saved)
    }


    func testMalformedExistingEntriesArePreservedAndReported() async throws {
        let backing = SingletonStorageDelegate()
        let key = SymmetricKey(size: .bits256)
        let storage = DelegatedStorage(backing, symmetricKeyProvider: { key })
        let entryName = storage.hash("entry")
        for length in 0 ... 64 {
            let damaged = Data(repeating: 0, count: length)
            backing.set(damaged, forKey: entryName)
            XCTAssertThrowsError(try storage.set(Data("replacement".utf8), forKey: "entry")) { error in
                XCTAssertEqual(error as? StorageError, .existingEntryCannotBeAuthenticated)
            }
            let preserved: Data? = backing.data(forKey: entryName)
            XCTAssertEqual(preserved, damaged)
        }
    }

}
