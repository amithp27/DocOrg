/// Bounded logical projection records, never an authoritative wallet/backup.
/// Encoded bytes are plaintext metadata: callers must protect/clear them and
/// bind a complete projection to an authenticated source/session separately.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'experimental_document_draft.dart';
import 'experimental_metadata_index.dart';

const _kinds = <ExperimentalDocumentKind, String>{
  ExperimentalDocumentKind.passport: 'passport',
  ExperimentalDocumentKind.drivingLicence: 'driving-licence',
  ExperimentalDocumentKind.taxPan: 'pan',
  ExperimentalDocumentKind.aadhaar: 'aadhaar',
  ExperimentalDocumentKind.voterId: 'voter-id',
  ExperimentalDocumentKind.workOrEducationId: 'work-education-id',
  ExperimentalDocumentKind.insurance: 'insurance',
  ExperimentalDocumentKind.property: 'property',
  ExperimentalDocumentKind.vehicleRegistration: 'vehicle-registration',
  ExperimentalDocumentKind.visa: 'visa',
  ExperimentalDocumentKind.travelDocument: 'travel-tickets',
  ExperimentalDocumentKind.custom: 'custom',
  ExperimentalDocumentKind.flights: 'flights',
  ExperimentalDocumentKind.stays: 'stays',
  ExperimentalDocumentKind.cabsRentals: 'cabs-rentals',
}; // Independent projection-v1 tokens; never enum.index or catalog wire order.

bool _text(String value, int units, int maximumBytes) {
  if (value.length > units || value.trim().isEmpty) return false;
  final bytes = utf8.encode(value);
  try {
    return bytes.length <= maximumBytes &&
        utf8.decode(bytes, allowMalformed: false) == value &&
        !value.runes.any((r) => r < 32 || r == 127);
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

Map<String, dynamic> _object(Uint8List bytes, int bound) {
  if (bytes.isEmpty || bytes.length > bound) {
    throw const FormatException('Projection record encoding bounds');
  }
  final value = jsonDecode(utf8.decode(bytes, allowMalformed: false));
  if (value is! Map<String, dynamic> || value['version'] != 1) {
    throw const FormatException('Projection record version/object');
  }
  return value;
}

void _canonical(Uint8List input, Uint8List expected) {
  try {
    if (input.length != expected.length ||
        Iterable<int>.generate(input.length)
            .any((i) => input[i] != expected[i])) {
      throw const FormatException('Noncanonical projection record');
    }
  } finally {
    expected.fillRange(0, expected.length, 0);
  }
}

Uint8List _encode(Map<String, Object> value, int bound) {
  final bytes = utf8.encode(jsonEncode(value));
  if (bytes.length > bound) {
    bytes.fillRange(0, bytes.length, 0);
    throw StateError('Projection encoding bound');
  }
  return bytes;
}

final class ExperimentalProjectionPerson {
  ExperimentalProjectionPerson({required this.id, required this.name}) {
    if (!_text(id, 128, 128) || !_text(name, 240, 480)) {
      throw ArgumentError('Projection person bounds');
    }
  }
  static const maxEncodedBytes = 2048;
  final String id, name;
  Uint8List encode() =>
      _encode({'version': 1, 'id': id, 'name': name}, maxEncodedBytes);

  static ExperimentalProjectionPerson decode(Uint8List bytes) {
    try {
      final value = _object(bytes, maxEncodedBytes);
      if (value.length != 3 ||
          value['id'] is! String ||
          value['name'] is! String) {
        throw const FormatException('Projection person schema');
      }
      final result = ExperimentalProjectionPerson(
        id: value['id'],
        name: value['name'],
      );
      _canonical(bytes, result.encode());
      return result;
    } catch (_) {
      throw const FormatException('Invalid projection person record');
    }
  }
}

final class ExperimentalProjectionDocument {
  ExperimentalProjectionDocument(this.record) {
    final doc = record.document;
    final micros = record.createdAtUtc.microsecondsSinceEpoch;
    if (!_kinds.containsKey(doc.kind) ||
        !_text(doc.id, 128, 128) ||
        !_text(doc.name, 256, 1024) ||
        !_text(record.typeLabel, 256, 512) ||
        doc.personIds.any((id) => !_text(id, 128, 128)) ||
        !record.createdAtUtc.isUtc ||
        micros < 0 ||
        micros > maxExactMicros) {
      throw ArgumentError('Projection document bounds');
    }
  }
  static const maxEncodedBytes = 12288;
  // Preserve exact UTC microsecond/ID ordering on native Dart and JavaScript.
  static const maxExactMicros = 9007199254740991;
  final ExperimentalMetadataRecord record;

  Uint8List encode() {
    final doc = record.document, owners = doc.personIds.toList()..sort();
    return _encode({
      'version': 1,
      'id': doc.id,
      'kind': _kinds[doc.kind]!,
      'name': doc.name,
      'typeLabel': record.typeLabel,
      'createdAtUtcMicros': record.createdAtUtc.microsecondsSinceEpoch,
      'personIds': owners,
    }, maxEncodedBytes);
  }

  static ExperimentalProjectionDocument decode(Uint8List bytes) {
    try {
      final value = _object(bytes, maxEncodedBytes);
      final people = value['personIds'], time = value['createdAtUtcMicros'];
      if (value.length != 7 ||
          value['id'] is! String ||
          value['kind'] is! String ||
          value['name'] is! String ||
          value['typeLabel'] is! String ||
          time is! int ||
          time < 0 ||
          time > maxExactMicros ||
          people is! List ||
          people.isEmpty ||
          people.length > 32 ||
          people.any((p) => p is! String) ||
          people.toSet().length != people.length) {
        throw const FormatException('Projection document schema');
      }
      final kinds = _kinds.entries.where((e) => e.value == value['kind']);
      if (kinds.length != 1)
        throw const FormatException('Unknown projection kind');
      final record = ExperimentalMetadataRecord(
        document: ExperimentalDocumentDraft(
          id: value['id'],
          kind: kinds.single.key,
          name: value['name'],
          personIds: people.cast<String>().toSet(),
        ),
        createdAtUtc: DateTime.fromMicrosecondsSinceEpoch(time, isUtc: true),
        typeLabel: value['typeLabel'],
      );
      final result = ExperimentalProjectionDocument(record);
      _canonical(bytes, result.encode());
      return result;
    } catch (_) {
      throw const FormatException('Invalid projection document record');
    }
  }
}
