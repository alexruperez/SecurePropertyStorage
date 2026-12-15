// swiftformat:disable redundantAsync
// Test methods are `async` on purpose: it makes XCTest run them on `StorageActor` instead of the main thread.

import CryptoKit
import Keychain
@testable import Storage
@testable import UserDefault
import XCTest

@StorageActor private let userDefaultsWrapperDomain = "SecurePropertyStorage.wrappers.\(UUID().uuidString)"
@StorageActor private let userDefaultsWrapperStorage = UserDefaultsStorage(suiteName: userDefaultsWrapperDomain,
                                                                         symmetricKey: SymmetricKey(size: .bits256),
                                                                         authenticationTag: Data())!

enum UserDefaultsCodable: String, Codable {
    case test
    case alternative
}

@StorageActor private let userDefaultsTestDomain = "SecurePropertyStorage.tests.\(UUID().uuidString)"
@StorageActor let userDefaultsTagStorage = UserDefaultsStorage(suiteName: userDefaultsTestDomain,
                                                            symmetricKey: SymmetricKey(size: .bits256),
                                                            authenticationTag: Data())!

@StorageActor
private struct UserDefaultsWrapperValues {
    @Store(userDefaultsWrapperStorage, "userDefaultsTagStore")
    var userDefaultsTagStore: String?
    @Store(UserDefaultsStorage.standard, "userDefaultsStore")
    var userDefaultsStore: String?
    @UserDefault("userDefaults")
    var userDefaults: String?
    @Store(userDefaultsWrapperStorage, "userDefaultsTagDefault")
    var userDefaultsTagDefault = "tagDefault"
    @UserDefault("userDefaultsDefault")
    var userDefaultsDefault = "default"
    @CodableStore(userDefaultsWrapperStorage, "userDefaultsTagCodable")
    var userDefaultsTagCodable = UserDefaultsCodable.test
    @CodableUserDefault("userDefaultsCodable")
    var userDefaultsCodable = UserDefaultsCodable.test
    @UnwrappedStore(userDefaultsWrapperStorage, "unwrappedUserDefaultsTagDefault")
    var unwrappedUserDefaultsTagDefault = "tagDefault"
    @UnwrappedUserDefault("unwrappedUserDefaultsDefault")
    var unwrappedUserDefaultsDefault = "default"
    @UnwrappedCodableStore(userDefaultsWrapperStorage, "unwrappedUserDefaultsTagCodable")
    var unwrappedUserDefaultsTagCodable = UserDefaultsCodable.test
    @UnwrappedCodableUserDefault("unwrappedUserDefaultsCodable")
    var unwrappedUserDefaultsCodable = UserDefaultsCodable.test
}

