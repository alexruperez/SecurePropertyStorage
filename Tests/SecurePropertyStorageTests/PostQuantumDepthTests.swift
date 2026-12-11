// swiftformat:disable redundantAsync
// swiftlint:disable file_length type_body_length line_length multiline_arguments
// swiftlint:disable number_separator conditional_returns_on_newline
// Disabled on purpose: FIPS 203/204 and X-Wing sizes are literal constants and the fuzzing helpers take many arguments.
// Test methods are `async` on purpose: it makes XCTest run them on `StorageActor` instead of the main thread.

import CryptoKit
@testable import Singleton
@testable import Storage
@testable import UserDefault
import XCTest

/// In-depth tests: FIPS/X-Wing size conformance, fuzzing of serialized representations, every storage backend,
/// property wrappers, authentication tags and legacy (pre-post-quantum) golden data.
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
@StorageActor
final class PostQuantumDepthTests: XCTestCase {
    private let message = Data("deep".utf8)

    private func makeStorage(delegate: StorageDelegate = SingletonStorageDelegate(),
                             symmetricKey: SymmetricKey = SymmetricKey(size: .bits256),
                             authenticationTag: Data? = nil) -> DelegatedStorage {
        DelegatedStorage(delegate, symmetricKey: symmetricKey, authenticationTag: authenticationTag)
    }

    // MARK: Standard conformance (sizes from FIPS 203, FIPS 204 and draft-connolly-cfrg-xwing-kem)

    func testPublicKeyAndCiphertextSizes() async throws {
        let mlkem768 = try MLKEM768.PrivateKey.generate()
        XCTAssertEqual(mlkem768.publicKey.rawRepresentation.count, 1184)
        XCTAssertEqual(try mlkem768.publicKey.encapsulate().encapsulated.count, 1088)
        let mlkem1024 = try MLKEM1024.PrivateKey.generate()
        XCTAssertEqual(mlkem1024.publicKey.rawRepresentation.count, 1568)
        XCTAssertEqual(try mlkem1024.publicKey.encapsulate().encapsulated.count, 1568)
        let xwing = try XWingMLKEM768X25519.PrivateKey.generate()
        XCTAssertEqual(xwing.publicKey.rawRepresentation.count, 1216)
        XCTAssertEqual(try xwing.publicKey.encapsulate().encapsulated.count, 1120)
        let mldsa65 = try MLDSA65.PrivateKey()
        XCTAssertEqual(mldsa65.publicKey.rawRepresentation.count, 1952)
        XCTAssertEqual(try mldsa65.signature(for: message).count, 3309)
        let mldsa87 = try MLDSA87.PrivateKey()
        XCTAssertEqual(mldsa87.publicKey.rawRepresentation.count, 2592)
        XCTAssertEqual(try mldsa87.signature(for: message).count, 4627)
    }

    func testSharedSecretsAre256Bits() async throws {
        let mlkem = try MLKEM768.PrivateKey.generate()
        XCTAssertEqual(try mlkem.publicKey.encapsulate().sharedSecret.bitCount, 256)
        let xwing = try XWingMLKEM768X25519.PrivateKey.generate()
        XCTAssertEqual(try xwing.publicKey.encapsulate().sharedSecret.bitCount, 256)
    }

    func testRestoredPrivateKeyIsStableAndKeysAreUnique() async throws {
        let storage = makeStorage()
        let first = try MLDSA87.PrivateKey()
        let second = try MLDSA87.PrivateKey()
        XCTAssertNotEqual(first.publicKey.rawRepresentation, second.publicKey.rawRepresentation)
        storage.set(first, forKey: "key")
        for _ in 0 ..< 5 {
            let restored: MLDSA87.PrivateKey? = storage.value(forKey: "key")
            XCTAssertEqual(restored?.publicKey.rawRepresentation, first.publicKey.rawRepresentation)
            XCTAssertEqual(restored?.integrityCheckedRepresentation, first.integrityCheckedRepresentation)
        }
        let kemOne = try MLKEM768.PrivateKey.generate().publicKey
        XCTAssertNotEqual(try kemOne.encapsulate().sharedSecret, try kemOne.encapsulate().sharedSecret)
    }

