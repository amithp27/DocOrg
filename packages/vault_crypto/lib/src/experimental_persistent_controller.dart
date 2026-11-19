part of '../experimental_wallet_controller.dart';

final class _IndexStale implements Exception {}
final class _IndexSource {
  _IndexSource(this.revision, this.listing, this.labels);
  final int revision;
  final ExperimentalDocumentList listing;
  final Map<ExperimentalDocumentKind, String> labels;
}
final class _IndexSearch {
  _IndexSearch(this.source, this.revision, this.text, this.person, this.newest,
      {this.after, this.done});
  final int source, revision;
  final String text;
  final String? person;
  final bool newest;
  final ExperimentalIndexPosition? after;
  final Completer<void>? done;
}

/// Optional, disposable cache. A single event-driven job owns opening/building/
/// searching, while authoritative source operations remain entirely independent.
final class _PersistentController {
  _PersistentController(this.controller, this.session, this.generation);
  final ExperimentalWalletController controller;
  final ExperimentalEnrolledWalletSession session;
  final int generation;
  int _revision = 0;
  bool _stopped = false, _disabled = false, _using = false, _sourcePending = false;
  Future<void>? _job;
  _IndexSource? _wantedSource, _ready;
  _IndexSearch? _wantedSearch;
  ExperimentalPersistentIndexPort? _port;
  Uint8List? _cookie;
  ExperimentalIndexPosition? _next;
  bool get using => _using && !_stopped && !_disabled &&
      controller._generation == generation;
  bool get hasMore => using && _next != null;
  bool get _live => !_stopped && !_disabled && !controller._disposed &&
      generation == controller._generation && identical(controller._session, session);

  void _discardSearch() {
    _wantedSearch?.done?.complete();
    _wantedSearch = null;
  }
  void sourceChanging() {
    if (!_live) return;
    _sourcePending = true; ++_revision;
    _using = false; _ready = null; _next = null; _wantedSource = null;
    _discardSearch();
    try { _port?.revoke(); } catch (_) { _disable(); return; }
    controller._filter(); // Source-first RAM during an awaited source operation.
  }
  void sourceChanged() {
    if (!_live) return;
    final listing = controller._listing;
    if (listing == null) return;
    _sourcePending = false; ++_revision;
    _using = false; _ready = null; _next = null;
    _discardSearch();
    _wantedSource = _IndexSource(_revision, listing,
        Map.unmodifiable(controller._typeSearchLabels));
    // Interrupt an obsolete operation now, then join its session-owned cleanup
    // before creating another owner. No source key/store cancellation is used.
    try { _port?.revoke(); } catch (_) { _disable(); return; }
    _schedule();
  }
  _IndexSearch _search({ExperimentalIndexPosition? after,
      Completer<void>? done}) => _IndexSearch(_revision,
      controller._searchRevision, controller._query,
      controller._personFilter, controller._newestFirst, after: after, done: done);
  void filterChanged() {
    if (!_live || _sourcePending) return;
    _using = false; _next = null;
    _discardSearch();
    _wantedSearch = _search();
    _schedule();
  }
  Future<void> loadMore() {
    if (!using || _next == null || controller._loadingMore) return Future.value();
    controller._loadingMore = true;
    final done = Completer<void>();
    _discardSearch();
    _wantedSearch = _search(after: _next, done: done);
    _schedule();
    controller._notify();
    return done.future;
  }
  Future<void> stop() {
    _stopped = true; ++_revision;
    _using = false; _ready = null; _next = null; _wantedSource = null;
    _discardSearch();
    try { _port?.revoke(); } catch (_) { /* Session retains exact cleanup. */ }
    _cookie?.fillRange(0, _cookie!.length, 0); _cookie = null;
    return _job ?? Future.value();
  }
  void _schedule() {
    if (!_live || _job != null) return;
    final done = Completer<void>(); _job = done.future;
    // One scheduling yield, no timer/polling loop or background service.
    Future<void>(() async {
      try {
        while (_live) {
          final source = _wantedSource;
          if (source != null) {
            _wantedSource = null;
            try { await _build(source); }
            catch (_) {
              if (_sameSource(source)) _disable();
              // An obsolete source is intentionally abandoned without finish.
            }
            continue;
          }
          final search = _wantedSearch;
          if (search == null) break;
          _wantedSearch = null;
          try { await _query(search); }
          catch (_) { if (_sameSearch(search)) _disable(); }
          finally { search.done?.complete(); }
        }
      } catch (_) {
        if (_live) _disable();
      } finally {
        _job = null; done.complete();
        if (_live && (_wantedSource != null || _wantedSearch != null)) _schedule();
      }
    }).ignore();
  }
  bool _sameSource(_IndexSource source) => _live &&
      source.revision == _revision && identical(controller._listing, source.listing);
  void _checkSource(_IndexSource source) {
    if (!_sameSource(source)) throw _IndexStale();
  }
  bool _sameSearch(_IndexSearch request) => _live && !_sourcePending &&
      request.source == _revision && request.revision == controller._searchRevision;
  void _disable() {
    _disabled = true; _using = false; _ready = null; _next = null;
    _wantedSource = null; _discardSearch();
    try { _port?.revoke(); } catch (_) { /* Session owns failed release. */ }
    _cookie?.fillRange(0, _cookie!.length, 0); _cookie = null;
    if (!_stopped && generation == controller._generation && !controller._disposed) {
      // Cache failure is deliberately not an operationFailed/lock/source error.
      controller._filter(); controller._notify();
    }
  }

