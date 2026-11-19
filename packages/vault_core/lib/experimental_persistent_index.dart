/// Portable, key-free transport for the disposable encrypted metadata index.
/// No result or cookie authorizes vault reads, mutations, recovery or publication.
library;

import 'dart:convert';
import 'dart:typed_data';

enum ExperimentalIndexEntityKind { document, member, trip }

String _id(String value, {bool empty = false}) {
  if ((empty && value.isEmpty) ||
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(value))
    return value;
  throw ArgumentError('Index identity');
}

Uint8List _text(String value, int maximum) {
  if (value.runes.any((r) => r == 0 || (r >= 0xd800 && r <= 0xdfff)))
    throw ArgumentError('Index scalar text');
  final bytes = Uint8List.fromList(utf8.encode(value));
  if (bytes.length > maximum) throw ArgumentError('Index text budget');
  return bytes;
}

// Keep identical integer representation on Dart VM and browser runtimes. Actual
// document upload timestamps fit comfortably; unsupported caches fall back to RAM.
const experimentalIndexMaxTimeUs = 9007199254740991;
void _time(int value) {
  if (value < 0 || value > experimentalIndexMaxTimeUs)
    throw ArgumentError('Index timestamp');
}

final class ExperimentalIndexLink {
  ExperimentalIndexLink(this.kind, String id) : id = _id(id) {
    if (kind == ExperimentalIndexEntityKind.document)
      throw ArgumentError('Index link kind');
  }
  final ExperimentalIndexEntityKind kind;
  final String id;
}

final class ExperimentalIndexEntity {
  ExperimentalIndexEntity({
    required this.kind,
    required String id,
    required this.createdUs,
    this.type = '',
    required Uint8List payload,
    required Iterable<String> fields,
    Iterable<ExperimentalIndexLink> links = const [],
  }) : id = _id(id),
       _payload = Uint8List.fromList(payload),
       fields = List.unmodifiable(
         fields.take(33).map((s) => s.trim().toLowerCase()),
       ),
       links = List.unmodifiable(links.take(65)) {
    _time(createdUs);
    _text(type, 128);
    if (_payload.isEmpty ||
        _payload.length > 12288 ||
        this.fields.length > 32 ||
        this.links.length > 64 ||
        (kind != ExperimentalIndexEntityKind.document && this.links.isNotEmpty))
      throw ArgumentError('Index record budget');
    for (final value in this.fields) _text(value, 4096);
    final identities = <String>{};
    for (final link in this.links) {
      if (!identities.add('${link.kind.index}:${link.id}'))
        throw ArgumentError('Duplicate index link');
    }
  }
  final ExperimentalIndexEntityKind kind;
  final String id, type;
  final int createdUs;
  final Uint8List _payload;
  final List<String> fields;
  final List<ExperimentalIndexLink> links;
}

final class ExperimentalIndexPosition {
  ExperimentalIndexPosition(this.createdUs, String id) : id = _id(id) {
    _time(createdUs);
  }
  final int createdUs;
  final String id;
}

final class ExperimentalIndexQuery {
  ExperimentalIndexQuery({
    this.kind = ExperimentalIndexEntityKind.document,
    String text = '',
    String personId = '',
    String tripId = '',
    this.type = '',
    this.newest = true,
    this.limit = 50,
    this.deadlineMs = 2000,
    this.fromUs,
    this.toUs,
    this.after,
  }) : text = text.trim().toLowerCase(),
       personId = _id(personId, empty: true),
       tripId = _id(tripId, empty: true) {
    _text(this.text, 1024);
    _text(type, 128);
    if (limit < 1 || limit > 200 || deadlineMs < 1 || deadlineMs > 2000)
      throw ArgumentError('Index query budget');
    if (fromUs != null) _time(fromUs!);
    if (toUs != null) _time(toUs!);
    if (fromUs != null && toUs != null && fromUs! >= toUs!)
      throw ArgumentError('Index date range');
  }
  final ExperimentalIndexEntityKind kind;
  final String text, personId, tripId, type;
  final bool newest;
  final int limit, deadlineMs;
  final int? fromUs, toUs;
  final ExperimentalIndexPosition? after;
}

