/// Session-scoped metadata only. Not a persistent/encrypted database or intake.
library;

import 'dart:collection';

import 'experimental_document_draft.dart';
import 'experimental_metadata_query.dart';
import 'vault_core.dart';

final class ExperimentalMetadataRecord {
  ExperimentalMetadataRecord({
    required this.document,
    required this.createdAtUtc,
    required this.typeLabel,
    Iterable<String> typeSearchAliases = const [],
  }) : typeSearchAliases = List.unmodifiable(typeSearchAliases.take(9)) {
    if (!createdAtUtc.isUtc ||
        createdAtUtc.millisecondsSinceEpoch < 0 ||
        typeLabel.length > 256 ||
        typeLabel.runes.length > 128 ||
        typeLabel.trim().isEmpty ||
        this.typeSearchAliases.length > 8 ||
        this.typeSearchAliases.any(
          (label) =>
              label.trim().isEmpty ||
              label.length > 256 ||
              label.runes.length > 128 ||
              label.runes.any((r) => r < 32 || r == 127),
        )) {
      throw ArgumentError('Invalid metadata');
    }
  }
  final ExperimentalDocumentDraft document;
  final DateTime createdAtUtc;
  final String typeLabel;

  /// Public interface aliases only; no change to saved type/name or wire data.
  final List<String> typeSearchAliases;
}

typedef _Key = ({int time, String id});
int _compare(_Key a, _Key b) {
  final time = a.time.compareTo(b.time);
  return time != 0 ? time : a.id.compareTo(b.id);
}

typedef _Tree = SplayTreeMap<_Key, String>;
_Tree _tree() => SplayTreeMap(_compare);
_Key _key(ExperimentalMetadataRecord r) =>
    (time: r.createdAtUtc.microsecondsSinceEpoch, id: r.document.id);

final class ExperimentalMetadataCursor {
  ExperimentalMetadataCursor._(
    this._owner,
    this._revision,
    this._query,
    this._person,
    this._kind,
    this._newest,
    this._last,
  );
  final Object _owner;
  final int _revision;
  final String _query;
  final String? _person;
  final ExperimentalDocumentKind? _kind;
  final bool _newest;
  final _Key _last;
}

final class ExperimentalMetadataPage {
  ExperimentalMetadataPage._(
    List<ExperimentalMetadataRecord> records,
    this.next,
    this.scanned,
  ) : records = List.unmodifiable(records);
  final List<ExperimentalMetadataRecord> records;

  /// A page can be empty but have continuation when its scan budget is spent.
  final ExperimentalMetadataCursor? next;
  final int scanned;
}

/// Stable UTC/id ordering, person/type lookup trees and bounded cursor scans.
/// Call close synchronously on lock; epoch checks also reject stale access.
/// Previously returned objects and managed-memory strings cannot be erased.
final class ExperimentalMetadataIndex {
  ExperimentalMetadataIndex(this._epoch) : _ticket = _epoch.capture();
  final OperationEpoch _epoch;
  final OperationTicket _ticket;
  final Object _identity = Object();
  final Map<String, String> _people = {};
  final Map<String, ExperimentalMetadataRecord> _records = {};
  final Map<String, String> _searchText = {};
  final _Tree _all = _tree();
  final Map<String, _Tree> _byPerson = {};
  final Map<ExperimentalDocumentKind, _Tree> _byKind = {};
  int _revision = 0;
  bool _closed = false;

  void _check() {
    if (_closed || !_epoch.accepts(_ticket)) {
      close();
      throw StateError('Metadata session closed');
    }
  }

  void close() {
    _closed = true;
    _people.clear();
    _records.clear();
    _searchText.clear();
    _all.clear();
    _byPerson.clear();
    _byKind.clear();
  }

  int get length {
    _check();
    return _records.length;
  }

  /// Renaming preserves stable owner links; duplicate display names are allowed.
  void setPerson(String id, String name) {
    _check();
    if (id.trim().isEmpty ||
        id.length > 128 ||
        name.length > 256 ||
        name.runes.length > 128 ||
        name.trim().isEmpty) {
      throw ArgumentError('Invalid person');
    }
    _people[id] = name.toLowerCase();
    _revision++;
  }

  void removePerson(String id) {
    _check();
    if (!_people.containsKey(id) || (_byPerson[id]?.isNotEmpty ?? false)) {
      throw StateError('Unknown or linked person');
    }
    _people.remove(id);
    _byPerson.remove(id);
    _revision++;
  }