  ExperimentalMetadataRecord _record(ExperimentalStoredDocument doc,
      Map<ExperimentalDocumentKind, String> labels) => ExperimentalMetadataRecord(
    document: ExperimentalDocumentDraft(id: _id(doc), kind: doc.kind,
        name: doc.name, personIds: doc.personIds),
    createdAtUtc: doc.createdAtUtc,
    typeLabel: doc.customTypeName ?? doc.kind.displayLabel,
    typeSearchAliases: [if (doc.customTypeName == null && labels[doc.kind] != null)
      labels[doc.kind]!],
  );
  String _id(ExperimentalStoredDocument doc) => doc.documentId
      .map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  Map<String, String> _people(_IndexSource source) => {
    'self': 'Myself', ...?source.listing.household?.people,
  };
  Future<Uint8List> _sourceCookie(_IndexSource source) async {
    final sodium = await SodiumSumoInit.init();
    _checkSource(source);
    final kinds = ExperimentalDocumentKind.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    // Stable schema/query/display-alias revision, never an unlock/session epoch.
    final revision = Uint8List.fromList(utf8.encode(jsonEncode([
      'controller-index-v1;DSIX1;DSIR1;projection1;document-LF;family;self=Myself;trip-empty',
      for (final kind in kinds) [kind.name, kind.displayLabel, source.labels[kind]],
    ])));
    Uint8List? digest;
    try {
      digest = sodium.crypto.genericHash(message: revision, outLen: 32);
      return ExperimentalIndexCodec.cookie(vaultId: session.vaultId,
          head: source.listing.head, labelRevision: digest);
    } finally {
      revision.fillRange(0, revision.length, 0);
      digest?.fillRange(0, digest.length, 0);
    }
  }
  Iterable<ExperimentalIndexEntity> _entities(_IndexSource source) sync* {
    for (final person in _people(source).entries) {
      final payload = ExperimentalProjectionPerson(id: person.key, name: person.value).encode();
      late ExperimentalIndexEntity entity;
      try {
        entity = ExperimentalIndexEntity(kind: ExperimentalIndexEntityKind.member,
            id: person.key, createdUs: 0, payload: payload, fields: [person.value]);
      } finally { payload.fillRange(0, payload.length, 0); }
      yield entity;
    }
    final trips = source.listing.trips?.trips ?? const <ExperimentalPrivateTrip>[];
    for (final trip in trips) {
      final payload = Uint8List.fromList(utf8.encode(jsonEncode({'version': 1, 'id': trip.id})));
      late ExperimentalIndexEntity entity;
      try {
        entity = ExperimentalIndexEntity(kind: ExperimentalIndexEntityKind.trip,
            id: trip.id, createdUs: trip.createdAtUtc.microsecondsSinceEpoch,
            payload: payload, fields: const []); // RAM never searches trip names.
      } finally { payload.fillRange(0, payload.length, 0); }
      yield entity;
    }
    for (final doc in source.listing.documents) {
      final record = _record(doc, source.labels), id = _id(doc);
      final payload = ExperimentalProjectionDocument(record).encode();
      late ExperimentalIndexEntity entity;
      try {
        entity = ExperimentalIndexEntity(kind: ExperimentalIndexEntityKind.document,
          id: id, createdUs: doc.createdAtUtc.microsecondsSinceEpoch,
          type: doc.kind.name, payload: payload,
          fields: [[doc.name, record.typeLabel, ...record.typeSearchAliases]
              .join('\n').toLowerCase()],
          links: [
            for (final person in doc.personIds)
              ExperimentalIndexLink(ExperimentalIndexEntityKind.member, person),
            for (final trip in trips.where((t) => t.documentIds.contains(id)))
              ExperimentalIndexLink(ExperimentalIndexEntityKind.trip, trip.id),
          ]);
      } finally { payload.fillRange(0, payload.length, 0); }
      yield entity;
    }
  }
  void _ok(int status) {
    if (status != 0) throw StateError('Disposable index incomplete');
  }
  Future<void> _build(_IndexSource source) async {
    await session.closePersistentIndex();
    _port = null;
    _checkSource(source);
    final cookie = await _sourceCookie(source);
    try {
      _checkSource(source);
      final port = controller.createPersistentIndex!();
      _port = port; // Session registers the key/cleanup owner before its first await.
      await session.attachPersistentIndex(port);
      _checkSource(source);
      final admitted = await port.admit(cookie);
      _checkSource(source);
      if (admitted != 0) {
        _ok(await port.begin(cookie)); _checkSource(source);
        var batch = <ExperimentalIndexEntity>[], bytes = 12;
        Future<void> put() async {
          if (batch.isEmpty) return;
          _ok(await port.put(batch)); _checkSource(source);
          batch = []; bytes = 12;
        }
        for (final entity in _entities(source)) {
          _checkSource(source);
          final encoded = ExperimentalIndexCodec.batch([entity]);
          final length = encoded.length - 12;
          encoded.fillRange(0, encoded.length, 0);
          if (batch.length == 128 || bytes + length > ExperimentalIndexCodec.maximumPacketBytes) {
            await put();
          }
          batch.add(entity); bytes += length;
        }
        await put();
        _ok(await port.flush()); _checkSource(source);
        _ok(await port.finish(documents: source.listing.documents.length,
            members: _people(source).length,
            trips: source.listing.trips?.trips.length ?? 0));
        _checkSource(source);
      }
      _cookie?.fillRange(0, _cookie!.length, 0);
      _cookie = Uint8List.fromList(cookie); _ready = source;
      // Pending query rechecks the current RAM prefix before replacing it.
      _wantedSearch ??= _search();
    } finally { cookie.fillRange(0, cookie.length, 0); }
  }
  Future<void> _query(_IndexSearch request) async {
    final source = _ready, port = _port, cookie = _cookie;
    if (!_sameSearch(request) || source == null || port == null || cookie == null) return;
    if (request.after == null &&
        (controller._visible.length > 50 || controller._loadingMore)) {
      return; // Keep an expanded RAM prefix until the user's next filter/query.
    }
    final query = ExperimentalIndexQuery(text: request.text,
        personId: request.person ?? '', newest: request.newest, limit: 50,
        after: request.after);
    final result = await port.query(cookie, query);
    if (!_sameSearch(request)) return;
    _checkSource(source);
    if (request.after == null &&
        (controller._visible.length > 50 || controller._loadingMore)) return;
    _ok(result.status);
    final ids = <String>{};
    if (request.after != null) {
      for (final doc in controller._visible) ids.add(_id(doc));
    }
    final documents = <ExperimentalStoredDocument>[];
    for (final row in result.rows) {
      final doc = controller._indexedDocuments[row.id];
      if (doc == null || !ids.add(row.id) ||
          doc.createdAtUtc.microsecondsSinceEpoch != row.createdUs) {
        throw StateError('Disposable index source mismatch');
      }
      final actual = row.payload;
      final expected = ExperimentalProjectionDocument(_record(doc, source.labels)).encode();
      try {
        if (actual.length != expected.length ||
            Iterable<int>.generate(actual.length).any((i) => actual[i] != expected[i])) {
          throw StateError('Disposable index payload mismatch');
        }
      } finally {
        actual.fillRange(0, actual.length, 0); expected.fillRange(0, expected.length, 0);
      }
      documents.add(doc); // Display authenticated source DTOs, never cache payloads.
    }
    if (!_sameSearch(request)) return;
    _using = true;
    _next = result.more
        ? ExperimentalIndexPosition(result.rows.last.createdUs, result.rows.last.id) : null;
    controller._nextSearchPage = null;
    controller._visible = List.unmodifiable([
      if (request.after != null) ...controller._visible, ...documents,
    ]);
    controller._loadingMore = false;
    controller._notify();
  }
}