    // MARK: Fuzzing serialized representations

    private func assertEveryTruncationAndFlipIsRejected<Key: StorageKeyConvertible>(_ type: Key.Type,
                                                                                    representation: Data,
                                                                                    stride: Int,
                                                                                    flipRange: Range<Int>?,
                                                                                    file: StaticString = #filePath,
                                                                                    line: UInt = #line) {
        XCTAssertNoThrow(try Key(storageRepresentation: representation), file: file, line: line)
        XCTAssertThrowsError(try Key(storageRepresentation: Data()), file: file, line: line)
        XCTAssertThrowsError(try Key(storageRepresentation: Data(repeating: 0, count: representation.count + 1)),
                             file: file, line: line)
        XCTAssertThrowsError(try Key(storageRepresentation: representation + Data([0])), file: file, line: line)
        for length in Swift.stride(from: 1, to: representation.count, by: stride) {
            XCTAssertThrowsError(try Key(storageRepresentation: representation.prefix(length)),
                                 "truncated to \(length)", file: file, line: line)
        }
        guard let flipRange else { return }
        for index in Swift.stride(from: flipRange.lowerBound, to: flipRange.upperBound, by: stride) {
            var corrupted = representation
            corrupted[index] ^= 0x01
            XCTAssertThrowsError(try Key(storageRepresentation: corrupted), "flip at \(index)", file: file, line: line)
        }
    }

    func testPrivateKeysRejectTruncationAndBitFlips() async throws {
        // Measured on the SDK: ML-DSA and X-Wing reject a flip at any byte; ML-KEM only within the first 32 bytes
        // of its 96-byte representation (bytes 32...63 are accepted by CryptoKit). AES-GCM covers it at rest.
        try assertEveryTruncationAndFlipIsRejected(MLKEM768.PrivateKey.self,
                                                   representation: MLKEM768.PrivateKey.generate().storageRepresentation,
                                                   stride: 3, flipRange: 0 ..< 32)
        try assertEveryTruncationAndFlipIsRejected(MLKEM1024.PrivateKey.self,
                                                   representation: MLKEM1024.PrivateKey.generate().storageRepresentation,
                                                   stride: 3, flipRange: 0 ..< 32)
        try assertEveryTruncationAndFlipIsRejected(MLDSA65.PrivateKey.self,
                                                   representation: MLDSA65.PrivateKey().storageRepresentation,
                                                   stride: 7, flipRange: 0 ..< 64)
        try assertEveryTruncationAndFlipIsRejected(MLDSA87.PrivateKey.self,
                                                   representation: MLDSA87.PrivateKey().storageRepresentation,
                                                   stride: 7, flipRange: 0 ..< 64)
        try assertEveryTruncationAndFlipIsRejected(XWingMLKEM768X25519.PrivateKey.self,
                                                   representation: XWingMLKEM768X25519.PrivateKey.generate()
                                                       .storageRepresentation,
                                                   stride: 7, flipRange: 0 ..< 64)
    }

    func testPublicKeysRejectTruncationAndExtension() async throws {
        // Public keys carry no checksum: a bit flip may legitimately parse, so only the length is enforced.
        try assertEveryTruncationAndFlipIsRejected(MLKEM768.PublicKey.self,
                                                   representation: MLKEM768.PrivateKey.generate().publicKey
                                                       .storageRepresentation,
                                                   stride: 53, flipRange: nil)
        try assertEveryTruncationAndFlipIsRejected(MLKEM1024.PublicKey.self,
                                                   representation: MLKEM1024.PrivateKey.generate().publicKey
                                                       .storageRepresentation,
                                                   stride: 53, flipRange: nil)
        try assertEveryTruncationAndFlipIsRejected(MLDSA65.PublicKey.self,
                                                   representation: MLDSA65.PrivateKey().publicKey.storageRepresentation,
                                                   stride: 53, flipRange: nil)
        try assertEveryTruncationAndFlipIsRejected(MLDSA87.PublicKey.self,
                                                   representation: MLDSA87.PrivateKey().publicKey.storageRepresentation,
                                                   stride: 53, flipRange: nil)
        try assertEveryTruncationAndFlipIsRejected(XWingMLKEM768X25519.PublicKey.self,
                                                   representation: XWingMLKEM768X25519.PrivateKey.generate().publicKey
                                                       .storageRepresentation,
                                                   stride: 53, flipRange: nil)
    }