final class ExperimentalIndexRow {
  ExperimentalIndexRow._(this.id, this.createdUs, Uint8List payload)
    : _payload = Uint8List.fromList(payload);
  final String id;
  final int createdUs;
  final Uint8List _payload;
  Uint8List get payload => Uint8List.fromList(_payload);
}

final class ExperimentalIndexReply {
  factory ExperimentalIndexReply.failure(int status) {
    if (status < 1 || status > 7) throw ArgumentError('Index failure status');
    return ExperimentalIndexReply._(status, false, const []);
  }
  ExperimentalIndexReply._(
    this.status,
    this.more,
    List<ExperimentalIndexRow> rows,
  ) : rows = List.unmodifiable(rows);
  final int status;
  final bool more;
  final List<ExperimentalIndexRow> rows;
}

abstract interface class ExperimentalPersistentIndexPort {
  /// Takes ownership of the32-byte DERIVED index key, including rejected opens.
  /// It never accepts a wallet/root/content key. Caller also wipes its transfer.
  Future<void> open(Uint8List indexKey);
  Future<int> begin(Uint8List cookie, {Uint8List? previousCookie});
  Future<int> put(List<ExperimentalIndexEntity> batch);
  Future<int> flush();
  Future<int> finish({
    required int documents,
    required int members,
    required int trips,
  });
  Future<int> admit(Uint8List cookie);
  Future<ExperimentalIndexReply> query(
    Uint8List cookie,
    ExperimentalIndexQuery query,
  );

  /// Revoke Dart visibility/owned buffers synchronously and start native stop.
  void revoke();

  /// Join exact native/local owners; retain and retry failures before replacement.
  Future<void> close();
}

final class ExperimentalIndexCodec {
  static const maximumPacketBytes = 524288;
  static Uint8List batch(List<ExperimentalIndexEntity> records) {
    if (records.length > 128) throw ArgumentError('Index batch budget');
    final out = _Writer(1)..number(records.length, 4);
    for (final record in records) {
      out.number(record.kind.index, 1);
      out.text(record.id, 128);
      out.number(record.createdUs, 8);
      out.text(record.type, 128);
      out.number(record._payload.length, 4);
      out.add(record._payload);
      out.number(record.fields.length, 2);
      for (final field in record.fields) out.text(field, 4096);
      out.number(record.links.length, 2);
      for (final link in record.links) {
        out.number(link.kind.index, 1);
        out.text(link.id, 128);
      }
    }
    return out.finish();
  }

  static Uint8List query(ExperimentalIndexQuery query) {
    final out = _Writer(2)
      ..number(query.kind.index, 1)
      ..number(query.newest ? 1 : 0, 1)
      ..number(query.after == null ? 0 : 1, 1)
      ..number(0, 1)
      ..number(query.limit, 2)
      ..number(query.deadlineMs, 2)
      ..number(query.fromUs ?? -1, 8)
      ..number(query.toUs ?? -1, 8)
      ..number(query.after?.createdUs ?? 0, 8)
      ..text(query.text, 1024)
      ..text(query.personId, 128)
      ..text(query.tripId, 128)
      ..text(query.type, 128)
      ..text(query.after?.id ?? '', 128);
    final bytes = out.finish();
    if (bytes.length > 4096) throw ArgumentError('Index query packet');
    return bytes;
  }

  static Uint8List cookie({
    required Uint8List vaultId,
    required Uint8List head,
    required Uint8List labelRevision,
  }) {
    if (vaultId.length != 16 ||
        vaultId.every((v) => v == 0) ||
        head.length != 129 ||
        labelRevision.length != 32)
      throw ArgumentError('Index cookie bounds');
    final out = BytesBuilder()
      ..add([68, 83, 73, 67, 1, 1, 1, 0])
      ..add(vaultId)
      ..add(head)
      ..add(labelRevision);
    return out.takeBytes();
  }

