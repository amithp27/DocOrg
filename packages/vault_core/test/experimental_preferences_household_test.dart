import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';

void main() {
  ExperimentalPrivateProfile profile() => ExperimentalPrivateProfile(
    officialName: 'Save',
    preferredName: 'குடும்பம்',
    languageTag: 'ta',
    birthDate: '2000-02-29',
    address: 'Previously saved address',
  );

  test(
    'legacy household stays v1 and its existing fields remain byte-stable',
    () {
      final original = ExperimentalPrivateHousehold(profile: profile());
      final bytes = original.encode();
      expect(jsonDecode(utf8.decode(bytes))['v'], 1);
      final restored = ExperimentalPrivateHousehold.decode(bytes);
      expect(restored.encode(), bytes);
      expect(restored.profile.preferences, isNull);
    },
  );

  test(
    'preferences use canonical household v2 without rewriting saved content',
    () {
      final value = ExperimentalPrivateHousehold(
        profile: profile().copyWith(
          preferences: ExperimentalUserPreferences(
            sort: PreferredDocumentSort.oldestFirst,
          ),
        ),
      );
      final bytes = value.encode();
      expect(jsonDecode(utf8.decode(bytes))['v'], 2);
      final restored = ExperimentalPrivateHousehold.decode(bytes);
      expect(restored.profile.officialName, 'Save');
      expect(restored.profile.preferredName, 'குடும்பம்');
      expect(
        restored.profile.preferences!.sort,
        PreferredDocumentSort.oldestFirst,
      );
      expect(restored.encode(), bytes);
    },
  );

  test(
    'name and language edits retain preferences and historical private fields',
    () {
      final receipt = VerifiedBackupReceipt(
        verifiedAtUtc: DateTime.utc(2026, 11, 15),
        archiveDigest: ''.padLeft(64, 'a'),
      );
      final first = profile().copyWith(
        preferences: ExperimentalUserPreferences(lastVerifiedBackup: receipt),
      );
      final updated = first.copyWith(
        officialName: 'Updated',
        languageTag: 'ur',
      );
      expect(updated.preferences, same(first.preferences));
      expect(updated.birthDate, first.birthDate);
      expect(updated.address, first.address);
      expect(updated.preferredName, first.preferredName);
    },
  );

  test('unknown, missing, noncanonical and downgraded preference schemas refuse safely', () {
    final original = ExperimentalPrivateHousehold(
      profile: profile().copyWith(preferences: ExperimentalUserPreferences()),
    );
    final value =
        jsonDecode(utf8.decode(original.encode())) as Map<String, dynamic>;
    Uint8List bytes(Map<String, dynamic> v) =>
        Uint8List.fromList(utf8.encode(jsonEncode(v)));
    expect(
      () => ExperimentalPrivateHousehold.decode(bytes({...value, 'v': 1})),
      throwsFormatException,
    );
    expect(
      () => ExperimentalPrivateHousehold.decode(bytes({...value, 'v': 3})),
      throwsFormatException,
    );
    final changed = {
      ...value,
      'profile': {...value['profile'] as Map, 'preferences': null},
    };
    expect(
      () => ExperimentalPrivateHousehold.decode(bytes(changed)),
      throwsFormatException,
    );
    expect(original.profile.officialName, 'Save');
  });
}