    func testCrossAlgorithmRepresentationsAreRejected() async throws {
        let kem768 = try MLKEM768.PrivateKey.generate().storageRepresentation
        let kem1024 = try MLKEM1024.PrivateKey.generate().storageRepresentation
        let dsa65 = try MLDSA65.PrivateKey().storageRepresentation
        let dsa87 = try MLDSA87.PrivateKey().storageRepresentation
        let xwing = try XWingMLKEM768X25519.PrivateKey.generate().storageRepresentation
        XCTAssertThrowsError(try MLKEM1024.PrivateKey(storageRepresentation: kem768))
        XCTAssertThrowsError(try MLKEM768.PrivateKey(storageRepresentation: kem1024))
        XCTAssertThrowsError(try MLDSA87.PrivateKey(storageRepresentation: dsa65))
        XCTAssertThrowsError(try MLDSA65.PrivateKey(storageRepresentation: dsa87))
        XCTAssertThrowsError(try MLKEM768.PrivateKey(storageRepresentation: xwing))
        XCTAssertThrowsError(try XWingMLKEM768X25519.PrivateKey(storageRepresentation: kem768))
        XCTAssertThrowsError(try MLDSA65.PrivateKey(storageRepresentation: kem768))
        XCTAssertThrowsError(try MLKEM768.PublicKey(storageRepresentation: MLKEM1024.PrivateKey.generate()
                .publicKey.storageRepresentation))
        XCTAssertThrowsError(try MLDSA65.PublicKey(storageRepresentation: MLDSA87.PrivateKey().publicKey
                .storageRepresentation))
    }

    func testPublicKeyCannotBeRestoredAsPrivateKey() async throws {
        let storage = makeStorage()
        try storage.set(MLDSA65.PrivateKey().publicKey, forKey: "public")
        var reported = [Error]()
        storage.errorClosure = { reported.append($0) }
        let privateKey: MLDSA65.PrivateKey? = storage.value(forKey: "public")
        XCTAssertNil(privateKey)
        XCTAssertEqual(reported.count, 1)
    }

    // MARK: Encapsulation / signature negatives

    func testKEMNegativeCases() async throws {
        for _ in 0 ..< 3 {
            let key = try MLKEM1024.PrivateKey.generate()
            let result = try key.publicKey.encapsulate()
            XCTAssertEqual(try key.decapsulate(result.encapsulated), result.sharedSecret)
            XCTAssertThrowsError(try key.decapsulate(Data()))
            XCTAssertThrowsError(try key.decapsulate(result.encapsulated.dropLast()))
            XCTAssertThrowsError(try key.decapsulate(result.encapsulated + Data([0])))
            let other = try MLKEM1024.PrivateKey.generate()
            XCTAssertNotEqual(try other.decapsulate(result.encapsulated), result.sharedSecret)
        }
        let xwing = try XWingMLKEM768X25519.PrivateKey.generate()
        let result = try xwing.publicKey.encapsulate()
        XCTAssertThrowsError(try xwing.decapsulate(Data()))
        XCTAssertThrowsError(try xwing.decapsulate(result.encapsulated.dropLast()))
        var tampered = result.encapsulated
        tampered[tampered.endIndex - 1] ^= 0xFF
        let tamperedSecret = try? xwing.decapsulate(tampered)
        XCTAssertNotEqual(tamperedSecret, result.sharedSecret)
    }

