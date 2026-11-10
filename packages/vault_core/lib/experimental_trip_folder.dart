/// Synthetic in-memory trip membership model. Not encrypted persistence.
/// The caller must validate that each opaque item ID exists in the same vault,
/// and coordinate updates, authorization, lifecycle and durable storage.
library;

final class ExperimentalTripFolder {
  ExperimentalTripFolder._(this.id, this.title, Set<String> members)
    : _members = Set.unmodifiable(members);

  factory ExperimentalTripFolder({required String id, required String title}) {
    _validateId(id);
    if (title.trim().isEmpty || title.length > 256) {
      throw ArgumentError('Invalid trip title');
    }
    return ExperimentalTripFolder._(id, title, {});
  }

  static const maxMembers = 1024;
  final String id;
  final String title;
  final Set<String> _members;

  Set<String> get members => _members;

  static void _validateId(String id) {
    if (id.trim().isEmpty || id.length > 128)
      throw ArgumentError('Invalid opaque ID');
  }

  ExperimentalTripFolder link(String itemId) {
    _validateId(itemId);
    if (_members.contains(itemId)) return this;
    if (_members.length >= maxMembers) throw StateError('Trip is full');
    return ExperimentalTripFolder._(id, title, {..._members, itemId});
  }

  /// Removes only the membership; this model has no document-delete operation.
  ExperimentalTripFolder unlink(String itemId) {
    _validateId(itemId);
    if (!_members.contains(itemId)) return this;
    final remaining = {..._members}..remove(itemId);
    return ExperimentalTripFolder._(id, title, remaining);
  }
}
