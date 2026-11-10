import 'package:test/test.dart';
import 'package:vault_core/experimental_entry_order.dart';

void main() {
  test('entry sorting supports both orders with deterministic ties', () {
    final entries = [
      ExperimentalTimedEntry(id: 'b', createdAtUtc: DateTime.utc(2026, 1, 2)),
      ExperimentalTimedEntry(id: 'old', createdAtUtc: DateTime.utc(2026)),
      ExperimentalTimedEntry(id: 'a', createdAtUtc: DateTime.utc(2026, 1, 2)),
    ];
    expect(
      experimentalSortEntries(
        entries,
        ExperimentalEntryOrder.newestFirst,
      ).map((e) => e.id),
      ['a', 'b', 'old'],
    );
    expect(
      experimentalSortEntries(
        entries,
        ExperimentalEntryOrder.oldestFirst,
      ).map((e) => e.id),
      ['old', 'a', 'b'],
    );
    expect(entries.map((e) => e.id), ['b', 'old', 'a']);
    expect(
      () => experimentalSortEntries(
        entries,
        ExperimentalEntryOrder.oldestFirst,
      ).clear(),
      throwsUnsupportedError,
    );
  });

  test('entry sorting rejects invalid identity and non-UTC timestamps', () {
    expect(
      () => ExperimentalTimedEntry(id: '', createdAtUtc: DateTime.utc(2026)),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalTimedEntry(id: 'doc', createdAtUtc: DateTime(2026)),
      throwsArgumentError,
    );
  });

  test('entry sorting rejects duplicate IDs instead of producing ambiguous results', () {
    final entries = [
      ExperimentalTimedEntry(id: 'same', createdAtUtc: DateTime.utc(2026)),
      ExperimentalTimedEntry(id: 'same', createdAtUtc: DateTime.utc(2027)),
    ];
    expect(
      () =>
          experimentalSortEntries(entries, ExperimentalEntryOrder.newestFirst),
      throwsArgumentError,
    );
  });
}