    func testSignatureNegativeCases() async throws {
        let key = try MLDSA87.PrivateKey()
        let context = Data("ctx".utf8)
        let signature = try key.signature(for: message, context: context)
        XCTAssertTrue(key.publicKey.isValidSignature(signature, for: message, context: context))
        XCTAssertFalse(key.publicKey.isValidSignature(signature, for: message, context: Data("other".utf8)))
        XCTAssertFalse(key.publicKey.isValidSignature(signature, for: message))
        XCTAssertFalse(key.publicKey.isValidSignature(Data(), for: message))
        XCTAssertFalse(key.publicKey.isValidSignature(signature.dropLast(), for: message))
        XCTAssertFalse(key.publicKey.isValidSignature(signature + Data([0]), for: message))
        XCTAssertFalse(key.publicKey.isValidSignature(Data(repeating: 0, count: signature.count), for: message))
        XCTAssertFalse(try MLDSA87.PrivateKey().publicKey.isValidSignature(signature, for: message, context: context))
        for index in stride(from: 0, to: signature.count, by: 211) {
            var flipped = signature
            flipped[index] ^= 0x01
            XCTAssertFalse(key.publicKey.isValidSignature(flipped, for: message, context: context), "flip \(index)")
        }
        XCTAssertTrue(try key.publicKey.isValidSignature(key.signature(for: Data()), for: Data()))
    }

    func testRestoredKeysInteroperateWithFreshKeys() async throws {
        // A signature made before storing verifies with the restored public key, and the other way around.
        let storage = makeStorage()
        let signer = try MLDSA65.PrivateKey()
        let signature = try signer.signature(for: message)
        storage.set(signer.publicKey, forKey: "public")
        storage.set(signer, forKey: "private")
        let restoredPublic: MLDSA65.PublicKey? = storage.value(forKey: "public")
        let restoredPrivate: MLDSA65.PrivateKey? = storage.value(forKey: "private")
        XCTAssertTrue(try XCTUnwrap(restoredPublic).isValidSignature(signature, for: message))
        XCTAssertTrue(try signer.publicKey.isValidSignature(XCTUnwrap(restoredPrivate).signature(for: message),
                                                            for: message))
        let kem = try XWingMLKEM768X25519.PrivateKey.generate()
        let encapsulation = try kem.publicKey.encapsulate()
        storage.set(kem, forKey: "xwing")
        let restoredKEM: XWingMLKEM768X25519.PrivateKey? = storage.value(forKey: "xwing")
        XCTAssertEqual(try XCTUnwrap(restoredKEM).decapsulate(encapsulation.encapsulated), encapsulation.sharedSecret)
    }

    // MARK: Storage backends and wrappers

    func testSingletonStorageAndWrappers() async throws {
        let storage = SingletonStorage(SingletonStorageDelegate())
        let key = try MLKEM768.PrivateKey.generate()
        let wrapper = Store<MLKEM768.PrivateKey, SingletonStorage>(storage, "pqKey")
        XCTAssertNil(wrapper.wrappedValue)
        wrapper.wrappedValue = key
        XCTAssertEqual(wrapper.wrappedValue?.publicKey.rawRepresentation, key.publicKey.rawRepresentation)
        let other = try MLKEM768.PrivateKey.generate()
        wrapper.wrappedValue = other
        XCTAssertEqual(wrapper.wrappedValue?.publicKey.rawRepresentation, other.publicKey.rawRepresentation)
        wrapper.wrappedValue = nil
        XCTAssertNil(wrapper.wrappedValue)
        let defaultKey = try MLDSA65.PrivateKey()
        let unwrapped = UnwrappedStore<MLDSA65.PrivateKey, SingletonStorage>(wrappedValue: defaultKey, storage, "unwrapped")
        XCTAssertEqual(unwrapped.wrappedValue.publicKey.rawRepresentation, defaultKey.publicKey.rawRepresentation)
        let replacement = try MLDSA65.PrivateKey()
        unwrapped.wrappedValue = replacement
        XCTAssertEqual(unwrapped.wrappedValue.publicKey.rawRepresentation, replacement.publicKey.rawRepresentation)
    }

