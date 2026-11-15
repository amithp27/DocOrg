/// Immutable portable private profile/family metadata candidate. This module
/// validates bytes and references; encryption and account access are external.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'experimental_language_options.dart';
import 'experimental_preferences.dart';

String _text(String input, int runes, int bytes, {bool lineBreaks = false}) {
  final value = input.trim();
  final encoded = utf8.encode(value);
  if (value.isEmpty ||
      value.runes.length > runes ||
      encoded.length > bytes ||
      utf8.decode(encoded, allowMalformed: false) != value ||
      value.runes.any(
        (r) => (r < 32 && !(lineBreaks && (r == 10 || r == 13))) || r == 127,
      )) {
    throw ArgumentError('Private metadata text bounds');
  }
  return value;
}

String? _optional(String? input, int runes, int bytes) =>
    input == null || input.trim().isEmpty ? null : _text(input, runes, bytes);

final class ExperimentalPrivateProfile {
  ExperimentalPrivateProfile({
    String? preferredName,
    String? officialName,
    String? birthDate,
    String? address,
    this.languageTag = 'en',
    this.preferences,
  }) : preferredName = _optional(preferredName, 120, 480),
       officialName = _optional(officialName, 120, 480),
       birthDate = _date(birthDate),
       address = address == null || address.trim().isEmpty
           ? null
           : _text(address, 1024, 4096, lineBreaks: true) {
    if (!languages.contains(languageTag))
      throw ArgumentError('Unsupported language');
  }
  static final Set<String> languages = Set.unmodifiable(
    ExperimentalLanguage.values.map((language) => language.code),
  );
  final String? preferredName, officialName, birthDate, address;
  final String languageTag;
  final ExperimentalUserPreferences? preferences;

  ExperimentalPrivateProfile copyWith({
    String? officialName,
    String? languageTag,
    ExperimentalUserPreferences? preferences,
  }) => ExperimentalPrivateProfile(
    preferredName: preferredName,
    officialName: officialName ?? this.officialName,
    birthDate: birthDate,
    address: address,
    languageTag: languageTag ?? this.languageTag,
    preferences: preferences ?? this.preferences,
  );
  static String? _date(String? input) {
    if (input == null || input.isEmpty) return null;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(input))
      throw ArgumentError('Invalid date');
    final year = int.parse(input.substring(0, 4)),
        month = int.parse(input.substring(5, 7)),
        day = int.parse(input.substring(8));
    if (year < 1 || month < 1 || month > 12 || day < 1 || day > 31)
      throw ArgumentError('Invalid date');
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day)
      throw ArgumentError('Invalid date');
    return input;
  }

  Map<String, Object?> toJson() => {
    'preferredName': preferredName,
    'officialName': officialName,
    'birthDate': birthDate,
    'address': address,
    'languageTag': languageTag,
    if (preferences != null) 'preferences': preferences!.toJson(),
  };
}

final class ExperimentalFamilyMember {
  ExperimentalFamilyMember({
    required String id,
    required String name,
    String? relationship,
  }) : id = _text(id, 128, 128),
       name = _text(name, 120, 480),
       relationship = _optional(relationship, 64, 256) {
    if (this.id == 'self') throw ArgumentError('Reserved person identity');
  }
  final String id, name;
  final String? relationship;
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'relationship': relationship,
  };
}

final class ExperimentalPrivateHousehold {
  ExperimentalPrivateHousehold({
    required this.profile,
    Iterable<ExperimentalFamilyMember> members = const [],
  }) : members = List.unmodifiable(members) {
    if (this.members.length > 127 ||
        this.members.map((m) => m.id).toSet().length != this.members.length) {
      throw ArgumentError('Family count or duplicate identity');
    }
  }
  static const maxEncodedBytes = 48 * 1024;
  final ExperimentalPrivateProfile profile;
  final List<ExperimentalFamilyMember> members;
  Set<String> get personIds =>
      Set.unmodifiable({'self', for (final member in members) member.id});
  Map<String, String> get people => Map.unmodifiable({
    'self': profile.officialName ?? profile.preferredName ?? 'Myself',
    for (final member in members) member.id: member.name,
  });
  void requireReferences(Iterable<Set<String>> references) {
    final known = personIds;
    if (references.any((ids) => ids.isEmpty || !ids.every(known.contains))) {
      throw StateError('Family change would orphan a document');
    }
  }

