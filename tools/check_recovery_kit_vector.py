#!/usr/bin/env python3
"""Reproduce PUBLIC SYNTHETIC kit bytes with Python SDK and native libsodium C.

Never use this fixed test material for real documents or recovery.
"""
import base64
import ctypes as c
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
fixture = json.loads((root / 'packages/vault_crypto/test/fixtures/recovery_kit_vector.json').read_text())
body = b'DSRK\x01\x01\x01' + bytes(range(16)) + bytes(range(16, 32)) + bytes(range(32, 64))
checksum = hashlib.blake2b(body, digest_size=32).digest()
encoded = 'DOCSAFE-RECOVERY-1:' + base64.urlsafe_b64encode(body + checksum).decode('ascii')
assert fixture['body_hex'] == body.hex()
assert fixture['checksum_hex'] == checksum.hex()
assert fixture['encoded'] == encoded
assert len(encoded) == 159
assert encoded in (root / 'packages/vault_crypto/test/support/recovery_kit_vector.dart').read_text()
libraries = sorted((root / '.dart_tool/hooks_runner/shared/sodium/build').glob('*/libsodium-stable/install/lib/libsodium.dylib'))
if not libraries:
    raise SystemExit('Run native crypto tests to build the reference library first')
sodium = c.CDLL(str(libraries[0]))
assert sodium.sodium_init() >= 0
digest = sodium.crypto_generichash
digest.argtypes = [c.c_void_p, c.c_size_t, c.c_void_p, c.c_ulonglong, c.c_void_p, c.c_size_t]
output = c.create_string_buffer(32)
assert digest(output, 32, body, len(body), None, 0) == 0
assert output.raw == checksum
print('PASS: public kit vector matches Python hashlib/base64 and native libsodium C')
print('Limit: candidate bytes only; not format review, saved-kit durability or user recovery admission')