    func testUserDefaultsBackendEncryptsAndRestores() async throws {
        let suite = "PostQuantumDepthTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let symmetricKey = SymmetricKey(size: .bits256)
        let storage = try XCTUnwrap(UserDefaultsStorage(suiteName: suite, symmetricKey: symmetricKey))
        let key = try MLDSA87.PrivateKey()
        storage.set(key, forKey: "pq")
        let restored: MLDSA87.PrivateKey? = storage.value(forKey: "pq")
        XCTAssertEqual(restored?.publicKey.rawRepresentation, key.publicKey.rawRepresentation)
        // Plaintext key material must never reach the backing store.
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        for (_, value) in defaults.dictionaryRepresentation() {
            if let data = value as? Data {
                XCTAssertNil(data.range(of: key.integrityCheckedRepresentation.prefix(64)))
            }
        }
        let wrongKeyStorage = try XCTUnwrap(UserDefaultsStorage(suiteName: suite, symmetricKey: SymmetricKey(size: .bits256)))
        let denied: MLDSA87.PrivateKey? = wrongKeyStorage.value(forKey: "pq")
        XCTAssertNil(denied)
    }

    func testAuthenticationTagIsEnforcedForKeys() async throws {
        let delegate = SingletonStorageDelegate()
        let symmetricKey = SymmetricKey(size: .bits256)
        let tagged = makeStorage(delegate: delegate, symmetricKey: symmetricKey, authenticationTag: Data("tag".utf8))
        let key = try MLKEM768.PrivateKey.generate()
        tagged.set(key, forKey: "key")
        let readTagged: MLKEM768.PrivateKey? = tagged.value(forKey: "key")
        XCTAssertNotNil(readTagged)
        let wrongTag = makeStorage(delegate: delegate, symmetricKey: symmetricKey, authenticationTag: Data("x".utf8))
        var reported = [Error]()
        wrongTag.errorClosure = { reported.append($0) }
        let denied: MLKEM768.PrivateKey? = wrongTag.value(forKey: "key")
        XCTAssertNil(denied)
        XCTAssertFalse(reported.isEmpty)
        let noTag: MLKEM768.PrivateKey? = makeStorage(delegate: delegate, symmetricKey: symmetricKey).value(forKey: "key")
        XCTAssertNil(noTag)
    }

    func testStoredCiphertextTamperingIsDetected() async throws {
        let delegate = SingletonStorageDelegate()
        let storage = makeStorage(delegate: delegate)
        try storage.set(MLDSA65.PrivateKey(), forKey: "key")
        let hashed = storage.hash("key")
        let sealed: Data = try XCTUnwrap(delegate.data(forKey: hashed))
        for index in stride(from: 0, to: sealed.count, by: 397) {
            var tampered = sealed
            tampered[index] ^= 0x01
            delegate.set(tampered, forKey: hashed)
            var reported = [Error]()
            storage.errorClosure = { reported.append($0) }
            let restored: MLDSA65.PrivateKey? = storage.value(forKey: "key")
            XCTAssertNil(restored, "tamper at \(index)")
            XCTAssertEqual(reported.count, 1, "tamper at \(index)")
        }
    }

    func testStorageKeysDoNotCollideAndOverwriteIsSafe() async throws {
        let storage = makeStorage()
        let signing = try MLDSA65.PrivateKey()
        let kem = try MLKEM768.PrivateKey.generate()
        storage.set(signing, forKey: "a")
        storage.set(kem, forKey: "b")
        storage.set("text", forKey: "c")
        let restoredSigning: MLDSA65.PrivateKey? = storage.value(forKey: "a")
        let restoredKEM: MLKEM768.PrivateKey? = storage.value(forKey: "b")
        XCTAssertEqual(restoredSigning?.publicKey.rawRepresentation, signing.publicKey.rawRepresentation)
        XCTAssertEqual(restoredKEM?.publicKey.rawRepresentation, kem.publicKey.rawRepresentation)
        XCTAssertEqual(storage.string(forKey: "c"), "text")
        storage.remove(forKey: "a")
        let removed: MLDSA65.PrivateKey? = storage.value(forKey: "a")
        XCTAssertNil(removed)
        let stillThere: MLKEM768.PrivateKey? = storage.value(forKey: "b")
        XCTAssertNotNil(stillThere)
    }

    // MARK: Concurrency

