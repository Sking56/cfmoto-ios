# Offline legacy identity preparation

2026-10-06, Gate 4 preparation for the owner-confirmed 2024 CFMoto 450NK. This increment implements a bounded identity provider, not motorcycle pairing, authenticated transport or accepted TFT compatibility. [Verification](verification/LEGACY_IDENTITY.md) records exact review and integration disposition.

Ramanujan independently approves source `a7467630146d1ae3eab64b3f2dde205bb3c4f199`; owner-authorized primary merge is `1b74eae417d7e282e7acc8f08dfdd1214a42e5b0`. Signing/local formatting and original plist bytes are preserved. No phone reinstall or repeated simulator/capture test is needed for this offline-only increment.

## Boundary

`OpenCFMotoIdentity` is a separate Apple Security target; the Foundation-only protocol core retains its existing `ClientIdentityProvider` interface. `LegacyClientIdentity` is an explicit legacy-Android compatibility candidate. Its sixteen CLIENT_INFO fields use the researched package/version/capability values and caller-supplied bounded phone metadata. The wire personality says Android; this is not a claim that an iPhone is Android or that the 450NK accepts that personality. No native-iPhone profile or automatic profile selection is inferred.

Each provider generates an ephemeral 1024-bit RSA key through `SecKeyCreateRandomKey`, with private/public persistence explicitly false. It exports only the copied public key, wrapping Apple's PKCS#1 export in canonical X.509 SubjectPublicKeyInfo for the wire field. Private-key attributes and external representation are never requested. A retained provider keeps its key stable; a new provider gets a fresh key. Metadata defaults to a fresh random UUID, with no stable device identifier or disk persistence. Native key-memory erasure, Secure Enclave use and production-strength security are not claimed.

The legacy operation uses `SecKeyCreateSignature` with `rsaSignatureDigestPKCS1v15Raw` on exact UTF-8 HUID bytes, without hashing or inserting DigestInfo. Input must be nonempty and at most 117 bytes; overlong input fails rather than truncating or splitting. The bound follows the researched 1024-bit single-block legacy format, not a measured maximum HUID on this bike. Spaces, multibyte Unicode and embedded NUL are preserved byte-for-byte in invented tests. Signing is serialized; invalid metadata, unsupported keys and native failures use fixed sanitized error cases. Explicit descriptions redact identity metadata.

The provider is compiled in the app but **not selected or instantiated by any app flow**. `EasyConnectTestSession` still uses its original synthetic-no-crypto identity, and capture/TLS, pairing parsing, negotiation and UI code are unchanged. There is no new connect action, QR scan/input, association, camera permission, entitlement, discovery, background lifetime, production heartbeat/Stop or reconnect behavior. Do not point the existing synthetic profile at the bike.

1024-bit RSA and this recoverable legacy HUID operation are interoperability research, not modern authentication or confidentiality. They do not authenticate the dashboard, establish a trust anchor, or encrypt screen traffic. Self-generated keys are not manufacturer-issued credentials. The candidate remains offline until real pairing/firmware/topology information and a reviewed transport policy support a separate stationary bike experiment.

## Offline Verification

Use the project Python runtime with cryptography 47+ (currently 50.0.1), after building the native probe:

```sh
swift test --scratch-path build/SwiftPM
python3 Tools/verify_identity.py
```

The verifier runs the native `IdentityProbe --fixtures` executable with no user inputs, network or private-key export. It independently parses actual PXC reply bytes and strict JSON/Base64, canonical-round-trips public SPKI, and recovers the exact invented HUID with cryptography's public-key PKCS#1 operation. Sixteen replies across two providers include ASCII, spaces, escaping, Unicode, NUL, exact byte limits and repeat challenges. Fourteen rejection checks cover wrong fields/capabilities/types, malformed encoding/key format/signature, wrong/empty/overlong challenges and a hashed/DigestInfo signature. No fixture private key is committed or persisted; the verifier's hash-signature rejection key is generated only in memory.

`IdentityProbe` deliberately accepts only `--fixtures`; it cannot read real HUIDs, pairing data or credentials. Its raw stdout contains invented identifiers and ephemeral public reply bytes, not sanitized diagnostics for a future production flow. The Python driver keeps those bytes in memory and prints only outcome/counts/profile. Native key generation requires normal access to Apple's Security service; restricted sandbox failure is not evidence of an RSA format mismatch.

## Sources And Remaining Work

Pinned source facts: [RsaKeys.kt](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/RsaKeys.kt) and [BikeProfile.kt](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/BikeProfile.kt). Both downloaded byte digests match existing S7/S6 provenance. Implementation is independently authored from the protocol facts, not copied/translated upstream code. [Licensing record](LICENSING.md) keeps distribution decisions separate.

Apple sources: [SecKeyCreateRandomKey](https://developer.apple.com/documentation/security/seckeycreaterandomkey(_:_:)), [SecKeyCopyExternalRepresentation](https://developer.apple.com/documentation/security/seckeycopyexternalrepresentation(_:_:)), [raw PKCS#1 signature algorithm](https://developer.apple.com/documentation/security/seckeyalgorithm/rsasignaturedigestpkcs1v15raw), and installed iPhoneOS 27 `Security.framework/Headers/SecKey.h` declarations. The API name alone does not establish the mapping; independent recovery supplies format-level evidence. [Cryptography RSA recovery](https://cryptography.io/en/latest/hazmat/primitives/asymmetric/rsa/) and [NoDigestInfo](https://cryptography.io/en/latest/hazmat/primitives/asymmetric/utils/#cryptography.hazmat.primitives.asymmetric.utils.NoDigestInfo) describe the independent test operation. No JVM/Android runtime or TFT comparison was performed.

Next implementation boundary is explicit pairing/network-mode validation and a separately reviewed Wi-Fi association/endpoint policy using invented configuration. Before connecting to the real TFT, obtain the bike's pairing configuration locally and record firmware/topology; never paste QR credentials into chat or commit them. Exact 450NK identity acceptance, callback/heartbeat/media behavior, signed iPhone crypto execution and restoration remain unverified. No Gate 4 completion, release, tag or upload.
