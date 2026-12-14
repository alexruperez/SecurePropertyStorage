# 🔐 Secure Property Storage
> Helps you define secure storages for your properties using Swift *property wrappers*.

[![Twitter](https://img.shields.io/badge/me-%40alexruperez-blue)](http://alexruperez.com)
[![CI](https://github.com/alexruperez/SecurePropertyStorage/actions/workflows/ci.yml/badge.svg)](https://github.com/alexruperez/SecurePropertyStorage/actions/workflows/ci.yml)
[![Swift](https://img.shields.io/badge/swift-6-orange)](https://swift.org)
[![License](https://img.shields.io/github/license/alexruperez/SecurePropertyStorage)](LICENSE)
[![Swift Package Manager](https://img.shields.io/badge/Swift%20Package%20Manager-compatible-4BC51D.svg?style=flat)](https://swift.org/package-manager)
[![Carthage](https://img.shields.io/badge/Carthage-compatible-4BC51D.svg?style=flat)](https://github.com/Carthage/Carthage)
[![Bitrise](https://app.bitrise.io/app/4fed1af31836d3bc/status.svg?token=bYImtoKj0hxqCxnORhdgyg&branch=main)](https://app.bitrise.io/app/4fed1af31836d3bc)
[![Maintainability](https://api.codeclimate.com/v1/badges/bbf38ddca9a26703cefd/maintainability)](https://codeclimate.com/github/alexruperez/SecurePropertyStorage/maintainability)
[![codecov](https://codecov.io/gh/alexruperez/SecurePropertyStorage/graph/badge.svg?token=T3NNtLnmsA)](https://codecov.io/gh/alexruperez/SecurePropertyStorage)
[![Quality](https://api.codacy.com/project/badge/Grade/53a23dd2feca4b7ca8357c918c7d49c9)](https://app.codacy.com/gh/alexruperez/SecurePropertyStorage/dashboard)

## 🌟 Features

`@UserDefault`, `@Keychain` and `@Singleton` hash storage entry names (`StoreKey`) with [SHA-512](https://en.wikipedia.org/wiki/SHA-2) and encrypt and authenticate serialized values with [AES-GCM](https://en.wikipedia.org/wiki/Galois/Counter_Mode). The default symmetric encryption key is 256 bits and is loaded from or generated in the Keychain. `UserDefaultsStorage.standard` and the default `KeychainStorage` initializer retry Keychain access on subsequent operations after a failure. `SingletonStorage` uses a process-local key with its built-in in-memory delegate. Custom storage configurations can supply their own symmetric key.

Version 1.0.0 also supports storing CryptoKit **post-quantum keys** (ML-KEM, ML-DSA and hybrid X-Wing), including supported Secure Enclave key types. This extends the types of keys you can persist; the storage encryption remains AES-GCM. See [Post-quantum keys](#-post-quantum-keys-ios-26--macos-26-and-later) for availability and examples.

`@Inject` keeps dependency instances in memory without serializing or encrypting them. Keychain access depends on entitlements, accessibility and sharing settings. See [Security scope and limitations](https://github.com/alexruperez/SecurePropertyStorage/blob/main/SECURITY.md#storage-protection-and-key-management), including guidance on Keychain failures and explicit key management.

## 🐒 Basic usage

### @UserDefault

This property wrapper will store your property in [UserDefaults](https://developer.apple.com/documentation/foundation/userdefaults) using `StoreKey` (any `String` but i recommend you a String typed enum).
An optional wrapper writes a non-nil initial value only when the entry is missing. Creating another wrapper preserves the stored value. An initial `nil` makes no write. Assigning `nil` later explicitly removes the encrypted entry. If you implement your own `Storage` for `@CodableStore`, implement `register(encodable:forKey:)` using your backend's reliable existence check. The default does not write when the backend cannot distinguish an absent entry from a failed read.

```swift
@UserDefault(<#StoreKey#>)
var yourProperty: YourType? = yourDefaultValueIfNeeded
```

[`UserDefaultsStorage`](Sources/UserDefault/UserDefaultsStorage.swift) is also available. It implements `Storage` using [`UserDefaults`](https://developer.apple.com/documentation/foundation/userdefaults) as its backing store and `DelegatedStorage` for encrypted property values, with a configurable suite name. Use `setEncryptedData(_:forKey:)` and `readEncryptedData(forKey:)` for sensitive byte buffers. `setRawData(_:forKey:)` and `readRawData(forKey:)` explicitly access the backing store. The old low-level overloads still access the backing bytes directly and are deprecated on `UserDefaultsStorage`. The same operations through a generic `Storage` value still access backing bytes without a deprecation warning. Use `UserDefaultsStorage.withKeychainKey()` for new explicit instances with the same retry behavior as `standard`, or supply your own symmetric key and suite.

### @Keychain

This property wrapper will store your property in [Keychain](https://developer.apple.com/documentation/security/keychain_services) using `StoreKey`.

```swift
@Keychain(<#StoreKey#>)
var yourProperty: YourType? = yourDefaultValueIfNeeded
```

[`KeychainStorage`](Sources/Keychain/KeychainStorage.swift) is also available, with configurable accessibility, access group and synchronization. Items default to `kSecAttrAccessibleWhenUnlocked` with synchronization disabled. Keep synchronization disabled for device-bound Secure Enclave keys. Configuring these item attributes does not change the separate symmetric key used to encrypt property values.

### @Singleton

This property wrapper will store your property in a memory [singleton](https://en.wikipedia.org/wiki/Singleton_pattern),  every property with the same wrapper and key can access or modify the value from wherever it is.

```swift
@Singleton(<#StoreKey#>)
var yourProperty: YourType? = yourDefaultValueIfNeeded
```

As `KeychainStorage`, [`SingletonStorage`](Sources/Singleton/SingletonStorage.swift) is also available.

### @Inject

This property wrapper is similar to `@Singleton` but, together with `@Register`, will inject your dependencies. More details in [Dependency Injection usage](#-dependency-injection-usage) guide.

```swift
@Inject
var yourDependency: YourProtocol?
```

As `SingletonStorage`, [`InjectStorage`](Sources/Inject/InjectStorage.swift) is also available.

### @Store

This is a custom wrapper, you can define your own [`Storage`](Sources/Storage/Storage.swift) protocol implementation.

```swift
@Store(<#YourStorage#>, <#StoreKey#>)
var yourProperty: YourType? = yourDefaultValueIfNeeded
```

As `InjectStorage`, [`DelegatedStorage`](Sources/Storage/DelegatedStorage.swift) is also available with all the magic of this library.

## 🧙‍♂️ Codable usage

If your property conforms [`Codable`](https://developer.apple.com/documentation/swift/codable) protocol, just add `Codable` keyword as prefix of your property wrapper.

- **@CodableUserDefault**
- **@CodableKeychain**
- **@CodableSingleton**
- **@CodableStore**

## 🥡 Unwrapped usage

To avoid continually unwrapping your property, just add `Unwrapped` keyword as prefix of your property wrapper, assign a default value (mandatory except for `@UnwrappedInject`), and it will return stored value or default value, but your property will always be there for you.

- **@UnwrappedUserDefault**
- **@UnwrappedKeychain**
- **@UnwrappedSingleton**
- **@UnwrappedInject**
- **@UnwrappedStore**

## 🥡 + 🧙‍♂️ Combo usage

You can also combine previous cases in case you need it, unwrapped first please.

- **@UnwrappedCodableUserDefault**
- **@UnwrappedCodableKeychain**
- **@UnwrappedCodableSingleton**
- **@UnwrappedCodableStore**

## 💉 Dependency Injection usage

<details>
<summary><b>@Register</b> (<i>click to expand</i>)</summary>

This property wrapper will register the implementations of your dependencies.
Register them wherever you want before inject it, but be sure to do it only once (except if you use qualifiers), for example, in an `Injector` class.
You can register through a protocol or directly using your class implementation.

```swift
@Register
var yourDependency: YourProtocol = YourImplementation()

@Register
var yourDependency = YourImplementation()
```

You can also define a closure that builds your dependency.
Just remember cast your dependency if you are going to inject it through a protocol.

```swift
@Register
var yourDependency = {
    YourImplementation() as YourProtocol
}

@Register
var yourDependency = {
    YourImplementation()
}
```

You can also register your dependencies only after the moment someone tries to inject them and you haven't registered them yet,
for this you can use the error closure.

```swift
InjectStorage.standard.errorClosure = { error in
    if case InjectError.notFound = error {
        YourImplementation.register()
    }
}
```

You can get this syntactic sugar because you can now use property wrappers in function parameters.

```swift
static func register(@Register yourDependency: YourProtocol = YourImplementation()) {}
```

</details>

<details>
<summary><b>@Inject</b> and <b>@UnwrappedInject</b> (<i>click to expand</i>)</summary>

These property wrappers injects your dependencies `@Register` implementations.

```swift
@Inject
var yourDependency: YourProtocol?

@Inject
var yourDependency: YourImplementation?

@UnwrappedInject
var yourUnwrappedDependency: YourProtocol

@UnwrappedInject
var yourUnwrappedDependency: YourImplementation
```

#### Scope

Because these property wrappers works similarly to `@Singleton`, the default scope is `.singleton`, but if you use builder closures on `@Register`, you can modify them to inject a single instance.

```swift
@Inject(.instance)
var yourDependency: YourProtocol?

@UnwrappedInject(.instance)
var yourUnwrappedDependency: YourProtocol
```
</details>

<details>
<summary><b>@InjectWith</b> and <b>@UnwrappedInjectWith</b> (<i>click to expand</i>)</summary>

Your dependency may need parameters when injecting, you can pass them with these property wrappers.
Simply define a model with your dependency parameters  and pass it.
It will inject a new instance built with these parameters.

```swift
@Register
var yourDependency = { parameters in
    YourImplementation(parameters) as YourProtocol
}

@Inject(YourParameters())
var yourDependency: YourProtocol?

@UnwrappedInject(YourParameters())
var yourUnwrappedDependency: YourProtocol
```
</details>

<details>
<summary><b>Qualifiers</b> (<i>click to expand</i>)</summary>

You can use [qualifiers](https://javaee.github.io/tutorial/cdi-basic006.html) to provide various implementations of a particular dependency. A qualifier is just a `@objc protocol` that you apply to a `class`.

For example, you could declare `Dog` and `Cat` qualifier protocols and apply it to another class that conforms `Animal` protocol. To declare this qualifier, use the following code:

```swift
protocol Animal {
  func sound()
}

@objc protocol Dog {}

@objc protocol Cat {}
```

You can then define multiple classes that conforms `Animal` protocol and uses this qualifiers:

```swift
class DogImplementation: Animal, Dog {
    func sound() { print("Woof!") }
}

class CatImplementation: Animal, Cat {
    func sound() { print("Meow!") }
}
```

Both implementations of the class can now be `@Register`:

```swift
@Register
var registerDog: Animal = DogImplementation()

@Register
var registerCat: Animal = CatImplementation()
```

To inject one or the other implementation, simply add the qualifier(s) to your `@Inject`:

```swift
@UnwrappedInject(Dog.self)
var dog: Animal

@UnwrappedInject(Cat.self)
var cat: Animal

dog.sound() // prints Woof!
cat.sound() // prints Meow!
```
</details>

<details>
<summary><b>Testing</b> (<i>click to expand</i>)</summary>

One of the advantages of dependency injection is that the code can be easily testable with mock implementation.
That is why there is a `Mock` qualifier that has priority over all, so you can have your dependencies defined in the app and create your mock in the test target simply by adding this qualifier.

```swift
// App target

class YourImplementation: YourProtocol {}

@Register
var yourDependency: YourProtocol = YourImplementation()

@Inject
var yourDependency: YourProtocol?
```

```swift
// Test target

class YourMock: YourProtocol, Mock {}

@Register
var yourDependency: YourProtocol = YourMock()
```
</details>

<details>
<summary><b>Groups</b> (<i>click to expand</i>)</summary>

When you have **a lot** of dependencies in your app, you may want to optimize dependency resolution.

You can group them using `@Register(group:)` and a `DependencyGroupKey`:

```swift
@Register(group: <#DependencyGroupKey#>)
var yourDependency: YourProtocol = YourImplementation()
```

`@Inject(group:)` will look for those dependencies only in that group:

```swift
@Inject(group: <#DependencyGroupKey#>)
var yourDependency: YourProtocol?
```
</details>

## Recovering unreadable entries

Storage that loads its key on demand, such as `UserDefaultsStorage.standard` and the default `KeychainStorage` initializer, refuses to replace an existing value it cannot authenticate. Set `errorClosure` on that storage to detect errors from property wrappers. A replacement that fails authentication reports `StorageError.existingEntryCannotBeAuthenticated`. This can mean a missing or different original key, different authentication data, or damage to the stored bytes. The error by itself does not identify the cause. The throwing `readEncryptedData(forKey:)` API distinguishes a missing `Data` entry from a failed read.

First check the Keychain access, original key, and configured `authenticationTag`. After restoring the original key or settings, reopen the storage before checking the value. Relaunch the process if you use `.standard`, which can keep a previously loaded key in memory. Back up the recovered value before making further changes. If you have confirmed it cannot be recovered and deliberately want to discard it, assign `nil` to an optional property wrapper or use the encrypted store's explicit removal API. Then write the replacement. For bytes in `UserDefaultsStorage`, use `try setEncryptedData(nil, forKey:)` before writing the new bytes. A reset discards the old value and should never run automatically on an authentication error.

## Authenticate entry names (opt-in)

By default, storage still reads and writes the legacy AES-GCM format. Opt in with `entryAuthentication: .bound` when you need each entry authenticated under its own name. This format derives a separate encryption key from the configured symmetric key. Use the same key and stable `authenticationTag` across instances. If independent stores share a symmetric key and may reuse entry names, give each store a distinct stable `authenticationTag`.

For an existing store, stop other writers and preserve a backup before migrating. Earlier versions and raw backing-store writers cannot enforce the compatibility checks in 1.1.0. Reopen the same store using `.migrateLegacy`, the original key, and the original `authenticationTag`. Call `try migrateEntry(forKey:)` for each entry managed by the app. Already migrated or absent entries are safe to retry. After every known key has been checked and none of the calls throws, record completion in trusted app state separate from the store being migrated. Open the store with `.bound` on subsequent launches. Migration mode continues to accept legacy entries until you make that switch. Versions earlier than 1.1.0 cannot read entries written in the new format. Neither mode provides freshness or rollback protection.

Use the entry-authentication initializer on `DelegatedStorage` or `KeychainStorage`, or `UserDefaultsStorage.withKeychainKey(entryAuthentication:)`. The standard storages and existing initializers keep the earlier format unless you opt in through an explicit instance.

## 🔮 Post-quantum keys (iOS 26 / macOS 26 and later)

`ML-KEM-768`, `ML-KEM-1024`, `ML-DSA-65`, `ML-DSA-87` and `X-Wing` (`XWingMLKEM768X25519`) keys from CryptoKit can be stored in any storage, including `@Keychain`, exactly like any other value.
Keys keep their native CryptoKit types: the library only persists and restores them, it does not wrap or duplicate the CryptoKit operations.

```swift
import CryptoKit
import Keychain

@available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *)
@StorageActor
final class Vault {
    @Keychain("signingKey") var signingKey: MLDSA65.PrivateKey?
    @Keychain("kemKey") var kemKey: MLKEM768.PrivateKey?
    @Keychain("xwingKey") var xwingKey: XWingMLKEM768X25519.PrivateKey?
    @Keychain("deviceKey") var deviceKey: SecureEnclave.MLDSA65.PrivateKey?

    func prepare() throws {
        signingKey = try MLDSA65.PrivateKey()
        kemKey = try MLKEM768.PrivateKey.generate()
    }

    func sign(_ message: Data) throws -> Data? { try signingKey?.signature(for: message) }

    func decapsulate(_ ciphertext: Data) throws -> SymmetricKey? { try kemKey?.decapsulate(ciphertext) }
}
```

When a stored key fails decryption or representation validation, the property-wrapper storage returns `nil` and reports the error through `errorClosure`, if configured. Errors can come from CryptoKit or the library's `StorageKeyError`; the stored item is not replaced with a generated key.

| Algorithm | Purpose | Private key | Public key | Secure Enclave key |
|---|---|---|---|---|
| `MLKEM768` / `MLKEM1024` | Key encapsulation | ✅ | ✅ | ✅ `SecureEnclave.MLKEM768/1024.PrivateKey` |
| `XWingMLKEM768X25519` | Hybrid key encapsulation | ✅ | ✅ | ❌ not offered by CryptoKit |
| `MLDSA65` / `MLDSA87` | Digital signatures | ✅ | ✅ | ✅ `SecureEnclave.MLDSA65/87.PrivateKey` |

Availability: iOS, macOS, tvOS, watchOS, visionOS and Mac Catalyst **26.0+**. The package keeps its deployment targets; call sites need `if #available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *)` on older targets.

### Post-quantum key helpers and crypto-agility

If your app needs an asymmetric key pair, these helpers provide X-Wing for hybrid key encapsulation and ML-DSA-65 for signatures. They are separate from the symmetric key used to encrypt stored property values; the library does not use RSA for storage encryption.

```swift
// Key encapsulation: X-Wing (hybrid ML-KEM-768 + X25519).
let kemKey = try XWingMLKEM768X25519.PrivateKey.loadOrGenerate()
// Signatures: ML-DSA-65.
let signingKey = try MLDSA65.PrivateKey.loadOrGenerate()
```

- They **throw** instead of falling back to an ephemeral key, and never replace a stored key that fails to load.
- The algorithm is part of the Swift type. Selecting another type (`MLKEM1024`, `MLDSA87`, ...) is an explicit change; restoring its representation applies the validation for that algorithm.

These helpers store the serialized key directly in the Keychain under the supplied account name, without the `StoreKey` hashing or additional AES-GCM layer used by `DelegatedStorage`. Their entries are separate from `@Keychain` property values. Keychain access controls apply to both paths.

Crypto-agility means keeping algorithm choices explicit and planning how to migrate stored keys and the protocols that use them. Changing a Swift key type does not migrate an existing stored key or provide a guarantee against future attacks.

### Stored representations and protection boundaries

- **Software private keys** use CryptoKit's `integrityCheckedRepresentation`; **public keys** use `rawRepresentation`. Restoration applies the validation supported by that representation and algorithm. This validation is not a substitute for authenticated storage.
- **Secure Enclave keys** are stored as CryptoKit's opaque `dataRepresentation`. It is *not* the key material: it only works on the device that created it, so it is not portable across devices or restores, and the key must be recreated if it is lost. Hardware-backed protection comes from the Secure Enclave, **not** from this library.
- Keys stored through the property wrappers or `DelegatedStorage` are sealed with AES-GCM using the configured symmetric key (256 bits by default). The standalone `loadOrGenerate()` helpers use the direct-Keychain path described above. Neither path changes the application's cryptographic protocols.
- Persisting a post-quantum key does **not** make your application post-quantum secure: that depends on your protocol, on both peers using these algorithms and on the surrounding system. `X-Wing` is the only hybrid (classical + post-quantum) primitive here.
- Integrity-check behavior can differ by algorithm and CryptoKit version. The AES-GCM authentication tag covers the entire encrypted representation stored through `DelegatedStorage`; raw representations must be handled as sensitive data.
- Seed-only representations (`seedRepresentation`) are intentionally not used for storage.

## 🔒 Concurrency and `Sendable`

This library is designed with Swift's modern concurrency features in mind. Access to the underlying storage mechanisms (UserDefaults, Keychain, etc.) is serialized through a global actor (`StorageActor`), preventing data races during read and write operations performed by the library itself.

However, for your application to be fully concurrency-safe when using this library, it is crucial that **the types you store and retrieve are `Sendable`**.

*   **Generic Types**: When using generic property wrappers or methods like `@Store var item: MyType?`, `storage.value(forKey: "key") as? MyType`, or `storage.decodable(forKey: "key") as? MyDecodableType`, ensure that `MyType` and `MyDecodableType` conform to the `Sendable` protocol.
*   **Object Archiving**: `object(forKey:)` restores `NSCoding` objects with `requiresSecureCoding = false`, even when the archived class conforms to `NSSecureCoding`. Conformance alone does not enforce class restrictions during decoding. For explicitly typed models, use the `Codable` wrappers; concurrency safety still depends on the values you share.
*   **Why is `Sendable` important?**: While the library ensures that the act of storing or retrieving data is safe, if the data itself (e.g., a class instance) is not `Sendable`, then passing it across different concurrent tasks or actors after retrieval can lead to data races if the data is mutable. Conforming to `Sendable` helps Swift enforce that such types can be safely shared.

Enabling strict concurrency checking in your project's build settings (e.g., "Strict Concurrency Checking" set to "Complete" in Xcode) is highly recommended to help identify potential concurrency issues at compile time.


## 👀 Examples

> Talk is cheap. Show me the code.

```swift
    // Encrypted and authenticated, backed by UserDefaults.
    @UserDefault("username")
    var username: String?

    // Encrypted and authenticated, backed by Keychain.
    @Keychain("password")
    var password: String?

    // Encrypted and authenticated, held in memory until the process exits.
    @Singleton("sessionToken")
    var sessionToken: String?

    // Encrypted and authenticated, held in memory until the process exits.
    // Always has a value, the stored or the default.
    @UnwrappedSingleton("refreshToken")
    var refreshToken: String = "B0610306-A33F"

    struct User: Codable {
        let username: String
        let password: String?
        let sessionToken: String?
    }

    // Codable model encrypted and authenticated, backed by UserDefaults.
    @CodableUserDefault("user")
    var user: User?
```

## 🛠 Compatibility

| Platform | Minimum deployment target |
|---|---|
| iOS / iPadOS | 15.0 |
| macOS | 12.0 |
| tvOS | 15.0 |
| watchOS | 9.0 |
| visionOS | 1.0 |

Post-quantum key support requires iOS / macOS / tvOS / watchOS / visionOS **26.0** (see [Post-quantum keys](#-post-quantum-keys-ios-26--macos-26-and-later)); everything else keeps working on the minimum targets above.

- Developed and tested with **Xcode 27.1** and **Swift 6.4** (`swift-tools-version:6.0`, Swift 6 language mode).
- Mac Catalyst builds are supported as well.
- Continuous integration (see [`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs the full test suite on an **iPhone 17 Simulator (iOS 27.0)** and on macOS (`swift test`),
  and verifies that the package builds for macOS, Mac Catalyst, iOS, tvOS, watchOS and visionOS and that it can be consumed as an external Swift Package.
- CI also runs Thread/Address Sanitizer tests, a hosted-app job (`Tests/KeychainHost`) that exercises the real Keychain and Secure Enclave on the iOS Simulator, and golden-data checks against values produced by 0.9.0. Secure Enclave tests on physical hardware are not run in CI.
- tvOS, watchOS and visionOS are **compile-verified only**: the test suite is not executed on those platforms.
- If you need to support older OS versions, use the previous releases (`0.8.2` supports iOS 13, macOS 11.5, tvOS 13 and watchOS 6).

## ⚙️ Installation

#### You can use the [Swift Package Manager](https://github.com/apple/swift-package-manager) by declaring SecurePropertyStorage as a dependency in your `Package.swift` file:

```swift
.package(url: "https://github.com/alexruperez/SecurePropertyStorage", from: "1.1.0")
```

By default, all property wrappers are installed and you can `import` them, but if you want, you can install only some of them:

- **UserDefault**: @*UserDefault property wrappers.
- **Keychain**: @*Keychain property wrappers.
- **Singleton**: @*Singleton property wrappers.
- **Storage**: @*Store property wrappers.
- **Inject**: @*Inject property wrappers.

Then add the products you need to your target dependencies:

```swift
.target(
    name: "YourTarget",
    dependencies: [
        .product(name: "SecurePropertyStorage", package: "SecurePropertyStorage")
        // or only some of them: "UserDefault", "Keychain", "Singleton", "Inject", "Storage"
    ]
)
```

In Xcode: **File ▸ Add Package Dependencies…** and enter `https://github.com/alexruperez/SecurePropertyStorage`.

*For more information, see [the Swift Package Manager documentation](https://github.com/apple/swift-package-manager/tree/main/Documentation).*

#### Or you can use [Carthage](https://github.com/Carthage/Carthage):

```ogdl
github "alexruperez/SecurePropertyStorage"
```

## 🧪 Development

```bash
swift build                      # Build all targets
swift test                       # Run the test suite on macOS

# Run the test suite on the iPhone 17 Simulator (iOS 27.0), as the CI does
xcodebuild test \
  -project SecurePropertyStorage.xcodeproj \
  -scheme SecurePropertyStorage-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.0'

# Compile-check another platform
xcodebuild build \
  -project SecurePropertyStorage.xcodeproj \
  -scheme SecurePropertyStorage-Package \
  -destination 'generic/platform=watchOS Simulator'
```

Notes for contributors:

- Test classes are isolated to `@StorageActor` and their test methods are `async`, so XCTest runs them on that actor.
- The Keychain needs entitlements that are not available to `swift test` on macOS; the Keychain tests therefore assert the error path there.
  `StorageTests` use an in-memory delegate and cover the encryption logic deterministically.
- Please keep the public API source compatible and add a [CHANGELOG](CHANGELOG.md) entry for every user-facing change.

## 🍻 Etc.

- Featured in [Dave Verwer](https://twitter.com/daveverwer)'s iOS Dev Weekly - [Issue 450](https://iosdevweekly.com/issues/450?#ll98q5s), thanks Dave!
- Contributions are very welcome. Thanks [Alberto Garcia](https://github.com/AlbGarciam), [Manu](https://github.com/Manu-Globant) and [Chen](https://github.com/qchenqizhi)!
- Attribution is appreciated (let's spread the word!), but not mandatory.

## 👨‍💻 Author

Alex Rupérez – [@alexruperez](https://twitter.com/alexruperez)

## 👮‍♂️ License

*SecurePropertyStorage* is available under the MIT license. See the [LICENSE](LICENSE) file for more info.
