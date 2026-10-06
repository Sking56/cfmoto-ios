"""Independently recover invented HUIDs from native legacy identity replies. Offline only."""
import base64
import copy
import json
from pathlib import Path
import struct
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[1]


class VerificationError(ValueError):
    pass


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise VerificationError("duplicate JSON field")
        result[key] = value
    return result


def decode_base64(value):
    if type(value) is not str or len(value) > 16384:
        raise VerificationError("invalid Base64 input")
    decoded = base64.b64decode(value, validate=True)
    if base64.b64encode(decoded).decode("ascii") != value:
        raise VerificationError("noncanonical Base64")
    return decoded


def read_reply(wire):
    if not 16 <= len(wire) <= 8192:
        raise VerificationError("invalid PXC length")
    command, length, checksum, reserved = struct.unpack("<IIII", wire[:16])
    if command != 0x10011 or length != len(wire) or checksum != command ^ length or reserved != 0:
        raise VerificationError("invalid PXC header")
    value = json.loads(wire[16:], object_pairs_hook=unique_object)
    if type(value) is not dict:
        raise VerificationError("invalid identity object")
    return value


def verify_reply(value, challenge):
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import padding, rsa, utils

    expected = {"pxcVersion": "1.0.2", "phoneBrand": "FixtureBrand", "phoneModel": "FixtureModel",
                "phoneOsVersion": "FixtureOS", "phoneOs": "Android", "package": "com.cfmoto.cfmotointernational",
                "versionCode": 126, "token": 0, "bluetoothName": "OpenCfMoto", "supportH264IFrame": True,
                "supportFunction": 0, "supportSyncCorrectTime": False, "appVersionFingerPrint": "opencfmoto-poc"}
    if set(value) != set(expected) | {"phoneUUID", "pubkey", "encryptedHUID"}:
        raise VerificationError("unexpected identity fields")
    if any(type(value[key]) is not type(want) or value[key] != want for key, want in expected.items()):
        raise VerificationError("incorrect legacy field or capability")
    identifier = value["phoneUUID"]
    if type(identifier) is not str or str(uuid.UUID(identifier)).upper() != identifier:
        raise VerificationError("invalid phone UUID")
    if type(challenge) is not str or not 1 <= len(challenge.encode("utf-8")) <= 117:
        raise VerificationError("invalid challenge")
    public_der = decode_base64(value["pubkey"])
    key = serialization.load_der_public_key(public_der)
    if not isinstance(key, rsa.RSAPublicKey) or key.key_size != 1024 or key.public_numbers().e != 65537:
        raise VerificationError("wrong legacy RSA key")
    canonical = key.public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    if canonical != public_der:
        raise VerificationError("public key is not canonical SPKI")
    signature = decode_base64(value["encryptedHUID"])
    if len(signature) != 128:
        raise VerificationError("wrong RSA result length")
    recovered = key.recover_data_from_signature(signature, padding.PKCS1v15(), utils.NoDigestInfo())
    if recovered != challenge.encode("utf-8"):
        raise VerificationError("RSA did not recover exact raw HUID")
    return key


def verify_document(document):
    challenges = ["SYNTHETIC-HU-0001", " fixture spaces ", 'fixture-"\\', "fixture-\u00e9-\U0001f680",
                  "fixture\x00tail", "a" * 117, "\u00e9" * 58 + "x", "SYNTHETIC-HU-0001"]
    if set(document) != {"result", "profile", "records"} or document["result"] != "GENERATED" or \
            document["profile"] != "legacy-android-identity-offline" or len(document["records"]) != 16:
        raise VerificationError("unexpected fixture document")
    identities = []
    first = None
    for generation in range(2):
        values = []
        for index, challenge in enumerate(challenges):
            record = document["records"][generation * 8 + index]
            if set(record) != {"generation", "challenge", "wire"} or type(record["generation"]) is not int or \
                    record["generation"] != generation or record["challenge"] != challenge:
                raise VerificationError("unexpected fixture record")
            value = read_reply(decode_base64(record["wire"]))
            verify_reply(value, challenge); values.append(value)
        if any(value["pubkey"] != values[0]["pubkey"] or value["phoneUUID"] != values[0]["phoneUUID"] for value in values):
            raise VerificationError("identity changed within provider")
        if values[0] != values[-1]:
            raise VerificationError("same HUID changed within provider")
        identities.append((values[0]["pubkey"], values[0]["phoneUUID"]))
        if first is None:
            first = values[0]
    if identities[0][0] == identities[1][0] or identities[0][1] == identities[1][1]:
        raise VerificationError("new provider reused key or identifier")
    return first


