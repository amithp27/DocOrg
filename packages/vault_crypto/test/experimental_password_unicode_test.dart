import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';

void main() {
  // Canonical pairs from long-established Unicode mappings. Gujarati has no
  // corresponding canonical-composition pair here; it is preserved verbatim.
  final pairs = <(String, String)>[
    ('caf\u00e9', 'cafe\u0301'),
    ('\u0958', '\u0915\u093c'),
    ('\u0d4b', '\u0d47\u0d3e'),
    ('\u0bcb', '\u0bc7\u0bbe'),
    ('\u0ccb', '\u0cc6\u0cc2\u0cd5'),
    ('\u09cb', '\u09c7\u09be'),
    ('\u0622', '\u0627\u0653'),
    ('\uac00', '\u1100\u1161'),
  ];
  for (var i = 0; i < pairs.length; i++) {
    test('canonical password equivalence vector $i', () {
      final (a, b) = pairs[i];
      final first = ExperimentalPasswordBackupHeader.passwordBytes(
        'Synthetic phrase $a',
      );
      final second = ExperimentalPasswordBackupHeader.passwordBytesForRestore(
        'Synthetic phrase $b',
      );
      try {
        expect(first, second);
        expect(
          ExperimentalPasswordBackupHeader.passwordsMatch(
            'Synthetic phrase $a',
            'Synthetic phrase $b',
          ),
          isTrue,
        );
      } finally {
        first.fillRange(0, first.length, 0);
        second.fillRange(0, second.length, 0);
      }
    });
  }
  test(
    'normalization never folds case, compatibility characters or spaces',
    () {
      for (final pair in [
        ('A', 'a'),
        (' A', 'A'),
        ('A ', 'A'),
        ('\uff21', 'A'),
        ('one  two', 'one two'),
      ]) {
        expect(
          ExperimentalPasswordBackupHeader.passwordsMatch(pair.$1, pair.$2),
          isFalse,
        );
      }
      final text =
          '\u0a97\u0ac1\u0a9c\u0ab0\u0abe\u0aa4\u0ac0 synthetic phrase';
      final bytes = ExperimentalPasswordBackupHeader.passwordBytes(text);
      try {
        expect(utf8.decode(bytes), text);
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
    },
  );
  test(
    'public hint disclosure check recognizes canonical password spellings',
    () {
      expect(
        ExperimentalPasswordBackupHeader.hintRevealsPassword(
          'Hint: CAFE\u0301 SYNTHETIC PHRASE',
          'caf\u00e9 synthetic phrase',
        ),
        isTrue,
      );
      expect(
        ExperimentalPasswordBackupHeader.hintRevealsPassword(
          'A fictional place',
          '',
        ),
        isFalse,
      );
    },
  );
  test('normalized limits and malformed surrogate input fail without echoing secrets', () {
    expect(
      () => ExperimentalPasswordBackupHeader.passwordBytes('a' * 14),
      throwsArgumentError,
    );
    final longest = ExperimentalPasswordBackupHeader.passwordBytes('a' * 1024);
    expect(longest.length, 1024);
    longest.fillRange(0, longest.length, 0);
    expect(
      () => ExperimentalPasswordBackupHeader.passwordBytes('a' * 1025),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPasswordBackupHeader.passwordBytes(
        'synthetic phrase \ud800',
      ),
      throwsArgumentError,
    );
    final weak = ExperimentalPasswordBackupHeader.passwordBytesForRestore('x');
    expect(weak, Uint8List.fromList([120]));
    weak.fillRange(0, weak.length, 0);
  });
}
