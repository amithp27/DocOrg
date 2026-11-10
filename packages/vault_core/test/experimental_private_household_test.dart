import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';

void main() {
  ExperimentalPrivateHousehold household() => ExperimentalPrivateHousehold(
    profile: ExperimentalPrivateProfile(
      preferredName: 'Fictional owner',
      officialName: 'Fictional Official',
      birthDate: '2000-02-29',
      address: 'Generated address\nSynthetic city',
      languageTag: 'ml',
    ),
    members: [
      ExperimentalFamilyMember(
        id: 'member-a',
        name: 'കുടുംബം',
        relationship: 'Family',
      ),
    ],
  );
  test(
    'canonical Unicode profile/family round trip preserves explicit fields',
    () {
      final original = household(),
          restored = ExperimentalPrivateHousehold.decode(household().encode());
      expect(restored.profile.toJson(), original.profile.toJson());
      expect(restored.people, original.people);
      expect(() => restored.members.clear(), throwsUnsupportedError);
      expect(() => restored.personIds.clear(), throwsUnsupportedError);
    },
  );
  test(
    'calendar dates reject normalization and names reject malformed text',
    () {
      for (final date in [
        '1900-02-29',
        '2026-02-30',
        '2026-13-01',
        '0000-01-01',
        '2000-2-1',
      ]) {
        expect(
          () => ExperimentalPrivateProfile(birthDate: date),
          throwsArgumentError,
        );
      }
      expect(
        ExperimentalPrivateProfile(birthDate: '2000-02-29').birthDate,
        '2000-02-29',
      );
      for (final name in ['a\u0000b', String.fromCharCode(0xd800), 'x' * 121]) {
        expect(
          () => ExperimentalFamilyMember(id: 'p', name: name),
          throwsArgumentError,
        );
      }
      expect(
        () => ExperimentalPrivateProfile(languageTag: 'unknown'),
        throwsArgumentError,
      );
    },
  );
  test(
    'stable IDs permit duplicate labels but reject duplicate or self identity',
    () {
      final member = ExperimentalFamilyMember(id: 'one', name: 'Generated');
      final h = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(),
        members: [
          member,
          ExperimentalFamilyMember(id: 'two', name: 'Generated'),
        ],
      );
      expect(h.members.length, 2);
      expect(() => h.add(member), throwsArgumentError);
      expect(
        () => ExperimentalFamilyMember(id: 'self', name: 'Name'),
        throwsArgumentError,
      );
      expect(
        () => h.remove('self', documentPeople: const []),
        throwsStateError,
      );
    },
  );
  test('referenced family cannot be removed and rename preserves document identity', () {
    final h = household();
    expect(
      () => h.remove(
        'member-a',
        documentPeople: [
          {'self', 'member-a'},
        ],
      ),
      throwsStateError,
    );
    final renamed = h.rename(
      ExperimentalFamilyMember(id: 'member-a', name: 'New fictional name'),
    );
    renamed.requireReferences([
      {'member-a'},
      {'self', 'member-a'},
    ]);
    expect(renamed.people['member-a'], 'New fictional name');
    expect(h.people['member-a'], 'കുടുംബം');
    expect(
      h
          .remove(
            'member-a',
            documentPeople: [
              {'self'},
            ],
          )
          .members,
      isEmpty,
    );
  });
  test('unknown schema, duplicate/extra/missing JSON fields and malformed bytes are refused', () {
    final text = utf8.decode(household().encode());
    for (final modified in [
      text.replaceFirst('"v":1', '"v":2'),
      text.replaceFirst('"v":1', '"v":1,"v":1'),
      text.replaceFirst('"v":1', '"v":1,"extra":false'),
      text.replaceFirst('"languageTag":"ml"', '"other":"ml"'),
      '$text ',
      text.substring(0, text.length - 1),
    ]) {
      expect(
        () => ExperimentalPrivateHousehold.decode(
          Uint8List.fromList(utf8.encode(modified)),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => ExperimentalPrivateHousehold.decode(Uint8List.fromList([255])),
      throwsFormatException,
    );
  });
  test('count and encoded-byte budgets reject without changing the previous household', () {
    final h = household();
    expect(
      () => ExperimentalPrivateHousehold(
        profile: h.profile,
        members: [
          for (var n = 0; n < 128; n++)
            ExperimentalFamilyMember(id: 'p$n', name: 'Name'),
        ],
      ),
      throwsArgumentError,
    );
    final oversized = ExperimentalPrivateHousehold(
      profile: h.profile,
      members: [
        for (var n = 0; n < 127; n++)
          ExperimentalFamilyMember(id: 'p$n', name: 'न' * 120),
      ],
    );
    expect(() => oversized.encode(), throwsStateError);
    expect(h.members.length, 1);
  });
}
