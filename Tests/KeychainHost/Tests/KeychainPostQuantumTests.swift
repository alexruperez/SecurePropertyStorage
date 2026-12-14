// swiftformat:disable redundantAsync
// swiftlint:disable line_length
// Test methods are `async` on purpose: it makes XCTest run them on `StorageActor` instead of the main thread.

import CryptoKit
import Keychain
import Singleton
import Storage
import UserDefault
import XCTest

/// Real Keychain persistence of post-quantum keys. Runs inside a host app (see `project.yml`).
@StorageActor
final class KeychainPostQuantumTests: XCTestCase {
    private static let defaultKeyNames = ["test.pq.default.xwing", "test.pq.default.mldsa", "test.pq.default.other"]
    private let message = Data("keychain".utf8)

    private func makeStorage(tag: Data? = nil) -> KeychainStorage {
        KeychainStorage(authenticationTag: tag)
    }

    override func tearDown() async throws {
        let storage = makeStorage()
        for name in ["mldsa65", "mldsa87", "mlkem768", "mlkem1024", "xwing", "public", "se", "overwrite"] {
            storage.remove(forKey: name)
        }
        // The default-key helpers store under the raw account name (no hashing).
        let delegate = KeychainStorageDelegate()
        for name in Self.defaultKeyNames {
            try delegate.remove(forKey: name)
        }
    }

    func testKeychainIsAvailable() async {
        let storage = makeStorage()
        storage.set("probe", forKey: "probe")
        XCTAssertEqual(storage.string(forKey: "probe"), "probe", "the host app must have Keychain access")
        storage.remove(forKey: "probe")
    }

    func testAllAlgorithmsSurviveANewStorageInstance() async throws {
        let signing65 = try MLDSA65.PrivateKey()
        let signing87 = try MLDSA87.PrivateKey()
        let kem768 = try MLKEM768.PrivateKey.generate()
        let kem1024 = try MLKEM1024.PrivateKey.generate()
        let xwing = try XWingMLKEM768X25519.PrivateKey.generate()
        let writer = makeStorage()
        writer.set(signing65, forKey: "mldsa65")
        writer.set(signing87, forKey: "mldsa87")
        writer.set(kem768, forKey: "mlkem768")
        writer.set(kem1024, forKey: "mlkem1024")
        writer.set(xwing, forKey: "xwing")
        writer.set(signing65.publicKey, forKey: "public")

        // A different `KeychainStorage` instance (new delegate, same Keychain symmetric key) restores everything.
        let reader = makeStorage()
        let restored65: MLDSA65.PrivateKey? = reader.value(forKey: "mldsa65")
        let restored87: MLDSA87.PrivateKey? = reader.value(forKey: "mldsa87")
        let restored768: MLKEM768.PrivateKey? = reader.value(forKey: "mlkem768")
        let restored1024: MLKEM1024.PrivateKey? = reader.value(forKey: "mlkem1024")
        let restoredXWing: XWingMLKEM768X25519.PrivateKey? = reader.value(forKey: "xwing")
        let restoredPublic: MLDSA65.PublicKey? = reader.value(forKey: "public")
        XCTAssertTrue(try restoredPublic?.isValidSignature(XCTUnwrap(restored65).signature(for: message),
                                                           for: message) == true)
        XCTAssertTrue(try XCTUnwrap(restored87).publicKey.isValidSignature(try XCTUnwrap(restored87?.signature(for: message)),
                                                                           for: message))
        let result768 = try kem768.publicKey.encapsulate()
        XCTAssertEqual(try XCTUnwrap(restored768).decapsulate(result768.encapsulated), result768.sharedSecret)
        let result1024 = try kem1024.publicKey.encapsulate()
        XCTAssertEqual(try XCTUnwrap(restored1024).decapsulate(result1024.encapsulated), result1024.sharedSecret)
        let resultXWing = try xwing.publicKey.encapsulate()
        XCTAssertEqual(try XCTUnwrap(restoredXWing).decapsulate(resultXWing.encapsulated), resultXWing.sharedSecret)
    }

    func testPropertyWrappersPersistKeys() async throws {
        let key = try MLDSA65.PrivateKey()
        let wrapper = Keychain<MLDSA65.PrivateKey>("mldsa65")
        wrapper.wrappedValue = key
        let again = Keychain<MLDSA65.PrivateKey>("mldsa65")
        XCTAssertEqual(again.wrappedValue?.publicKey.rawRepresentation, key.publicKey.rawRepresentation)
        let unwrapped = try UnwrappedKeychain<MLDSA65.PrivateKey>(wrappedValue: MLDSA65.PrivateKey(), "mldsa65")
        XCTAssertEqual(unwrapped.wrappedValue.publicKey.rawRepresentation, key.publicKey.rawRepresentation)
        wrapper.wrappedValue = nil
        XCTAssertNil(again.wrappedValue)
    }

