import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_private_trips.dart';

String id(int n) => n.toRadixString(16).padLeft(32, '0');
ExperimentalPrivateTrip trip({
  String name = 'Fictional trip',
  Set<String> people = const {'self'},
  Set<String>? docs,
  DateTime? created,
  DateTime? updated,
  String? key,
}) => ExperimentalPrivateTrip(
  id: key ?? id(1),
  name: name,
  createdAtUtc: created ?? DateTime.utc(2026),
  updatedAtUtc: updated ?? DateTime.utc(2026),
  travelerIds: people,
  documentIds: docs ?? {id(2)},
);
void main() {
  test(
    'folders use version 2 and preserve independent member tags and links',
    () {
      final folder = ExperimentalPrivateTrip(
        id: id(8),
        name: 'Meeting',
        isFolder: true,
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        travelerIds: {'self'},
        documentIds: {id(2)},
      );
      final mixed = ExperimentalPrivateTrips([trip(), folder]);
      expect(jsonDecode(utf8.decode(mixed.encode()))['version'], 2);
      final restored = ExperimentalPrivateTrips.decode(mixed.encode());
      expect(restored.trips.where((t) => t.isFolder).single.name, 'Meeting');
      final unlinked = restored.withoutDocument(
        id(2),
        changedAtUtc: DateTime.utc(2026, 2),
      );
      expect(unlinked.trips.where((t) => t.isFolder).single.isFolder, isTrue);
      expect(unlinked.trips.where((t) => t.isFolder).single.travelerIds, {
        'self',
      });
      expect(
        jsonDecode(
          utf8.decode(ExperimentalPrivateTrips([trip()]).encode()),
        )['version'],
        1,
      );
      expect(
        () => mixed.put(
          ExperimentalPrivateTrip(
            id: id(8),
            name: 'Meeting',
            createdAtUtc: DateTime.utc(2026),
            updatedAtUtc: DateTime.utc(2026),
          ),
        ),
        throwsStateError,
      );
    },
  );
  test(
    'trip snapshot owns references and roundtrips canonical Unicode metadata',
    () {
      final people = {'self'}, documents = {id(2)};
      final value = ExperimentalPrivateTrips([
        trip(name: 'Fictional केरल', people: people, docs: documents),
      ]);
      people.clear();
      documents.clear();
      final opened = ExperimentalPrivateTrips.decode(value.encode());
      expect(opened.trips.single.name, 'Fictional केरल');
      expect(opened.trips.single.travelerIds, {'self'});
      expect(opened.trips.single.documentIds, {id(2)});
      expect(
        () => opened.trips.single.documentIds.clear(),
        throwsUnsupportedError,
      );
    },
  );
  test('known family/document references are mandatory', () {
    final value = ExperimentalPrivateTrips([trip()]);
    expect(
      () => value.requireReferences(people: {}, documents: {id(2)}),
      throwsStateError,
    );
    expect(
      () => value.requireReferences(people: {'self'}, documents: {}),
      throwsStateError,
    );
    value.requireReferences(people: {'self'}, documents: {id(2)});
  });
  test('rename preserves creation and rejects backwards modification time', () {
    final value = ExperimentalPrivateTrips([trip()]);
    final updated = value.put(
      trip(name: 'Renamed', updated: DateTime.utc(2027)),
    );
    expect(updated.trips.single.createdAtUtc, DateTime.utc(2026));
    expect(() => updated.put(trip()), throwsStateError);
    expect(
      () => value.put(trip(created: DateTime.utc(2025))),
      throwsStateError,
    );
  });
  test('logical unlink changes only trips containing the document and preserves creation', () {
    final value = ExperimentalPrivateTrips([
      trip(),
      trip(key: id(3), docs: {}),
    ]);
    final updated = value.withoutDocument(
      id(2),
      changedAtUtc: DateTime.utc(2027),
    );
    expect(updated.trips.first.documentIds, isEmpty);
    expect(updated.trips.first.createdAtUtc, DateTime.utc(2026));
    expect(updated.trips.first.updatedAtUtc, DateTime.utc(2027));
    expect(identical(updated.trips.last, value.trips.last), isTrue);
    expect(value.trips.first.documentIds, {id(2)});
  });
  test('malformed schemas, duplicate references and noncanonical bytes are refused', () {
    final base = jsonDecode(
      utf8.decode(ExperimentalPrivateTrips([trip()]).encode()),
    ) as Map;
    for (final change in <void Function(Map)>[
      (m) => m['version'] = 2,
      (m) => m['extra'] = true,
      (m) => (m['trips'] as List).add((m['trips'] as List).first),
      (m) => (m['trips'] as List).first['travelers'] = ['self', 'self'],
      (m) => (m['trips'] as List).first['documents'] = ['../escape'],
      (m) => (m['trips'] as List).first['created'] = 0.5,
      (m) => (m['trips'] as List).first['updated'] = -1,
    ]) {
      final copy = jsonDecode(jsonEncode(base)) as Map;
      change(copy);
      expect(
        () => ExperimentalPrivateTrips.decode(
          Uint8List.fromList(utf8.encode(jsonEncode(copy))),
        ),
        throwsFormatException,
      );
    }
    final encoded = ExperimentalPrivateTrips([trip()]).encode();
    expect(
      () =>
          ExperimentalPrivateTrips.decode(Uint8List.fromList([...encoded, 32])),
      throwsFormatException,
    );
    expect(
      () => ExperimentalPrivateTrips.decode(Uint8List.fromList([255])),
      throwsFormatException,
    );
  });
  test('metadata, traveler, count and byte limits are bounded', () {
    expect(() => trip(name: 'a' * 121), throwsArgumentError);
    expect(() => trip(name: 'a\nb'), throwsArgumentError);
    expect(
      () => trip(people: {for (var n = 0; n < 33; n++) 'person$n'}),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPrivateTrips([
        for (var n = 1; n <= 65; n++) trip(key: id(n)),
      ]),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPrivateTrips([trip(), trip()]),
      throwsArgumentError,
    );
    final many = ExperimentalPrivateTrips([
      for (var n = 1; n <= 20; n++)
        trip(
          key: id(n),
          name: 'x' * 120,
          docs: {for (var d = 1; d <= 40; d++) id(100 + d)},
        ),
    ]);
    expect(many.encode, throwsFormatException);
  });
}