  static ExperimentalIndexReply reply(
    Uint8List bytes,
    ExperimentalIndexQuery query,
  ) {
    if (bytes.length < 12 || bytes.length > maximumPacketBytes)
      throw const FormatException('Index reply bounds');
    final input = _Reader(bytes);
    if (!_equal(input.take(6), [68, 83, 73, 82, 1, 2]))
      throw const FormatException('Index reply header');
    final status = input.number(1),
        more = input.number(1),
        count = input.number(4);
    if (status > 7 ||
        more > 1 ||
        count > query.limit ||
        (status != 0 && (count != 0 || more != 0)) ||
        (more != 0 && count == 0))
      throw const FormatException('Index reply status/count');
    final rows = <ExperimentalIndexRow>[], seen = <String>{};
    var previous = query.after;
    for (var i = 0; i < count; i++) {
      final id = input.text(), time = input.number(8), length = input.number(4);
      if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
          !seen.add(id) ||
          time < 0 ||
          time > experimentalIndexMaxTimeUs ||
          length < 1 ||
          length > 12288 ||
          (query.fromUs != null && time < query.fromUs!) ||
          (query.toUs != null && time >= query.toUs!))
        throw const FormatException('Index row bounds');
      if (previous != null) {
        final order = time != previous.createdUs
            ? time.compareTo(previous.createdUs)
            : id.compareTo(previous.id);
        if (query.newest ? order >= 0 : order <= 0)
          throw const FormatException('Index cursor/order');
      }
      rows.add(ExperimentalIndexRow._(id, time, input.take(length)));
      previous = ExperimentalIndexPosition(time, id);
    }
    if (!input.ended) throw const FormatException('Index reply trailing bytes');
    return ExperimentalIndexReply._(status, more == 1, rows);
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final class _Writer {
  _Writer(int operation) {
    add([68, 83, 73, 88, 1, operation, 0, 0]);
  }
  final _bytes = BytesBuilder();
  void add(List<int> bytes) {
    if (_bytes.length + bytes.length >
        ExperimentalIndexCodec.maximumPacketBytes)
      throw ArgumentError('Index packet budget');
    _bytes.add(bytes);
  }

  void number(int value, int size) {
    final data = ByteData(size);
    if (size == 8) {
      final bits = BigInt.from(value);
      for (var i = 0; i < 8; i++) {
        data.setUint8(i, ((bits >> (8 * i)) & BigInt.from(255)).toInt());
      }
    } else if (size == 4)
      data.setUint32(0, value, Endian.little);
    else if (size == 2)
      data.setUint16(0, value, Endian.little);
    else
      data.setUint8(0, value);
    add(data.buffer.asUint8List());
  }

  void text(String value, int maximum) {
    final bytes = _text(value, maximum);
    number(bytes.length, 2);
    add(bytes);
  }

  Uint8List finish() => _bytes.takeBytes();
}

final class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int at = 0;
  bool get ended => at == bytes.length;
  Uint8List take(int length) {
    if (length < 0 || length > bytes.length - at)
      throw const FormatException('Index reply truncated');
    final result = Uint8List.sublistView(bytes, at, at + length);
    at += length;
    return result;
  }

  int number(int size) {
    final data = ByteData.sublistView(take(size));
    if (size == 8) {
      var bits = BigInt.zero;
      for (var i = 0; i < 8; i++)
        bits |= BigInt.from(data.getUint8(i)) << (8 * i);
      if (data.getUint8(7) >= 128) bits -= BigInt.one << 64;
      if (bits.abs() > BigInt.from(experimentalIndexMaxTimeUs))
        throw const FormatException('Index integer precision');
      return bits.toInt();
    }
    return switch (size) {
      1 => data.getUint8(0),
      4 => data.getUint32(0, Endian.little),
      _ => data.getUint16(0, Endian.little),
    };
  }

  String text() {
    final length = number(2);
    if (length < 1 || length > 128)
      throw const FormatException('Index row identity bounds');
    return utf8.decode(take(length), allowMalformed: false);
  }
}
