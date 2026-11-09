#!/usr/bin/env python3
"""Reproduce a public synthetic recovery-envelope vector using libsodium C.

Never use this test fixture, fixed keys, or fixed nonce for real data.
"""
import ctypes as c
from pathlib import Path

root = Path(__file__).resolve().parents[1]
paths = sorted((root / '.dart_tool/hooks_runner/shared/sodium/build').glob('*/libsodium-stable/install/lib/libsodium.dylib'))
if not paths:
    raise SystemExit('Run native crypto tests to build the reference library first')
sodium = c.CDLL(str(paths[0]))
assert sodium.sodium_init() >= 0
enc = sodium.crypto_aead_xchacha20poly1305_ietf_encrypt
enc.argtypes = [c.c_void_p, c.POINTER(c.c_ulonglong), c.c_void_p, c.c_ulonglong,
                c.c_void_p, c.c_ulonglong, c.c_void_p, c.c_void_p, c.c_void_p]
dec = sodium.crypto_aead_xchacha20poly1305_ietf_decrypt
dec.argtypes = [c.c_void_p, c.POINTER(c.c_ulonglong), c.c_void_p, c.c_void_p,
                c.c_ulonglong, c.c_void_p, c.c_ulonglong, c.c_void_p, c.c_void_p]
key = bytes(range(32))
nonce = bytes(range(32, 56))
plaintext = bytes(range(64, 96))
aad = b'DSRE\x01\x01\x01' + bytes(range(16)) + bytes(range(16, 32)) + nonce
expected = bytes.fromhex('44535245010101000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f30313233343536375d180f883f7252cc70f71af6040a4f9e6d04836f8bc650e2b93806725364b45d24b490d2ec09fe14773b621c0e5e2c3d')
ciphertext = c.create_string_buffer(48)
length = c.c_ulonglong()
assert enc(ciphertext, c.byref(length), plaintext, len(plaintext), aad, len(aad), None, nonce, key) == 0
assert aad + ciphertext.raw[:length.value] == expected
output = c.create_string_buffer(32)
outlen = c.c_ulonglong()
assert dec(output, c.byref(outlen), None, ciphertext, length.value, aad, len(aad), nonce, key) == 0
assert output.raw[:outlen.value] == plaintext
print('PASS: synthetic recovery envelope vector reproduced and decrypted with native C')