    func testConcurrentGenerateStoreAndRestoreAcrossAlgorithms() async throws {
        let storage = makeStorage()
        let tasks = (0 ..< 24).map { index in
            Task { @StorageActor () -> Bool in
                let name = "key-\(index)"
                switch index % 3 {
                case 0:
                    let key = try MLDSA65.PrivateKey()
                    storage.set(key, forKey: name)
                    let restored: MLDSA65.PrivateKey? = storage.value(forKey: name)
                    return restored?.publicKey.rawRepresentation == key.publicKey.rawRepresentation
                case 1:
                    let key = try MLKEM1024.PrivateKey.generate()
                    storage.set(key, forKey: name)
                    let restored: MLKEM1024.PrivateKey? = storage.value(forKey: name)
                    let result = try key.publicKey.encapsulate()
                    return try restored?.decapsulate(result.encapsulated) == result.sharedSecret
                default:
                    let key = try XWingMLKEM768X25519.PrivateKey.generate()
                    storage.set(key, forKey: name)
                    let restored: XWingMLKEM768X25519.PrivateKey? = storage.value(forKey: name)
                    return restored?.publicKey.rawRepresentation == key.publicKey.rawRepresentation
                }
            }
        }
        var results = [Bool]()
        for task in tasks {
            try await results.append(task.value)
        }
        XCTAssertEqual(results.count, 24)
        XCTAssertTrue(results.allSatisfy(\.self))
    }

    // MARK: Legacy (pre-post-quantum) data

    /// Golden values produced by the library *before* post-quantum support (commit `0fcbf13`) with a fixed key.
    private let legacyHash = "e957e67681af00c690603ee7c4a2998854f68367161dc702c992210365c994afd927972301cffc8317fbe89be8e9db1453124e1b0d81795e36a4be57cd8b0c68"
    private let legacyPlain = "7d204b3ce3d5c519d684bea13b81c4221d6a6338cd979e3ff8bb3f9fef5c7d905eab63956d4b24ef9a"
    private let legacyTagged = "c3d30b21e870bd5b8e40046d4c9a79265c8f0dc64e199f528c0b57a6db9f57e0f726697fc028a31753"

    private func data(hex: String) -> Data {
        Data(stride(from: 0, to: hex.count, by: 2).map {
            let start = hex.index(hex.startIndex, offsetBy: $0)
            return UInt8(hex[start ..< hex.index(start, offsetBy: 2)], radix: 16)!
        })
    }

    func testLegacyEncryptedValuesRemainReadable() async {
        let symmetricKey = SymmetricKey(data: Data((0 ..< 32).map { UInt8($0) }))
        for (sealed, tag) in [(legacyPlain, nil), (legacyTagged, Data("tag".utf8))] as [(String, Data?)] {
            let delegate = SingletonStorageDelegate()
            let storage = makeStorage(delegate: delegate, symmetricKey: symmetricKey, authenticationTag: tag)
            XCTAssertEqual(storage.hash("fixtureKey"), legacyHash)
            delegate.set(data(hex: sealed), forKey: legacyHash)
            XCTAssertEqual(storage.string(forKey: "fixtureKey"), "legacy-secret")
            let value: String? = storage.value(forKey: "fixtureKey")
            XCTAssertNil(value, "legacy NSCoding lookup semantics are unchanged for non-key types")
        }
    }

    func testNewStorageFormatIsUnchangedForLegacyTypes() async throws {
        // Same key + same API must still produce a sealed box with the legacy layout: nonce(12) + ciphertext + tag(16).
        let delegate = SingletonStorageDelegate()
        let storage = makeStorage(delegate: delegate)
        storage.set("legacy-secret", forKey: "k")
        let sealed: Data = try XCTUnwrap(delegate.data(forKey: storage.hash("k")))
        XCTAssertEqual(sealed.count, 12 + "legacy-secret".utf8.count + 16)
        let key = try MLKEM768.PrivateKey.generate()
        storage.set(key, forKey: "pq")
        let pqSealed: Data = try XCTUnwrap(delegate.data(forKey: storage.hash("pq")))
        XCTAssertEqual(pqSealed.count, 12 + key.integrityCheckedRepresentation.count + 16)
    }

