/// Synthetic single-isolate wallet/reference model. Not persistent, encrypted,
/// authenticated, crash-safe or a substitute for a native transaction.
library;

import 'experimental_trip_folder.dart';

final class ExperimentalTripWallet {
  final Set<String> _items = {};
  final Map<String, ExperimentalTripFolder> _trips = {};

  Set<String> get itemIds => Set.unmodifiable(_items);
  ExperimentalTripFolder? trip(String id) => _trips[id];

  void addItem(String id) {
    if (id.trim().isEmpty || id.length > 128)
      throw ArgumentError('Invalid item ID');
    if (!_items.add(id)) throw StateError('Duplicate item');
  }

  void addTrip(ExperimentalTripFolder trip) {
    if (_trips.containsKey(trip.id)) throw StateError('Duplicate trip');
    if (!trip.members.every(_items.contains)) throw StateError('Unknown item');
    _trips[trip.id] = trip;
  }

  void link(String tripId, String itemId) {
    final trip = _trips[tripId];
    if (trip == null || !_items.contains(itemId))
      throw StateError('Unknown trip or item');
    _trips[tripId] = trip.link(itemId);
  }

  void unlink(String tripId, String itemId) {
    final trip = _trips[tripId];
    if (trip == null) throw StateError('Unknown trip');
    _trips[tripId] = trip.unlink(itemId);
  }

  /// Removes a collection only; underlying wallet items are retained.
  void deleteTrip(String tripId) {
    if (_trips.remove(tripId) == null) throw StateError('Unknown trip');
  }

  /// This synchronous in-memory update removes every link to the deleted item.
  void deleteItem(String itemId) {
    if (!_items.contains(itemId)) throw StateError('Unknown item');
    final updated = <String, ExperimentalTripFolder>{};
    for (final entry in _trips.entries) {
      updated[entry.key] = entry.value.unlink(itemId);
    }
    _items.remove(itemId);
    _trips.addAll(updated);
  }
}
