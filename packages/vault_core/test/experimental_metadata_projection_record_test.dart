import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/experimental_metadata_projection_record.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  ExperimentalProjectionDocument make({
    ExperimentalDocumentKind kind = ExperimentalDocumentKind.insurance,
    Set<String> people = const {'self', 'family-b'},
    String name = 'परिवार policy',
    String label = 'Insurance',
    DateTime? time,
  }) => ExperimentalProjectionDocument(
    ExperimentalMetadataRecord(
      document: ExperimentalDocumentDraft(
        id: 'document-1',
        kind: kind,
        name: name,
        personIds: people,
      ),
      typeLabel: label,
      createdAtUtc: time ?? DateTime.utc(2026, 11, 12, 0, 0, 0, 0, 17),
    ),
  );
  Uint8List encoded(Object? value) =>
      Uint8List.fromList(utf8.encode(jsonEncode(value)));
  Map<String, dynamic> object() =>
      jsonDecode(utf8.decode(make().encode())) as Map<String, dynamic>;

  test(
    'person round trip preserves Unicode and literal text without rewriting',
    () {
      for (final name in ['Anaya', 'അനയ', 'परिवार', '  Asha  ']) {
        final person = ExperimentalProjectionPerson(id: 'family-b', name: name);
        final bytes = person.encode(), original = person.encode();
        final decoded = ExperimentalProjectionPerson.decode(
          bytes.asUnmodifiableView(),
        );
        expect(decoded.id, person.id);
        expect(decoded.name, name);
        expect(bytes, original);
        expect(
          bytes.length,
          lessThanOrEqualTo(ExperimentalProjectionPerson.maxEncodedBytes),
        );
      }
    },
  );
  for (final kind in ExperimentalDocumentKind.values.where(
    (k) => !k.isDeferredPaymentCard,
  )) {
    test('projection kind ${kind.name} has explicit round-trip token', () {
      final source = make(
        kind: kind,
        people: kind.isPersonalIdentity ? {'self'} : {'self', 'family-b'},
      );
      final bytes = source.encode(), saved = source.encode();
      final result = ExperimentalProjectionDocument.decode(
        bytes.asUnmodifiableView(),
      );
      expect(result.record.document.kind, kind);
      expect(result.record.document.name, source.record.document.name);
      expect(
        result.record.document.personIds,
        source.record.document.personIds,
      );
      expect(result.record.createdAtUtc, source.record.createdAtUtc);
      expect(bytes, saved);
    });
  }
  test(
    'owner ordering canonicalizes only serialization, never identity or names',
    () {
      expect(
        make(people: {'self', 'family-b'}).encode(),
        make(people: {'family-b', 'self'}).encode(),
      );
      final value = object();
      value['personIds'] = ['self', 'family-b'];
      expect(
        () => ExperimentalProjectionDocument.decode(encoded(value)),
        throwsFormatException,
      );
      value['personIds'] = ['self', 'self'];
      expect(
        () => ExperimentalProjectionDocument.decode(encoded(value)),
        throwsFormatException,
      );
    },
  );
  test(
    'valid long custom type is indexable without a UTF16 false rejection',
    () {
      final label = List.filled(80, '😀').join();
      final value = make(kind: ExperimentalDocumentKind.custom, label: label);
      final decoded = ExperimentalProjectionDocument.decode(value.encode());
      final index = ExperimentalMetadataIndex(OperationEpoch());
      index.setPerson('self', 'Myself');
      index.setPerson('family-b', 'Anaya');
      index.upsert(decoded.record);
      expect(index.search(query: label).records.single.typeLabel, label);
      index.close();
    },
  );
  test(
    'valid family names outside BMP remain searchable after record decoding',
    () {
      final name = List.filled(100, '𠀀').join();
      final person = ExperimentalProjectionPerson.decode(
        ExperimentalProjectionPerson(id: 'family-b', name: name).encode(),
      );
      final index = ExperimentalMetadataIndex(OperationEpoch());
      index.setPerson('self', 'Myself');
      index.setPerson(person.id, person.name);
      index.upsert(
        ExperimentalProjectionDocument.decode(make().encode()).record,
      );
      expect(
        index.search(query: name).records.single.document.id,
        'document-1',
      );
      index.close();
    },
  );
  test(
    'microseconds round trip through exact native/browser integer boundary',
    () {
      for (final micros in [
        0,
        1,
        ExperimentalProjectionDocument.maxExactMicros - 1,
        ExperimentalProjectionDocument.maxExactMicros,
      ]) {
        final value = make(
          time: DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true),
        );
        expect(
          ExperimentalProjectionDocument.decode(value.encode())
              .record
              .createdAtUtc
              .microsecondsSinceEpoch,
          micros,
        );
      }
      expect(
        () => make(
          time: DateTime.fromMicrosecondsSinceEpoch(
            ExperimentalProjectionDocument.maxExactMicros + 1,
            isUtc: true,
          ),
        ),
        throwsArgumentError,
      );
    },
  );
  test(
    'unknown schemas/kinds/secrets/owner duplicates and malformed types refuse',
    () {
      for (final change in <void Function(Map<String, dynamic>)>[
        (v) => v['version'] = 2,
        (v) => v['version'] = true,
        (v) => v['kind'] = 'future',
        (v) => v['contentKey'] = 'must-never-be-here',
        (v) => v['createdAtUtcMicros'] = 1.5,
        (v) => v['createdAtUtcMicros'] =
            ExperimentalProjectionDocument.maxExactMicros + 1,
        (v) => v['personIds'] = ['self', 'self'],
        (v) => v['personIds'] = [1],
        (v) => v['personIds'] = [],
        (v) => v['name'] = 'bad\nname',
      ]) {
        final value = object();
        change(value);
        expect(
          () => ExperimentalProjectionDocument.decode(encoded(value)),
          throwsFormatException,
        );
      }
      final raw = utf8.decode(make().encode());
      expect(
        () => ExperimentalProjectionDocument.decode(
          Uint8List.fromList(
            utf8.encode(
              raw.replaceFirst('"version":1', '"version":1,"version":1'),
            ),
          ),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'truncation and invalid UTF8 expose no private plaintext in diagnostics',
    () {
      const private = 'private-generated-marker';
      for (final bytes in [
        Uint8List.fromList(utf8.encode('{"name":"$private"')),
        Uint8List.fromList([255, 255]),
        Uint8List(0),
        Uint8List(12289),
      ]) {
        try {
          ExperimentalProjectionDocument.decode(bytes);
          fail('Invalid record accepted');
        } on FormatException catch (error) {
          expect(error.source, isNull);
          expect(error.toString(), isNot(contains(private)));
        }
      }
    },
  );
  test(
    'bad person fields/versions cannot be repaired or silently accepted',
    () {
      for (final value in <Object?>[
        {'version': 2, 'id': 'self', 'name': 'Name'},
        {
          'version': 1,
          'id': 'self',
          'name': 'Name',
          'address': 'not-index-data',
        },
        {'version': 1, 'id': '', 'name': 'Name'},
        {'version': 1, 'id': 'self', 'name': 'bad\nname'},
        {'version': 1, 'id': 'self', 'name': '\ud800'},
      ]) {
        expect(
          () => ExperimentalProjectionPerson.decode(encoded(value)),
          throwsFormatException,
        );
      }
      expect(
        () => ExperimentalProjectionPerson(
          id: List.filled(129, 'x').join(),
          name: 'Name',
        ),
        throwsArgumentError,
      );
    },
  );
  test(
    'reference index still rejects orphan owners before adding decoded records',
    () {
      final index = ExperimentalMetadataIndex(OperationEpoch());
      index.setPerson('self', 'Myself');
      final decoded = ExperimentalProjectionDocument.decode(make().encode());
      expect(() => index.upsert(decoded.record), throwsStateError);
      expect(index.length, 0);
      index.close();
    },
  );
  test('payment-card image placeholders are excluded from projection v1', () {
    for (final kind in [
      ExperimentalDocumentKind.creditCardPlaceholder,
      ExperimentalDocumentKind.debitCardPlaceholder,
    ]) {
      expect(() => make(kind: kind), throwsArgumentError);
    }
  });
}
