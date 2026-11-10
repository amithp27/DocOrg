/// Synthetic ordering rules, not timestamp persistence or a trusted clock.
library;

enum ExperimentalEntryOrder { newestFirst, oldestFirst }

final class ExperimentalTimedEntry {
  ExperimentalTimedEntry({required this.id, required this.createdAtUtc}) {
    if (id.trim().isEmpty || id.length > 128 || !createdAtUtc.isUtc) {
      throw ArgumentError('A bounded ID and UTC timestamp are required');
    }
  }
  final String id;
  final DateTime createdAtUtc;
}

/// Returns a new immutable list; ties always use ID order. Callers are
/// responsible for authenticated timestamps and recording a successful commit.
List<ExperimentalTimedEntry> experimentalSortEntries(
  Iterable<ExperimentalTimedEntry> entries,
  ExperimentalEntryOrder order,
) {
  final sorted = entries.toList();
  final ids = <String>{};
  for (final entry in sorted) {
    if (!ids.add(entry.id)) throw ArgumentError('Duplicate entry ID');
  }
  sorted.sort((a, b) {
    final chronological = a.createdAtUtc.compareTo(b.createdAtUtc);
    if (chronological == 0) return a.id.compareTo(b.id);
    return order == ExperimentalEntryOrder.oldestFirst
        ? chronological
        : -chronological;
  });
  return List.unmodifiable(sorted);
}
