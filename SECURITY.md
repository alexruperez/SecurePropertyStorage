# Security Policy

## Supported Versions

The following table lists the versions of SecurePropertyStorage that are currently supported with security updates.

We highly recommend using version 0.7.0 or later.

| Version | Supported          |
| ------- | ------------------ |
| 0.7.x   | :white_check_mark: |
| 0.6.x   | :white_check_mark: |
| 0.5.x   | :white_check_mark: |
| 0.4.x   | :white_check_mark: |
| < 0.4.0 | :x:                |

## Reporting a Vulnerability

**Submit an Issue**: Open a new issue in our [GitHub Issues](https://github.com/alexruperez/SecurePropertyStorage/issues) tracker with details of the vulnerability. Use a clear and concise title, and provide as much information as possible, including steps to reproduce, potential impact, and any suggested fixes.

> [!IMPORTANT]  
> Please note that we had a known vulnerability in versions prior to 0.4.0. This issue was related to key recovery attacks on GCM, as detailed in this [Elttam blog post](https://www.elttam.com/blog/key-recovery-attacks-on-gcm/#content). This vulnerability has been addressed in versions 0.4.0 and later. For more information, see the related [GitHub issue #13](https://github.com/alexruperez/SecurePropertyStorage/issues/13).

Thank you for helping us keep SecurePropertyStorage secure!

## Post-quantum key storage: scope and limitations

- SecurePropertyStorage stores CryptoKit post-quantum keys (ML-KEM, ML-DSA, X-Wing); it does not implement any cryptographic primitive. Stored values are still sealed with AES-256-GCM.
- Storing a post-quantum key does not make an application post-quantum secure.
- Software keys are protected by the Keychain symmetric key and Keychain access control, not by hardware. Only `SecureEnclave.*` keys are hardware-backed, and their persisted `dataRepresentation` is opaque and valid only on the originating device. Losing it means losing the key.
- Keychain items use `kSecAttrAccessibleWhenUnlocked` by default and can be synchronizable if configured; do not enable synchronization for Secure Enclave keys.
- ML-KEM decapsulation uses implicit rejection: a tampered ciphertext produces a different shared secret rather than an error, so authenticate the exchange at protocol level.
- Reviewed but out of scope for this change (pre-existing): `SymmetricKey.generate` returns a fresh ephemeral key (making older data unreadable) when the Keychain fails, and `NSKeyedUnarchiver` decodes with `requiresSecureCoding = false` for `object(forKey:)`.
- Crypto-agility: the library has no classical asymmetric algorithm. `XWingMLKEM768X25519.PrivateKey.loadOrGenerate()` and `MLDSA65.PrivateKey.loadOrGenerate()` are the recommended defaults. We make no claim that AI will or will not break any algorithm; the documented near-term threat to RSA/ECC is quantum. Prefer standardized algorithms, keep them replaceable, and plan migrations.
- `loadOrGenerate` throws on Keychain failure or a corrupted stored key and never overwrites the stored item. This differs from the pre-existing `SymmetricKey.generate()`, which falls back to an ephemeral key.