  ExperimentalPrivateHousehold withProfile(ExperimentalPrivateProfile value) =>
      ExperimentalPrivateHousehold(profile: value, members: members);
  ExperimentalPrivateHousehold add(ExperimentalFamilyMember member) =>
      ExperimentalPrivateHousehold(
        profile: profile,
        members: [...members, member],
      );
  ExperimentalPrivateHousehold rename(ExperimentalFamilyMember member) {
    if (!members.any((m) => m.id == member.id))
      throw StateError('Unknown person');
    return ExperimentalPrivateHousehold(
      profile: profile,
      members: [for (final m in members) m.id == member.id ? member : m],
    );
  }

  ExperimentalPrivateHousehold remove(
    String id, {
    required Iterable<Set<String>> documentPeople,
  }) {
    if (id == 'self' || !members.any((m) => m.id == id))
      throw StateError('Unknown or self person');
    final next = ExperimentalPrivateHousehold(
      profile: profile,
      members: members.where((m) => m.id != id),
    );
    next.requireReferences(documentPeople);
    return next;
  }

  Uint8List encode() {
    final sorted = members.toList()..sort((a, b) => a.id.compareTo(b.id));
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'v': profile.preferences == null ? 1 : 2,
          'profile': profile.toJson(),
          'members': [for (final member in sorted) member.toJson()],
        }),
      ),
    );
    if (bytes.length > maxEncodedBytes)
      throw StateError('Private household metadata limit');
    return bytes;
  }

  static ExperimentalPrivateHousehold decode(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxEncodedBytes)
      throw const FormatException('Private household bounds');
    try {
      final text = utf8.decode(bytes, allowMalformed: false);
      final value = jsonDecode(text);
      if (value is! Map<String, dynamic> ||
          (value['v'] != 1 && value['v'] != 2) ||
          value['profile'] is! Map<String, dynamic> ||
          value['members'] is! List) {
        throw const FormatException('Unknown household schema');
      }
      final p = value['profile'] as Map<String, dynamic>;
      final profile = ExperimentalPrivateProfile(
        preferredName: p['preferredName'] as String?,
        officialName: p['officialName'] as String?,
        birthDate: p['birthDate'] as String?,
        address: p['address'] as String?,
        languageTag: p['languageTag'] as String,
        preferences: value['v'] == 2
            ? ExperimentalUserPreferences.fromJson(
                Map<String, Object?>.from(p['preferences'] as Map),
              )
            : null,
      );
      final raw = value['members'] as List;
      if (raw.length > 127) throw const FormatException('Family count limit');
      final members = <ExperimentalFamilyMember>[];
      for (final entry in raw) {
        if (entry is! Map<String, dynamic>)
          throw const FormatException('Invalid family member');
        members.add(
          ExperimentalFamilyMember(
            id: entry['id'] as String,
            name: entry['name'] as String,
            relationship: entry['relationship'] as String?,
          ),
        );
      }
      final result = ExperimentalPrivateHousehold(
        profile: profile,
        members: members,
      );
      // Canonical exact encoding rejects duplicate/unknown keys, absent fields,
      // noncanonical whitespace/order and silent normalization on read.
      final canonical = result.encode();
      try {
        if (utf8.decode(canonical) != text)
          throw const FormatException('Noncanonical household');
      } finally {
        canonical.fillRange(0, canonical.length, 0);
      }
      return result;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Invalid private household');
    }
  }
}