    func testLegacyValuesStillRoundTripThroughAllValueKinds() async throws {
        let storage = makeStorage()
        storage.set(7, forKey: "int")
        storage.set(true, forKey: "bool")
        storage.set(["a", "b"], forKey: "array")
        storage.set(URL(string: "https://example.com"), forKey: "url")
        storage.set(encodable: ["k": 1], forKey: "codable")
        XCTAssertEqual(storage.integer(forKey: "int"), 7)
        XCTAssertTrue(storage.bool(forKey: "bool"))
        XCTAssertEqual(storage.stringArray(forKey: "array"), ["a", "b"])
        XCTAssertEqual(storage.url(forKey: "url"), URL(string: "https://example.com"))
        let codable: [String: Int]? = storage.decodable(forKey: "codable")
        XCTAssertEqual(codable, ["k": 1])
        let symmetricKey = SymmetricKey(size: .bits256)
        try storage.set(symmetricKey.data, forKey: "symmetric")
        let restored: Data? = storage.data(forKey: "symmetric")
        XCTAssertEqual(restored, symmetricKey.data)
    }

    // MARK: Secure Enclave

    func testSecureEnclaveAllAlgorithmsAndNegatives() async throws {
        guard SecureEnclave.isAvailable else {
            throw XCTSkip("Secure Enclave is not available in this environment.")
        }
        let storage = makeStorage()
        do {
            let kem1024 = try SecureEnclave.MLKEM1024.PrivateKey.generate()
            let dsa87 = try SecureEnclave.MLDSA87.PrivateKey()
            storage.set(kem1024, forKey: "kem1024")
            storage.set(dsa87, forKey: "dsa87")
            let restoredKEM: SecureEnclave.MLKEM1024.PrivateKey? = storage.value(forKey: "kem1024")
            let restoredDSA: SecureEnclave.MLDSA87.PrivateKey? = storage.value(forKey: "dsa87")
            let encapsulation = try kem1024.publicKey.encapsulate()
            XCTAssertEqual(try XCTUnwrap(restoredKEM).decapsulate(encapsulation.encapsulated),
                           encapsulation.sharedSecret)
            let signature = try XCTUnwrap(restoredDSA).signature(for: message)
            XCTAssertTrue(dsa87.publicKey.isValidSignature(signature, for: message))
            // The stored blob is the opaque Secure Enclave handle (it embeds the non-secret public key), not a seed.
            XCTAssertNotEqual(dsa87.dataRepresentation.count, 64)
            // Wrong algorithm, malformed and truncated blobs are rejected.
            // CryptoKit traps when a valid blob is restored under the wrong ML-DSA algorithm; the tag prevents it.
            XCTAssertThrowsError(try SecureEnclave.MLDSA65.PrivateKey(storageRepresentation: dsa87.storageRepresentation)) {
                XCTAssertEqual($0 as? StorageKeyError, .algorithmMismatch)
            }
            XCTAssertThrowsError(try SecureEnclave.MLDSA65.PrivateKey(storageRepresentation: dsa87.dataRepresentation))
            var reported = [Error]()
            storage.errorClosure = { reported.append($0) }
            let wrongType: SecureEnclave.MLDSA65.PrivateKey? = storage.value(forKey: "dsa87")
            XCTAssertNil(wrongType)
            XCTAssertEqual(reported.count, 1)
            XCTAssertThrowsError(try SecureEnclave.MLDSA87.PrivateKey(storageRepresentation: Data()))
            XCTAssertThrowsError(try SecureEnclave.MLDSA87.PrivateKey(storageRepresentation:
                dsa87.storageRepresentation.prefix(dsa87.storageRepresentation.count / 2)))
            XCTAssertThrowsError(try SecureEnclave.MLKEM1024.PrivateKey(storageRepresentation: Data(repeating: 1, count: 64)))
            // A software key's representation is not a Secure Enclave key.
            XCTAssertThrowsError(try SecureEnclave.MLDSA87.PrivateKey(storageRepresentation:
                MLDSA87.PrivateKey().integrityCheckedRepresentation))
        } catch let error as NSError where error.domain == NSOSStatusErrorDomain || error.domain == "CryptoKit.CryptoKitError" {
            throw XCTSkip("Secure Enclave post-quantum keys unavailable: \(error)")
        }
    }
}
// swiftlint:enable type_body_length line_length multiline_arguments
// swiftlint:enable number_separator conditional_returns_on_newline
