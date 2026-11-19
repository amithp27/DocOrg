part of '../experimental_wallet_catalog.dart';

// Traversal-local verified facts only. No document/page/key/session/source or
// callback is retained. Every occurrence rechecks snapshot-local identities,
// order, ownership and metadata links; only immutable leaf authentication is reused.
final class _TraversalLeafDocument {
  _TraversalLeafDocument(ExperimentalCatalogDocument doc)
    : id = Uint8List.fromList(doc._id),
      identity = _hex(doc._id),
      kind = doc.kind,
      people = Set<String>.unmodifiable(doc.personIds),
      assets = List<ExperimentalPagedClosureObject>.unmodifiable([
        for (final asset in doc.assets)
          ExperimentalPagedClosureObject._(
            ExperimentalPagedClosureKind.payload,
            asset._id,
            asset.ciphertextBytes,
            asset._digest,
          ),
      ]);
  final Uint8List id;
  final String identity;
  final ExperimentalDocumentKind kind;
  final Set<String> people;
  final List<ExperimentalPagedClosureObject> assets;
}

final class _TraversalLeafSummary {
  _TraversalLeafSummary(this.reference, List<_TraversalLeafDocument> documents)
    : documents = List.unmodifiable(documents),
      identity = _hex(reference.objectId) {
    // Conservative accounting includes container/object/typed-array overhead,
    // UTF-16 owner names and copied descriptors. This is a cache admission bound,
    // not a claim about the SDK/VM's measured process memory.
    var bytes = 512;
    for (final doc in documents) {
      bytes += 320; // Includes document ID, hex identity and containers.
      for (final person in doc.people) bytes += 64 + person.length * 2;
      bytes += doc.assets.length * 160;
    }
    byteCost = bytes;
  }
  final ExperimentalPagedReference reference;
  final String identity;
  final List<_TraversalLeafDocument> documents;
  late final int byteCost;
}

bool _traversalLeafDescriptorSame(
  ExperimentalPagedReference a,
  ExperimentalPagedReference b,
) =>
    a.kind == b.kind &&
    a.ciphertextBytes == b.ciphertextBytes &&
    a.recordCount == b.recordCount &&
    _recordIdCompare(a.objectId, b.objectId) == 0 &&
    _recordIdCompare(a.firstRecordId, b.firstRecordId) == 0 &&
    _recordIdCompare(a.lastRecordId, b.lastRecordId) == 0 &&
    _traversalLeafBytesSame(a.digest, b.digest);

bool _traversalLeafBytesSame(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) if (a[i] != b[i]) return false;
  return true;
}

final class _TraversalLeafMemo {
  _TraversalLeafMemo(this.byteLimit, this.pageLimit);
  final int byteLimit, pageLimit;
  final _entries = LinkedHashMap<String, _TraversalLeafSummary>();
  int _bytes = 0;
  _TraversalLeafSummary? find(ExperimentalPagedReference reference) {
    final id = _hex(reference.objectId), entry = _entries.remove(id);
    if (entry == null) return null;
    if (!_traversalLeafDescriptorSame(entry.reference, reference))
      throw const FormatException('Traversal retained leaf descriptor differs');
    _entries[id] = entry; // Most recently used.
    return entry;
  }

  void admit(_TraversalLeafSummary summary) {
    if (pageLimit == 0 || summary.byteCost > byteLimit) return;
    final previous = _entries.remove(summary.identity);
    if (previous != null) _bytes -= previous.byteCost;
    // Subtraction keeps admission arithmetic within the validated budget.
    while (_entries.isNotEmpty &&
        (_entries.length >= pageLimit ||
            summary.byteCost > byteLimit - _bytes)) {
      final victim = _entries.remove(_entries.keys.first)!;
      _bytes -= victim.byteCost;
    }
    _entries[summary.identity] = summary;
    _bytes += summary.byteCost;
  }

  void clear() {
    _entries.clear();
    _bytes = 0;
  }
}