  void upsert(ExperimentalMetadataRecord record) {
    _check();
    final doc = record.document;
    if (!doc.mayPrepareAsset || !doc.personIds.every(_people.containsKey)) {
      throw StateError('Deferred card or unknown owner');
    }
    final old = _records[doc.id];
    if (old != null && old.createdAtUtc != record.createdAtUtc) {
      throw StateError('Creation time is immutable');
    }
    if (old != null) _unindex(old);
    final key = _key(record);
    _records[doc.id] = record;
    _searchText[doc.id] = [
      doc.name,
      record.typeLabel,
      ...record.typeSearchAliases,
    ].join('\n').toLowerCase();
    _all[key] = doc.id;
    (_byKind[doc.kind] ??= _tree())[key] = doc.id;
    for (final person in doc.personIds) {
      (_byPerson[person] ??= _tree())[key] = doc.id;
    }
    _revision++;
  }

  void _unindex(ExperimentalMetadataRecord record) {
    final key = _key(record);
    _all.remove(key);
    final kindTree = _byKind[record.document.kind]!;
    kindTree.remove(key);
    if (kindTree.isEmpty) _byKind.remove(record.document.kind);
    for (final person in record.document.personIds) {
      final tree = _byPerson[person]!;
      tree.remove(key);
      if (tree.isEmpty) _byPerson.remove(person);
    }
  }

  void remove(String id) {
    _check();
    final old = _records.remove(id);
    if (old == null) throw StateError('Unknown document');
    _unindex(old);
    _searchText.remove(id);
    _revision++;
  }

  ExperimentalMetadataPage search({
    String query = '',
    String? personId,
    ExperimentalDocumentKind? kind,
    bool newestFirst = true,
    int limit = 50,
    int scanBudget = 1024,
    ExperimentalMetadataCursor? cursor,
  }) {
    _check();
    return searchQuery(
      ExperimentalMetadataQuery(
        text: query,
        personId: personId,
        kind: kind,
        newestFirst: newestFirst,
        limit: limit,
        scanBudget: scanBudget,
      ),
      cursor: cursor,
    );
  }

  ExperimentalMetadataPage searchQuery(
    ExperimentalMetadataQuery request, {
    ExperimentalMetadataCursor? cursor,
  }) {
    _check();
    final personId = request.personId,
        kind = request.kind,
        newestFirst = request.newestFirst,
        limit = request.limit,
        scanBudget = request.scanBudget;
    if (personId != null && !_people.containsKey(personId)) {
      throw StateError('Unknown person');
    }
    final normalized = request.text;
    if (cursor != null &&
        (!identical(cursor._owner, _identity) ||
            cursor._revision != _revision ||
            cursor._query != normalized ||
            cursor._person != personId ||
            cursor._kind != kind ||
            cursor._newest != newestFirst)) {
      throw StateError('Stale or mismatched cursor; restart search');
    }
    var tree = _all;
    if (personId != null) tree = _byPerson[personId] ?? _tree();
    if (kind != null) {
      final candidate = _byKind[kind] ?? _tree();
      if (candidate.length < tree.length) tree = candidate;
    }
    _Key? nextKey(_Key k) =>
        newestFirst ? tree.lastKeyBefore(k) : tree.firstKeyAfter(k);
    var key = cursor == null
        ? (newestFirst ? tree.lastKey() : tree.firstKey())
        : nextKey(cursor._last);
    final result = <ExperimentalMetadataRecord>[];
    var scanned = 0;
    _Key? last;
    while (key != null && scanned < scanBudget && result.length < limit) {
      final record = _records[tree[key]!]!;
      scanned++;
      last = key;
      final doc = record.document;
      if ((personId == null || doc.personIds.contains(personId)) &&
          (kind == null || doc.kind == kind) &&
          (_searchText[doc.id]!.contains(normalized) ||
              doc.personIds.any((id) => _people[id]!.contains(normalized)))) {
        result.add(record);
      }
      key = nextKey(key);
    }
    return ExperimentalMetadataPage._(
      result,
      key == null
          ? null
          : ExperimentalMetadataCursor._(
              _identity,
              _revision,
              normalized,
              personId,
              kind,
              newestFirst,
              last!,
            ),
      scanned,
    );
  }
}