@StorageActor
final class UserDefaultTests: XCTestCase {
    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: userDefaultsTestDomain)
    }

    func testUserDefault() async throws {
        do {
            _ = try SymmetricKey.loadOrGenerate()
        } catch {
            throw XCTSkip("Standard UserDefaults wrappers require access to the data protection Keychain.")
        }
        defer {
            UserDefaults().removePersistentDomain(forName: userDefaultsWrapperDomain)
            for key in ["userDefaultsStore", "userDefaults", "userDefaultsDefault", "userDefaultsCodable",
                        "unwrappedUserDefaultsDefault", "unwrappedUserDefaultsCodable"] {
                UserDefaultsStorage.standard.set(nil as String?, forKey: key)
            }
        }
        let fixture = UserDefaultsWrapperValues()
        fixture.userDefaultsStore = nil
        XCTAssertNil(fixture.userDefaultsStore)
        let test = "testUserDefault"
        fixture.userDefaults = test
        fixture.userDefaultsTagStore = test
        XCTAssertEqual(fixture.userDefaults, test)
        XCTAssertEqual(fixture.userDefaults, fixture.userDefaultsTagStore)
        let testRegister = "testRegister"
        UserDefaultsStorage.standard.register(defaults: ["userDefaults": testRegister,
                                                         "userDefaultsStore": testRegister])
        XCTAssertNotEqual(fixture.userDefaults, testRegister)
        XCTAssertEqual(fixture.userDefaultsStore, testRegister)
        XCTAssertEqual(fixture.userDefaults, fixture.userDefaultsTagStore)
        fixture.userDefaultsStore = test
        XCTAssertEqual(fixture.userDefaults, fixture.userDefaultsStore)
        XCTAssertEqual(fixture.userDefaults, fixture.userDefaultsTagStore)
        fixture.userDefaults = nil
        XCTAssertNil(fixture.userDefaults)
        XCTAssertNotEqual(fixture.userDefaults, fixture.userDefaultsTagStore)
        XCTAssertEqual(fixture.userDefaultsTagDefault, "tagDefault")
        XCTAssertEqual(fixture.userDefaultsDefault, "default")
        fixture.userDefaultsDefault = nil
        XCTAssertNil(fixture.userDefaultsDefault)
        XCTAssertEqual(fixture.userDefaultsTagCodable, .test)
        XCTAssertEqual(fixture.userDefaultsCodable, .test)
        fixture.userDefaultsCodable = nil
        XCTAssertNil(fixture.userDefaultsCodable)
        XCTAssertEqual(fixture.unwrappedUserDefaultsTagDefault, "tagDefault")
        XCTAssertEqual(fixture.unwrappedUserDefaultsDefault, "default")
        XCTAssertEqual(fixture.unwrappedUserDefaultsTagCodable, .test)
        XCTAssertEqual(fixture.unwrappedUserDefaultsCodable, .test)
        fixture.unwrappedUserDefaultsTagDefault = "tagDefaultAlternative"
        fixture.unwrappedUserDefaultsDefault = "defaultAlternative"
        fixture.unwrappedUserDefaultsTagCodable = .alternative
        fixture.unwrappedUserDefaultsCodable = .alternative
        XCTAssertEqual(fixture.unwrappedUserDefaultsTagDefault, "tagDefaultAlternative")
        XCTAssertEqual(fixture.unwrappedUserDefaultsDefault, "defaultAlternative")
        XCTAssertEqual(fixture.unwrappedUserDefaultsTagCodable, .alternative)
        XCTAssertEqual(fixture.unwrappedUserDefaultsCodable, .alternative)
    }

    func testUserDefaultArray() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testArray"
        let value = [1]
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.array(forKey: key) as? [Int], value)
    }

    func testUserDefaultSet() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testSet"
        let value = 1
        var set = Set<Int>()
        set.insert(value)
        userDefaults.set(set, forKey: key)
        XCTAssertEqual(userDefaults.set(forKey: key)?.randomElement(), value)
    }

    func testUserDefaultDictionary() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testDictionary"
        let value = [key: 1]
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.dictionary(forKey: key) as? [String: Int], value)
    }

    func testUserDefaultStringArray() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testStringArray"
        let value = [key]
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.stringArray(forKey: key), value)
    }

    func testUserDefaultInteger() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testInteger"
        let value = 1
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.integer(forKey: key), value)
    }

    func testUserDefaultFloat() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testFloat"
        let value: Float = 1
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.float(forKey: key), value)
    }

    func testUserDefaultDouble() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testDouble"
        let value: Double = 1
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.double(forKey: key), value)
    }

    func testUserDefaultBool() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testBool"
        let value = true
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.bool(forKey: key), value)
    }

    func testUserDefaultString() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testURL"
        let value = "testString"
        XCTAssertNotNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.string(forKey: key), value)
    }

    func testUserDefaultURL() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testURL"
        let value = URL(string: "https://github.com/alexruperez")
        XCTAssertNotNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.url(forKey: key), value)
    }

    func testUserDefaultArrayNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testArray"
        let value: [Any]? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertNil(userDefaults.array(forKey: key))
    }

    func testUserDefaultDictionaryNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testDictionary"
        let value: [String: Any]? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertNil(userDefaults.dictionary(forKey: key))
    }

    func testUserDefaultStringArrayNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testStringArray"
        let value: [String]? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertNil(userDefaults.stringArray(forKey: key))
    }

    func testUserDefaultIntegerNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testInteger"
        let value: Int? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.integer(forKey: key), 0)
    }

    func testUserDefaultFloatNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testFloat"
        let value: Float? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.float(forKey: key), 0)
    }

    func testUserDefaultDoubleNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testDouble"
        let value: Double? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertEqual(userDefaults.double(forKey: key), 0)
    }

    func testUserDefaultBoolNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testBool"
        let value: Bool? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertFalse(userDefaults.bool(forKey: key))
    }

    func testUserDefaultStringNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testString"
        let value: String? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertNil(userDefaults.string(forKey: key))
    }

    func testUserDefaultURLNil() async {
        let userDefaults = userDefaultsTagStorage
        let key = "testURL"
        let value: URL? = nil
        XCTAssertNil(value)
        userDefaults.set(value, forKey: key)
        XCTAssertNil(userDefaults.url(forKey: key))
    }
}
