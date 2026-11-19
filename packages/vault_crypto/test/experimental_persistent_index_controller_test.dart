import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_persistent_index.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

String _hex(Uint8List bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
final class _Cache {
  Uint8List? cookie;
  final entities = <String, ExperimentalIndexEntity>{};
}
String _entityKey(ExperimentalIndexEntity e) => '${e.kind.index}:${e.id}';
Uint8List _payload(ExperimentalIndexEntity entity) {
  final bytes = ExperimentalIndexCodec.batch([entity]);
  try {
    var at = 13; // DSIX header8, count4, entity kind1.
    int n(int size) {
      final d = ByteData.sublistView(bytes, at, at + size); at += size;
      return size == 2 ? d.getUint16(0, Endian.little) : d.getUint32(0, Endian.little);
    }
    void text() { final length = n(2); at += length; }
    text(); at += 8; text();
    final length = n(4);
    return Uint8List.fromList(bytes.sublist(at, at + length));
  } finally { bytes.fillRange(0, bytes.length, 0); }
}
ExperimentalIndexReply _reply(List<ExperimentalIndexEntity> entities,
    ExperimentalIndexQuery query, bool more) {
  final out = BytesBuilder()..add([68, 83, 73, 82, 1, 2, 0, more ? 1 : 0]);
  void n(int value, int size) {
    final d = ByteData(size);
    if (size == 8) {
      final bits = BigInt.from(value), mask = BigInt.from(0xffffffff);
      d.setUint32(0, (bits & mask).toInt(), Endian.little);
      d.setUint32(4, ((bits >> 32) & mask).toInt(), Endian.little);
    } else if (size == 4) { d.setUint32(0, value, Endian.little); }
    else { d.setUint16(0, value, Endian.little); }
    out.add(d.buffer.asUint8List());
  }
  n(entities.length, 4);
  for (final e in entities) {
    final id = utf8.encode(e.id), payload = _payload(e);
    n(id.length, 2); out.add(id); n(e.createdUs, 8);
    n(payload.length, 4); out.add(payload); payload.fillRange(0, payload.length, 0);
  }
  final bytes = out.takeBytes();
  try { return ExperimentalIndexCodec.reply(bytes, query); }
  finally { bytes.fillRange(0, bytes.length, 0); }
}

final class _Port implements ExperimentalPersistentIndexPort {
  _Port(this.cache);
  final _Cache cache;
  final calls = <String>[];
  final cookies = <Uint8List>[];
  final batches = <List<ExperimentalIndexEntity>>[];
  Completer<void>? holdOpen, holdBuild, holdQuery;
  bool failOpen = false, failBuild = false, failQuery = false, failClose = false;
  bool corruptId = false, corruptTime = false, corruptPayload = false, revoked = false;
  int admitted = 0, closes = 0, queriesFinished = 0;
  final opened = Completer<void>(), queried = Completer<void>();
  final finished = Completer<void>();
  @override
  Future<void> open(Uint8List key) async {
    calls.add('open'); expect(key.length, 32); key.fillRange(0, key.length, 0);
    opened.complete(); await holdOpen?.future;
    if (failOpen) throw StateError('Synthetic cache open');
  }
  @override
  Future<int> admit(Uint8List cookie) async {
    calls.add('admit'); cookies.add(Uint8List.fromList(cookie));
    final same = cache.cookie != null && _hex(cache.cookie!) == _hex(cookie);
    if (same) admitted++;
    return same ? 0 : 7;
  }
  @override
  Future<int> begin(Uint8List cookie, {Uint8List? previousCookie}) async {
    calls.add('begin'); cache.cookie = null; cache.entities.clear();
    cookies.add(Uint8List.fromList(cookie)); return 0;
  }
  @override
  Future<int> put(List<ExperimentalIndexEntity> batch) async {
    calls.add('put'); await holdBuild?.future;
    if (failBuild) throw StateError('Synthetic cache build');
    expect(batch.length, lessThanOrEqualTo(128));
    final packet = ExperimentalIndexCodec.batch(batch);
    expect(packet.length, lessThanOrEqualTo(524288));
    packet.fillRange(0, packet.length, 0);
    batches.add(List.of(batch));
    for (final e in batch) cache.entities[_entityKey(e)] = e;
    return 0;
  }
  @override
  Future<int> flush() async { calls.add('flush'); return 0; }
  @override
  Future<int> finish({required int documents, required int members, required int trips}) async {
    calls.add('finish');
    for (final entry in [(ExperimentalIndexEntityKind.document, documents),
      (ExperimentalIndexEntityKind.member, members), (ExperimentalIndexEntityKind.trip, trips)]) {
      expect(cache.entities.values.where((e) => e.kind == entry.$1).length, entry.$2);
    }
    cache.cookie = Uint8List.fromList(cookies.last);
    if (!finished.isCompleted) finished.complete();
    return 0;
  }
  @override
  Future<ExperimentalIndexReply> query(Uint8List cookie, ExperimentalIndexQuery query) async {
    calls.add('query'); if (!queried.isCompleted) queried.complete();
    await holdQuery?.future;
    if (failQuery) throw StateError('Synthetic cache query');
    expect(_hex(cookie), _hex(cache.cookie!));
    final matches = cache.entities.values.where((e) {
      if (e.kind != query.kind) return false;
      if (query.personId.isNotEmpty && !e.links.any((l) => l.kind == ExperimentalIndexEntityKind.member && l.id == query.personId)) return false;
      final fields = <String>[...e.fields];
      for (final link in e.links) {
        fields.addAll(cache.entities['${link.kind.index}:${link.id}']?.fields ?? const []);
      }
      return fields.any((f) => f.contains(query.text));
    }).toList()..sort((a, b) {
      final time = a.createdUs.compareTo(b.createdUs);
      final order = time != 0 ? time : a.id.compareTo(b.id);
      return query.newest ? -order : order;
    });
    final after = query.after;
    final selected = matches.where((e) {
      if (after == null) return true;
      final time = e.createdUs.compareTo(after.createdUs);
      final order = time != 0 ? time : e.id.compareTo(after.id);
      return query.newest ? order < 0 : order > 0;
    }).toList();
    if ((corruptId || corruptTime || corruptPayload) && selected.isNotEmpty) {
      final e = selected.first;
      selected[0] = ExperimentalIndexEntity(kind: e.kind,
          id: corruptId ? 'foreign' : e.id,
          createdUs: e.createdUs + (corruptTime ? 1 : 0),
          payload: corruptPayload ? Uint8List.fromList([1]) : _payload(e), fields: const []);
    }
    final reply = _reply(selected.take(query.limit).toList(), query, selected.length > query.limit);
    queriesFinished++; return reply;
  }
  @override
  void revoke() { calls.add('revoke'); revoked = true; }
  @override
  Future<void> close() async {
    calls.add('close'); closes++;
    // Native stop releases stalled work; the test must not strand its owner.
    for (final gate in [holdOpen, holdBuild, holdQuery]) {
      if (gate != null && !gate.isCompleted) gate.complete();
    }
    if (failClose) throw StateError('Synthetic cache close');
  }
}

Future<void> _until(bool Function() condition) async {
  // Bounded test synchronization only, never production polling.
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  throw StateError('Synthetic index did not settle');
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController controller;
  late _Cache cache;
  final ports = <_Port>[];
  _Port Function(_Cache)? nextPort;
  setUp(() async {
    memory = MemoryPort(); cache = _Cache(); ports.clear(); nextPort = null;
    await prepareSyntheticDeviceEnrollment(port: memory, registerKeyRevocation: (_) {});
    controller = ExperimentalWalletController(locator: memory.enrollmentId!,
      createPort: () => memory,
      createPersistentIndex: () {
        final port = nextPort?.call(cache) ?? _Port(cache);
        ports.add(port); return port;
      });
  });
  tearDown(() async {
    for (final p in ports) p.failClose = false;
    await controller.dispose(); memory.dispose();
  });
  Future<void> add(String name, {ExperimentalDocumentKind kind = ExperimentalDocumentKind.custom,
      String? customType, Set<String> people = const {'self'}}) => controller.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])), sourceDisplayName: 'generated.bin',
    friendlyName: name, customTypeName: customType, kind: kind,
    personIds: people, knownPeople: controller.reviewedListing?.household?.personIds ?? {'self'});
  Future<void> settled() => _until(() => controller.usingPersistentIndex);
  Future<List<String>> all() async {
    final result = controller.documents.map((d) => _hex(d.documentId)).toList();
    while (controller.hasMoreDocuments) {
      await controller.loadMoreDocuments();
      result.addAll(controller.documents.skip(result.length).map((d) => _hex(d.documentId)));
    }
    return result;
  }

  test('native first50/keyset pages equal RAM order without omissions or duplicates', () async {
    // Hold all cache opening while generated source writes complete.
    final gate = Completer<void>(); nextPort = (cache) => _Port(cache)..holdOpen = gate;
    await controller.unlock();
    await controller.updateHousehold(household: ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(), members: [for (var i = 0; i < 30; i++)
        ExperimentalFamilyMember(id: 'member-$i', name: 'Generated family $i')]),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    for (var i = 0; i < 105; i++) await add('Generated $i');
    final ram = await all(); expect(ram.length, 105);
    gate.complete();
    await _until(() => ports.any((p) => p.calls.contains('finish')));
    expect(controller.documents.length, 105, reason: 'Background readiness must preserve expanded RAM prefix');
    final active = ports.last, replyGate = Completer<void>();
    final before = active.queriesFinished;
    active.holdQuery = replyGate;
    controller.setQuery('');
    await _until(() => active.calls.contains('query'));
    await controller.loadMoreDocuments();
    expect(controller.documents.length, 100);
    replyGate.complete();
    await _until(() => active.queriesFinished > before);
    expect(controller.documents.length, 100, reason: 'Late native first page must not truncate RAM');
    expect(controller.usingPersistentIndex, isFalse);
    controller.setQuery(''); await settled();
    expect(controller.documents.length, 50);
    final native = await all();
    expect(native, ram); expect(native.toSet().length, 105);
    expect(active.batches.length, greaterThan(1));
    controller.setNewestFirst(false); await settled();
    expect(await all(), ram.reversed.toList());
  });

  test('cookie is stable across unlocks and complete cache is admitted without rebuilding', () async {
    await controller.unlock(); await settled();
    final first = Uint8List.fromList(cache.cookie!);
    await controller.lock(); await controller.unlock(); await settled();
    expect(cache.cookie, first);
    expect(ports.last.admitted, 1); expect(ports.last.calls, isNot(contains('begin')));
  });

  test('family, self, saved custom type and localized aliases match RAM including literalLF', () async {
    await controller.unlock();
    await controller.updateHousehold(household: ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(preferredName: 'Owner name'),
      members: [ExperimentalFamilyMember(id: 'family', name: 'Family literal % _')]),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await add('Policy', kind: ExperimentalDocumentKind.insurance, people: {'family'});
    await add('Saved', customType: 'Insurance');
    controller.setDocumentTypeSearchLabels({ExperimentalDocumentKind.insurance: 'बीमा',
      ExperimentalDocumentKind.custom: 'Custom translated'});
    await settled();
    for (final text in ['family literal % _', 'policy\ninsurance\nबीमा', 'बीमा',
      'Custom translated', 'Insurance', 'owner name']) {
      controller.setQuery(text);
      final ram = controller.documents.map((d) => _hex(d.documentId)).toList();
      await settled();
      expect(controller.documents.map((d) => _hex(d.documentId)), ram, reason: text);
    }
    controller.setPersonFilter('family'); await settled();
    final ram = controller.documents.map((d) => d.name).toList();
    controller.setQuery('family'); await settled();
    expect(controller.documents.map((d) => d.name), ['Policy']);
    expect(ram.length, lessThanOrEqualTo(1));
  });

  test('metadata/member/profile/trip changes invalidate source cookie; trip names do not add matches', () async {
    await controller.unlock(); await add('Original'); await settled();
    final cookies = <String>{_hex(cache.cookie!)};
    await controller.renameDocument(documentId: controller.documents.single.documentId,
      reviewedHead: controller.reviewedListing!.head, name: 'Renamed', action: controller.beginAction());
    await settled(); cookies.add(_hex(cache.cookie!));
    await controller.updateHousehold(household: ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(preferredName: 'Changed self'),
      members: [ExperimentalFamilyMember(id: 'family', name: 'New family')]),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await settled(); cookies.add(_hex(cache.cookie!));
    await controller.updateHousehold(household: ExperimentalPrivateHousehold(
      profile: controller.reviewedListing!.household!.profile,
      members: [ExperimentalFamilyMember(id: 'family', name: 'Renamed family')]),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await settled(); cookies.add(_hex(cache.cookie!));
    await controller.updateHousehold(household: controller.reviewedListing!.household!.withProfile(
      ExperimentalPrivateProfile(preferredName: 'Profile only change')),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await settled(); cookies.add(_hex(cache.cookie!));
    final now = DateTime.utc(2026);
    await controller.putTrip(trip: ExperimentalPrivateTrip(id: '00000000000000000000000000000006', name: 'TripOnly',
      createdAtUtc: now, updatedAtUtc: now,
      documentIds: {_hex(controller.documents.single.documentId)}),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await settled(); cookies.add(_hex(cache.cookie!));
    expect(cookies.length, 6);
    expect(cache.entities.values.where((e) => e.kind == ExperimentalIndexEntityKind.trip).single.fields, isEmpty);
    controller.setQuery('triponly'); await settled(); expect(controller.documents, isEmpty);
  });

  test('late filter reply is discarded and only latest query is scheduled', () async {
    await controller.unlock(); await add('Alpha'); await add('Beta'); await settled();
    final port = ports.last, gate = Completer<void>(); port.holdQuery = gate;
    final before = port.calls.where((c) => c == 'query').length;
    controller.setQuery('alpha');
    await _until(() => port.calls.where((c) => c == 'query').length > before);
    controller.setQuery('absent'); controller.setQuery('beta');
    gate.complete(); await settled();
    expect(controller.query, 'beta'); expect(controller.documents.single.name, 'Beta');
    expect(port.calls.where((c) => c == 'query').length, before + 2);
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });

  test('locale/head/lock invalidate late native results and cursors synchronously', () async {
    await controller.unlock(); await add('Policy', kind: ExperimentalDocumentKind.insurance); await settled();
    final old = ports.last, gate = Completer<void>(); old.holdQuery = gate;
    controller.setQuery('insurance');
    await _until(() => old.calls.where((c) => c == 'query').length >= 2);
    controller.setDocumentTypeSearchLabels({ExperimentalDocumentKind.insurance: 'Local alias'});
    gate.complete(); await settled();
    expect(old.revoked, isTrue);
    controller.setQuery('local alias'); await settled(); expect(controller.documents.single.name, 'Policy');
    final active = ports.last; active.holdQuery = Completer<void>();
    controller.setQuery('policy');
    await _until(() => active.calls.where((c) => c == 'query').length >= 3);
    final closing = controller.lock();
    expect(controller.documents, isEmpty); expect(controller.usingPersistentIndex, isFalse);
    expect(controller.hasMoreDocuments, isFalse);
    await closing; expect(controller.phase, ExperimentalWalletPhase.locked);
  });

  for (final failure in ['open', 'build', 'query']) {
    test('$failure cache failure never fails a source save or locks the wallet', () async {
      nextPort = (cache) => _Port(cache)
        ..failOpen = failure == 'open' ..failBuild = failure == 'build'
        ..failQuery = failure == 'query';
      await controller.unlock(); await add('Source survives');
      await _until(() => ports.any((p) => p.revoked));
      await controller.refresh();
      expect(controller.phase, ExperimentalWalletPhase.ready);
      expect(controller.problem, isNull);
      expect(controller.documents.single.name, 'Source survives');
      expect(controller.usingPersistentIndex, isFalse);
    });
  }

  test('source CRUD proceeds while derived-key open is held', () async {
    final gate = Completer<void>(); nextPort = (cache) => _Port(cache)..holdOpen = gate;
    await controller.unlock(); await _until(() => ports.isNotEmpty);
    await ports.first.opened.future;
    await add('Saved during cache opening');
    expect(controller.documents.single.name, 'Saved during cache opening');
    expect(controller.phase, ExperimentalWalletPhase.ready);
    gate.complete(); await settled();
  });

  test('head changes abandon an incomplete build without finishing its stale cookie', () async {
    final gate = Completer<void>();
    nextPort = (cache) => _Port(cache)..holdBuild = ports.isEmpty ? gate : null;
    await controller.unlock();
    await _until(() => ports.isNotEmpty && ports.first.calls.contains('put'));
    final old = ports.first;
    await add('New source');
    expect(controller.phase, ExperimentalWalletPhase.ready);
    gate.complete(); await settled();
    expect(old.calls, isNot(contains('finish')));
    expect(controller.documents.single.name, 'New source');
  });

  test('failed old cache join disables replacement while source CRUD stays usable', () async {
    await controller.unlock(); await settled();
    final old = ports.last, count = ports.length;
    old.failClose = true;
    await add('Source after cleanup fault');
    await _until(() => old.closes > 0);
    await controller.refresh();
    expect(controller.phase, ExperimentalWalletPhase.ready);
    expect(controller.documents.single.name, 'Source after cleanup fault');
    expect(ports.length, count);
    old.failClose = false;
    await controller.lock(); await controller.unlock(); await settled();
    expect(ports.length, greaterThan(count));
  });

  test('unsupported metadata identities fall back to RAM without changing source', () async {
    await controller.unlock();
    await controller.updateHousehold(household: ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(),
      members: [ExperimentalFamilyMember(id: 'परिवार', name: 'Family')]),
      reviewedHead: controller.reviewedListing!.head, action: controller.beginAction());
    await add('Source only', people: {'परिवार'});
    await _until(() => ports.any((p) => p.revoked));
    controller.setQuery('family');
    expect(controller.documents.single.name, 'Source only');
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });

  for (final fault in ['id', 'time', 'payload']) {
    test('untrusted cache $fault is rejected while RAM remains available', () async {
      await controller.unlock(); await add('Authenticated'); await settled();
      ports.last..corruptId = fault == 'id' ..corruptTime = fault == 'time'
        ..corruptPayload = fault == 'payload';
      controller.setQuery('authenticated');
      await _until(() => !controller.usingPersistentIndex && ports.last.revoked);
      expect(controller.documents.single.name, 'Authenticated');
      expect(controller.phase, ExperimentalWalletPhase.ready);
    });
  }

  test('a head change during a held query rejects its result without blocking mutation', () async {
    await controller.unlock(); await add('Before'); await settled();
    final old = ports.last, gate = Completer<void>(); old.holdQuery = gate;
    final before = old.calls.where((c) => c == 'query').length;
    controller.setQuery('before');
    await _until(() => old.calls.where((c) => c == 'query').length > before);
    await controller.renameDocument(documentId: controller.documents.single.documentId,
      reviewedHead: controller.reviewedListing!.head, name: 'After', action: controller.beginAction());
    expect(controller.phase, ExperimentalWalletPhase.ready);
    expect(controller.documents, isEmpty);
    gate.complete(); await settled();
    expect(controller.documents, isEmpty);
    controller.setQuery('after'); await settled();
    expect(controller.documents.single.name, 'After');
  });

  test('failed native cleanup blocks unlock replacement until exact session retry joins', () async {
    await controller.unlock(); await settled();
    final port = ports.last; port.failClose = true;
    await expectLater(controller.lock(), throwsStateError);
    expect(controller.phase, ExperimentalWalletPhase.blocked);
    final created = ports.length;
    await expectLater(controller.unlock(), throwsStateError);
    expect(ports.length, created);
    port.failClose = false;
    await controller.lock(); await controller.unlock(); await settled();
    expect(ports.length, greaterThan(created));
  });
}
