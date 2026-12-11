// swiftformat:disable redundantAsync
// Test methods are `async` on purpose: it makes XCTest run them on `StorageActor` instead of the main thread.

import CryptoKit
@testable import Keychain
@testable import Singleton
@testable import Storage
import XCTest

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
@StorageActor
final class PostQuantumTests: XCTestCase {
    private func makeStorage(delegate: StorageDelegate = SingletonStorageDelegate(),
                             symmetricKey: SymmetricKey = SymmetricKey(size: .bits256)) -> DelegatedStorage {
        DelegatedStorage(delegate, symmetricKey: symmetricKey)
    }

    private let message = Data("message".utf8)

    // MARK: Round trips

    func testMLKEM768RoundTrip() async throws {
        let storage = makeStorage()
        let privateKey = try MLKEM768.PrivateKey.generate()
        storage.set(privateKey, forKey: "private")
        storage.set(privateKey.publicKey, forKey: "public")
        let restoredPrivate: MLKEM768.PrivateKey? = storage.value(forKey: "private")
        let restoredPublic: MLKEM768.PublicKey? = storage.value(forKey: "public")
        let result = try XCTUnwrap(restoredPublic).encapsulate()
        let secret = try XCTUnwrap(restoredPrivate).decapsulate(result.encapsulated)
        XCTAssertEqual(secret, result.sharedSecret)
        XCTAssertEqual(restoredPublic?.rawRepresentation, privateKey.publicKey.rawRepresentation)
    }

    func testMLKEM1024RoundTrip() async throws {
        let storage = makeStorage()
        let privateKey = try MLKEM1024.PrivateKey.generate()
        storage.set(privateKey, forKey: "private")
        storage.set(privateKey.publicKey, forKey: "public")
        let restoredPrivate: MLKEM1024.PrivateKey? = storage.value(forKey: "private")
        let restoredPublic: MLKEM1024.PublicKey? = storage.value(forKey: "public")
        let result = try XCTUnwrap(restoredPublic).encapsulate()
        XCTAssertEqual(try XCTUnwrap(restoredPrivate).decapsulate(result.encapsulated), result.sharedSecret)
    }

    func testXWingRoundTrip() async throws {
        let storage = makeStorage()
        let privateKey = try XWingMLKEM768X25519.PrivateKey.generate()
        storage.set(privateKey, forKey: "private")
        storage.set(privateKey.publicKey, forKey: "public")
        let restoredPrivate: XWingMLKEM768X25519.PrivateKey? = storage.value(forKey: "private")
        let restoredPublic: XWingMLKEM768X25519.PublicKey? = storage.value(forKey: "public")
        let result = try XCTUnwrap(restoredPublic).encapsulate()
        XCTAssertEqual(try XCTUnwrap(restoredPrivate).decapsulate(result.encapsulated), result.sharedSecret)
    }

    func testMLDSA65RoundTrip() async throws {
        let storage = makeStorage()
        let privateKey = try MLDSA65.PrivateKey()
        storage.set(privateKey, forKey: "private")
        storage.set(privateKey.publicKey, forKey: "public")
        let restoredPrivate: MLDSA65.PrivateKey? = storage.value(forKey: "private")
        let restoredPublic: MLDSA65.PublicKey? = storage.value(forKey: "public")
        let signature = try XCTUnwrap(restoredPrivate).signature(for: message)
        XCTAssertTrue(try XCTUnwrap(restoredPublic).isValidSignature(signature, for: message))
        XCTAssertFalse(try XCTUnwrap(restoredPublic).isValidSignature(signature, for: Data("other".utf8)))
    }

    func testMLDSA87RoundTrip() async throws {
        let storage = makeStorage()
        let privateKey = try MLDSA87.PrivateKey()
        storage.set(privateKey, forKey: "private")
        storage.set(privateKey.publicKey, forKey: "public")
        let restoredPrivate: MLDSA87.PrivateKey? = storage.value(forKey: "private")
        let restoredPublic: MLDSA87.PublicKey? = storage.value(forKey: "public")
        let signature = try XCTUnwrap(restoredPrivate).signature(for: message, context: Data("ctx".utf8))
        let publicKey = try XCTUnwrap(restoredPublic)
        XCTAssertTrue(publicKey.isValidSignature(signature, for: message, context: Data("ctx".utf8)))
        XCTAssertFalse(publicKey.isValidSignature(signature, for: message))
    }