    func testOverwriteReplacesTheKeyAndNeverMixesAlgorithms() async throws {
        let storage = makeStorage()
        let first = try MLKEM768.PrivateKey.generate()
        let second = try MLKEM768.PrivateKey.generate()
        storage.set(first, forKey: "overwrite")
        storage.set(second, forKey: "overwrite")
        let restored: MLKEM768.PrivateKey? = storage.value(forKey: "overwrite")
        XCTAssertEqual(restored?.publicKey.rawRepresentation, second.publicKey.rawRepresentation)
        var reported = [Error]()
        storage.errorClosure = { reported.append($0) }
        let wrong: MLKEM1024.PrivateKey? = storage.value(forKey: "overwrite")
        XCTAssertNil(wrong)
        XCTAssertEqual(reported.count, 1)
    }

    func testAuthenticationTagIsEnforcedInKeychain() async throws {
        let key = try MLDSA87.PrivateKey()
        makeStorage(tag: Data("tag".utf8)).set(key, forKey: "mldsa87")
        let tagged: MLDSA87.PrivateKey? = makeStorage(tag: Data("tag".utf8)).value(forKey: "mldsa87")
        XCTAssertEqual(tagged?.publicKey.rawRepresentation, key.publicKey.rawRepresentation)
        let wrong: MLDSA87.PrivateKey? = makeStorage(tag: Data("other".utf8)).value(forKey: "mldsa87")
        XCTAssertNil(wrong)
        let none: MLDSA87.PrivateKey? = makeStorage().value(forKey: "mldsa87")
        XCTAssertNil(none)
    }

    func testRawKeychainItemDoesNotContainKeyMaterial() async throws {
        let key = try MLKEM1024.PrivateKey.generate()
        let storage = makeStorage()
        storage.set(key, forKey: "mlkem1024")
        let delegate = try XCTUnwrap(storage.delegate as? KeychainStorageDelegate)
        let raw: Data = try XCTUnwrap(delegate.data(forKey: storage.hash("mlkem1024")))
        XCTAssertNil(raw.range(of: key.integrityCheckedRepresentation.prefix(32)))
        XCTAssertNil(raw.range(of: key.publicKey.rawRepresentation.prefix(32)))
    }

    func testSecureEnclaveKeysPersistInKeychain() async throws {
        guard SecureEnclave.isAvailable else {
            throw XCTSkip("Secure Enclave is not available on this destination.")
        }
        let key: SecureEnclave.MLDSA65.PrivateKey
        do {
            key = try SecureEnclave.MLDSA65.PrivateKey()
        } catch {
            throw XCTSkip("Secure Enclave post-quantum keys unavailable: \(error)")
        }
        makeStorage().set(key, forKey: "se")
        let restored: SecureEnclave.MLDSA65.PrivateKey? = makeStorage().value(forKey: "se")
        let signature = try XCTUnwrap(restored).signature(for: message)
        XCTAssertTrue(key.publicKey.isValidSignature(signature, for: message))
    }

    func testConcurrentKeychainAccess() async throws {
        let storage = makeStorage()
        let key = try MLDSA65.PrivateKey()
        storage.set(key, forKey: "mldsa65")
        let expected = key.publicKey.rawRepresentation
        let tasks = (0 ..< 10).map { _ in
            Task { @StorageActor () -> Data? in
                let restored: MLDSA65.PrivateKey? = storage.value(forKey: "mldsa65")
                return restored?.publicKey.rawRepresentation
            }
        }
        for task in tasks {
            let result = await task.value
            XCTAssertEqual(result, expected)
        }
    }

    // MARK: Post-quantum defaults

    func testDefaultXWingKeyIsGeneratedOnceAndReloaded() async throws {
        let first = try XWingMLKEM768X25519.PrivateKey.loadOrGenerate(key: "test.pq.default.xwing")
        let second = try XWingMLKEM768X25519.PrivateKey.loadOrGenerate(key: "test.pq.default.xwing")
        XCTAssertEqual(first.publicKey.rawRepresentation, second.publicKey.rawRepresentation)
        let encapsulation = try first.publicKey.encapsulate()
        XCTAssertEqual(try second.decapsulate(encapsulation.encapsulated), encapsulation.sharedSecret)
    }

    func testDefaultSigningKeyIsGeneratedOnceAndReloaded() async throws {
        let first = try MLDSA65.PrivateKey.loadOrGenerate(key: "test.pq.default.mldsa")
        let second = try MLDSA65.PrivateKey.loadOrGenerate(key: "test.pq.default.mldsa")
        XCTAssertEqual(first.publicKey.rawRepresentation, second.publicKey.rawRepresentation)
        XCTAssertTrue(try first.publicKey.isValidSignature(second.signature(for: message), for: message))
    }

