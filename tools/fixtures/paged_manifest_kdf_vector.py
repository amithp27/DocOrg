"""Independent public fixture; no application files/keys are read or written.

libsodium crypto_kdf's BLAKE2b construction: subkey ID in the low eight
little-endian salt bytes; eight-byte context in the personalization prefix.
This candidate uses subkey 0 and a 32-byte result.
"""
import hashlib


def vector():
    return hashlib.blake2b(
        b'', digest_size=32, key=bytes(range(32)),
        salt=bytes(16), person=b'DSPAGE01' + bytes(8),
    ).hexdigest()


if __name__ == '__main__':
    expected = '9e49833ac75b7cf3d8e5b39a35eba527a58a998bb4b1fd05edcebb523ba96939'
    assert vector() == expected
    print(vector())