    // MARK: Failure handling

    func testMissingKeyReturnsNil() async {
        let storage = makeStorage()
        let key: MLDSA65.PrivateKey? = storage.value(forKey: "missing")
        XCTAssertNil(key)
    }

    func testKeyIsEncryptedAtRest() async throws {
        let delegate = SingletonStorageDelegate()
        let storage = makeStorage(delegate: delegate)
        let privateKey = try MLKEM768.PrivateKey.generate()
        storage.set(privateKey, forKey: "private")
        let raw: Data = try XCTUnwrap(delegate.data(forKey: storage.hash("private")))
        XCTAssertNil(raw.range(of: privateKey.integrityCheckedRepresentation.prefix(32)))
    }

    func testMalformedRepresentationReportsErrorAndReturnsNil() async throws {
        let storage = makeStorage()
        var reportedErrors = [Error]()
        storage.errorClosure = { reportedErrors.append($0) }
        try storage.set(Data(repeating: 0xAB, count: 10), forKey: "bad")
        let privateKey: MLKEM768.PrivateKey? = storage.value(forKey: "bad")
        let publicKey: MLDSA65.PublicKey? = storage.value(forKey: "bad")
        XCTAssertNil(privateKey)
        XCTAssertNil(publicKey)
        XCTAssertEqual(reportedErrors.count, 2)
    }

    func testCorruptedPrivateKeyIsRejected() async throws {
        let storage = makeStorage()
        var corrupted = try MLDSA65.PrivateKey().integrityCheckedRepresentation
        corrupted[corrupted.startIndex + 5] ^= 0xFF
        try storage.set(corrupted, forKey: "corrupted")
        var reportedErrors = [Error]()
        storage.errorClosure = { reportedErrors.append($0) }
        let restored: MLDSA65.PrivateKey? = storage.value(forKey: "corrupted")
        XCTAssertNil(restored)
        XCTAssertFalse(reportedErrors.isEmpty)
    }

    func testAlgorithmMismatchIsRejected() async throws {
        let storage = makeStorage()
        try storage.set(MLKEM768.PrivateKey.generate(), forKey: "key")
        var reportedErrors = [Error]()
        storage.errorClosure = { reportedErrors.append($0) }
        let wrongAlgorithm: MLKEM1024.PrivateKey? = storage.value(forKey: "key")
        XCTAssertNil(wrongAlgorithm)
        XCTAssertFalse(reportedErrors.isEmpty)
        let wrongFamily: MLDSA87.PrivateKey? = storage.value(forKey: "key")
        XCTAssertNil(wrongFamily)
    }

    func testWrongSymmetricKeyCannotReadKey() async throws {
        let delegate = SingletonStorageDelegate()
        try makeStorage(delegate: delegate).set(MLDSA87.PrivateKey(), forKey: "key")
        let other = makeStorage(delegate: delegate)
        var reportedErrors = [Error]()
        other.errorClosure = { reportedErrors.append($0) }
        let key: MLDSA87.PrivateKey? = other.value(forKey: "key")
        XCTAssertNil(key)
        XCTAssertFalse(reportedErrors.isEmpty)
    }

    func testTamperedCiphertextAndSignature() async throws {
        let privateKey = try MLKEM768.PrivateKey.generate()
        let result = try privateKey.publicKey.encapsulate()
        var tampered = result.encapsulated
        tampered[tampered.startIndex] ^= 0xFF
        // ML-KEM uses implicit rejection: tampering yields a different secret instead of an error.
        XCTAssertNotEqual(try privateKey.decapsulate(tampered), result.sharedSecret)
        XCTAssertThrowsError(try privateKey.decapsulate(Data(repeating: 0, count: 3)))
        let signingKey = try MLDSA65.PrivateKey()
        var signature = try signingKey.signature(for: message)
        signature[signature.startIndex] ^= 0xFF
        XCTAssertFalse(signingKey.publicKey.isValidSignature(signature, for: message))
        let other = try MLDSA65.PrivateKey()
        XCTAssertFalse(try other.publicKey.isValidSignature(signingKey.signature(for: message), for: message))
    }

