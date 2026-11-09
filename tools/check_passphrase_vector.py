#!/usr/bin/env python3
"""Reproduce a public synthetic Argon2id + AEAD envelope vector via C.

Fixed test keys/salt/nonce/password are public; never use them for real data.
"""
import ctypes as c
from pathlib import Path

root = Path(__file__).resolve().parents[1]
paths = sorted((root / '.dart_tool/hooks_runner/shared/sodium/build').glob('*/libsodium-stable/install/lib/libsodium.dylib'))
if not paths:
    raise SystemExit('Run native crypto tests to build the reference library first')
sodium = c.CDLL(str(paths[0]))
assert sodium.sodium_init() >= 0
pwh = sodium.crypto_pwhash
pwh.argtypes = [c.c_void_p, c.c_ulonglong, c.c_void_p, c.c_ulonglong, c.c_void_p,
                c.c_ulonglong, c.c_size_t, c.c_int]
enc = sodium.crypto_aead_xchacha20poly1305_ietf_encrypt
enc.argtypes = [c.c_void_p, c.POINTER(c.c_ulonglong), c.c_void_p, c.c_ulonglong,
                c.c_void_p, c.c_ulonglong, c.c_void_p, c.c_void_p, c.c_void_p]
password = b'public test passphrase'
salt = bytes(range(16))
nonce = bytes(range(32, 56))
plaintext = bytes(range(64, 96))
aad = b'DSPE\x01\x01\x01\x01' + bytes(range(16)) + bytes(range(16, 32)) + salt + nonce
expected = bytes.fromhex('4453504501010101000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f000102030405060708090a0b0c0d0e0f202122232425262728292a2b2c2d2e2f30313233343536372de63ddab8597c4ddc205b648b0ec160b40afa6cde50c0a804049eb7c0b81f934898c3c393ae15ed2e035ff3c52cde60')
key = c.create_string_buffer(32)
assert pwh(key, 32, password, len(password), salt, 3, 64 * 1024 * 1024, 2) == 0
ciphertext, length = c.create_string_buffer(48), c.c_ulonglong()
assert enc(ciphertext, c.byref(length), plaintext, len(plaintext), aad, len(aad), None, nonce, key) == 0
assert aad + ciphertext.raw[:length.value] == expected
print('PASS: public synthetic Argon2id and AEAD envelope vector reproduced with native C')