def verify_rejections(value):
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding, rsa
    from cryptography.exceptions import InvalidSignature

    cases = []
    for field, replacement in [("supportFunction", 128), ("supportSyncCorrectTime", True), ("token", False),
                               ("phoneOs", "iOS"), ("phoneUUID", "invalid"), ("encryptedHUID", "AA==")]:
        invalid = copy.deepcopy(value); invalid[field] = replacement
        cases.append((invalid, "SYNTHETIC-HU-0001"))
    invalid = copy.deepcopy(value); invalid["supportScreenTouch"] = True
    cases.append((invalid, "SYNTHETIC-HU-0001"))
    invalid = copy.deepcopy(value); invalid["pubkey"] += "\n"
    cases.append((invalid, "SYNTHETIC-HU-0001"))
    key = verify_reply(value, "SYNTHETIC-HU-0001")
    invalid = copy.deepcopy(value)
    invalid["pubkey"] = base64.b64encode(key.public_bytes(serialization.Encoding.DER, serialization.PublicFormat.PKCS1)).decode("ascii")
    cases.append((invalid, "SYNTHETIC-HU-0001"))
    invalid = copy.deepcopy(value); signature = bytearray(decode_base64(value["encryptedHUID"])); signature[-1] ^= 1
    invalid["encryptedHUID"] = base64.b64encode(signature).decode("ascii")
    cases.append((invalid, "SYNTHETIC-HU-0001"))
    cases.extend([(value, "different-HUID"), (value, ""), (value, "a" * 118)])
    for invalid, challenge in cases:
        try:
            verify_reply(invalid, challenge)
        except (ValueError, TypeError, InvalidSignature):
            continue
        raise VerificationError("verifier accepted invalid identity")
    # A hashed/DigestInfo signature must not satisfy the legacy raw-HUID operation.
    test_key = rsa.generate_private_key(public_exponent=65537, key_size=1024)
    invalid = copy.deepcopy(value)
    invalid["pubkey"] = base64.b64encode(test_key.public_key().public_bytes(
        serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)).decode("ascii")
    invalid["encryptedHUID"] = base64.b64encode(test_key.sign(b"SYNTHETIC-HU-0001", padding.PKCS1v15(), hashes.SHA256())).decode("ascii")
    try:
        verify_reply(invalid, "SYNTHETIC-HU-0001")
    except VerificationError:
        pass
    else:
        raise VerificationError("verifier accepted hashed HUID")
    return len(cases) + 1


def main():
    try:
        from cryptography.hazmat.primitives.asymmetric.utils import NoDigestInfo
    except ImportError:
        print("UNVERIFIED: requires project Python runtime with cryptography 47+.")
        return 2
    probe = ROOT / "build/SwiftPM/debug/IdentityProbe"
    if not probe.is_file():
        print("UNVERIFIED: build IdentityProbe with swift build --scratch-path build/SwiftPM.")
        return 2
    try:
        result = subprocess.run([str(probe), "--fixtures"], capture_output=True, timeout=30, check=True)
        if len(result.stdout) > 65536:
            raise VerificationError("oversized fixture output")
        document = json.loads(result.stdout, object_pairs_hook=unique_object)
        first = verify_document(document)
        rejected = verify_rejections(first)
    except Exception:
        print("FAIL: offline identity generation, schema or independent raw-HUID recovery")
        return 1
    print(json.dumps({"result": "PASS", "profile": "legacy-android-identity-offline", "recovered": 16,
                      "providers": 2, "rejections": rejected, "network": "NOT RUN", "TFT": "NOT RUN"}, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