    // MARK: Compatibility and concurrency

    func testLegacyValuesAndSymmetricKeysStillWork() async throws {
        let storage = makeStorage()
        storage.set("legacy", forKey: "string")
        try storage.set(MLKEM768.PrivateKey.generate(), forKey: "pq")
        XCTAssertEqual(storage.string(forKey: "string"), "legacy")
        let archived: [String]? = {
            storage.set(["legacy"], forKey: "array")
            return storage.value(forKey: "array")
        }()
        XCTAssertEqual(archived, ["legacy"])
        let key = SymmetricKey(size: .bits256)
        try storage.set(key.data, forKey: "symmetric")
        let restored: Data? = storage.data(forKey: "symmetric")
        XCTAssertEqual(restored, key.data)
    }

    func testNilRemovesKey() async throws {
        let storage = makeStorage()
        try storage.set(MLDSA65.PrivateKey(), forKey: "key")
        storage.set(nil as MLDSA65.PrivateKey?, forKey: "key")
        let key: MLDSA65.PrivateKey? = storage.value(forKey: "key")
        XCTAssertNil(key)
    }

    func testConcurrentAccess() async throws {
        let storage = makeStorage()
        let privateKey = try MLDSA65.PrivateKey()
        storage.set(privateKey, forKey: "key")
        let expected = privateKey.publicKey.rawRepresentation
        let tasks = (0 ..< 20).map { _ in
            Task { @StorageActor () -> Data? in
                let key: MLDSA65.PrivateKey? = storage.value(forKey: "key")
                return key?.publicKey.rawRepresentation
            }
        }
        var publicKeys = [Data?]()
        for task in tasks {
            await publicKeys.append(task.value)
        }
        XCTAssertEqual(publicKeys.count, 20)
        XCTAssertTrue(publicKeys.allSatisfy { $0 == expected })
    }

    // MARK: Keychain

    func testKeychainPropertyWrapperPersistsKey() async throws {
        let privateKey = try MLDSA65.PrivateKey()
        let wrapper = Keychain<MLDSA65.PrivateKey>("pqKeychainSigning")
        wrapper.wrappedValue = privateKey
        guard let restored = wrapper.wrappedValue else {
            // `swift test` on macOS lacks keychain entitlements (see KeychainTests); run through Xcode to cover this.
            throw XCTSkip("Keychain unavailable in this environment (missing entitlement).")
        }
        defer { wrapper.wrappedValue = nil }
        XCTAssertEqual(restored.publicKey.rawRepresentation, privateKey.publicKey.rawRepresentation)
    }

    // MARK: Secure Enclave

    func testSecureEnclaveKeysRoundTrip() async throws {
        guard SecureEnclave.isAvailable else {
            throw XCTSkip("Secure Enclave is not available in this environment.")
        }
        let storage = makeStorage()
        let signingKey: SecureEnclave.MLDSA65.PrivateKey
        let kemKey: SecureEnclave.MLKEM768.PrivateKey
        do {
            signingKey = try SecureEnclave.MLDSA65.PrivateKey()
            kemKey = try SecureEnclave.MLKEM768.PrivateKey.generate()
        } catch {
            throw XCTSkip("Secure Enclave post-quantum keys unavailable: \(error)")
        }
        storage.set(signingKey, forKey: "se-sign")
        storage.set(kemKey, forKey: "se-kem")
        let restoredSigning: SecureEnclave.MLDSA65.PrivateKey? = storage.value(forKey: "se-sign")
        let restoredKEM: SecureEnclave.MLKEM768.PrivateKey? = storage.value(forKey: "se-kem")
        let signature = try XCTUnwrap(restoredSigning).signature(for: message)
        XCTAssertTrue(signingKey.publicKey.isValidSignature(signature, for: message))
        let result = try kemKey.publicKey.encapsulate()
        XCTAssertEqual(try XCTUnwrap(restoredKEM).decapsulate(result.encapsulated), result.sharedSecret)
    }
}