    func testDefaultKeysAreIndependent() async throws {
        let kem = try XWingMLKEM768X25519.PrivateKey.loadOrGenerate(key: "test.pq.default.xwing")
        let other = try XWingMLKEM768X25519.PrivateKey.loadOrGenerate(key: "test.pq.default.other")
        XCTAssertNotEqual(kem.publicKey.rawRepresentation, other.publicKey.rawRepresentation)
    }

    func testCorruptedDefaultKeyThrowsAndIsNeverReplaced() async throws {
        let delegate = KeychainStorageDelegate()
        let corrupted = Data(repeating: 7, count: 10)
        try delegate.set(corrupted, forKey: "test.pq.default.mldsa")
        XCTAssertThrowsError(try MLDSA65.PrivateKey.loadOrGenerate(key: "test.pq.default.mldsa"))
        XCTAssertThrowsError(try MLDSA65.PrivateKey.loadOrGenerate(key: "test.pq.default.mldsa"))
        let stillThere: Data? = try delegate.data(forKey: "test.pq.default.mldsa")
        XCTAssertEqual(stillThere, corrupted, "a corrupted key must not be silently replaced")
    }

    func testSymmetricKeyIsPersistedAcrossConcurrentLoads() async throws {
        let account = "test.symmetric.\(UUID().uuidString)"
        defer { try? KeychainStorageDelegate().remove(forKey: account) }
        let keys = try await withThrowingTaskGroup(of: SymmetricKey.self, returning: [SymmetricKey].self) { group in
            for _ in 0 ..< 8 {
                group.addTask { try SymmetricKey.loadOrGenerate(key: account) }
            }
            var keys: [SymmetricKey] = []
            for try await key in group { keys.append(key) }
            return keys
        }
        let saved = try SymmetricKey.loadOrGenerate(key: account)
        XCTAssertEqual(saved.bitCount, 256)
        XCTAssertEqual(keys.count, 8)
        XCTAssertTrue(keys.allSatisfy { $0 == saved })
    }

    func testRegularKeychainValueCanBeUpdatedAndReadByAnotherInstance() async {
        let key = "test.regular.\(UUID().uuidString)"
        let writer = makeStorage()
        defer { writer.remove(forKey: key) }
        writer.set("initial", forKey: key)
        XCTAssertEqual(writer.string(forKey: key), "initial")
        writer.set("updated", forKey: key)
        XCTAssertEqual(makeStorage().string(forKey: key), "updated")
    }


    func testInvalidStoredSymmetricKeyIsPreservedAndReported() async throws {
        let account = "test.invalid-symmetric.\(UUID().uuidString)"
        let delegate = KeychainStorageDelegate()
        let invalid = Data(repeating: 0, count: 31)
        defer { try? delegate.remove(forKey: account) }
        try delegate.store(invalid, key: account)
        XCTAssertThrowsError(try SymmetricKey.loadOrGenerate(key: account)) { error in
            XCTAssertTrue(error is KeychainError)
        }
        let stored: Data? = try delegate.read(key: account)
        XCTAssertEqual(stored, invalid)
    }


    func testStandardUserDefaultWrapperSharesThePersistedKey() async {
        let key = "test.defaults.\(UUID().uuidString)"
        let writer = UserDefault<String>(key)
        defer { writer.wrappedValue = nil }
        writer.wrappedValue = "saved"
        let restored: String? = UserDefaultsStorage.withKeychainKey().value(forKey: key)
        XCTAssertEqual(restored, "saved")
    }


    func testNameBoundKeychainMigratesExistingEntryInPlace() async throws {
        let key = "test.bound.\(UUID().uuidString)"
        let legacy = KeychainStorage()
        let migration = KeychainStorage(entryAuthentication: .migrateLegacy)
        let strict = KeychainStorage(entryAuthentication: .bound)
        defer { strict.remove(forKey: key) }
        legacy.set("existing data", forKey: key)
        XCTAssertEqual(migration.string(forKey: key), "existing data")
        XCTAssertTrue(try migration.migrateEntry(forKey: key))
        XCTAssertEqual(strict.string(forKey: key), "existing data")
        strict.set("updated data", forKey: key)
        XCTAssertEqual(strict.string(forKey: key), "updated data")
    }

    func testUserDefaultInitialValuePreservesAnExistingEntry() async {
        let key = "test.initial-value.\(UUID().uuidString)"
        let initial = CodableUserDefault(wrappedValue: [1], key)
        defer { initial.wrappedValue = nil }
        XCTAssertEqual(initial.wrappedValue, [1])
        initial.wrappedValue = [2]
        let next = CodableUserDefault(wrappedValue: [3], key)
        XCTAssertEqual(next.wrappedValue, [2])
        let unseeded = CodableUserDefault(wrappedValue: nil as [Int]?, key)
        XCTAssertEqual(unseeded.wrappedValue, [2])
    }

}
// swiftlint:enable line_length
