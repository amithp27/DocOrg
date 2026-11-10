/// Synthetic in-memory family/document index. Not encrypted or persistent.
/// A family record is a label inside one vault, not a shared user account.
library;

import 'experimental_document_draft.dart';

final class ExperimentalFamilyDocuments {
  ExperimentalFamilyDocuments({required this.selfId}) {
    _validateId(selfId);
    _people[selfId] = 'Myself';
  }

  final String selfId;
  final Map<String, String> _people = {};
  final Map<String, ExperimentalDocumentDraft> _documents = {};

  Map<String, String> get people => Map.unmodifiable(_people);

  static void _validateId(String id) {
    if (id.trim().isEmpty || id.length > 128)
      throw ArgumentError('Invalid person ID');
  }

  void addFamilyMember({required String id, required String name}) {
    _validateId(id);
    if (name.trim().isEmpty || name.length > 128)
      throw ArgumentError('Invalid person name');
    if (_people.containsKey(id)) throw StateError('Duplicate person');
    _people[id] = name;
  }

  void addDocument(ExperimentalDocumentDraft document) {
    if (!document.personIds.every(_people.containsKey))
      throw StateError('Unknown person');
    if (_documents.containsKey(document.id))
      throw StateError('Duplicate document');
    if (!document.mayPrepareAsset)
      throw StateError('Payment card images deferred');
    _documents[document.id] = document;
  }

  void assignPeople(String documentId, Set<String> personIds) {
    final document = _documents[documentId];
    if (document == null ||
        personIds.isEmpty ||
        !personIds.every(_people.containsKey))
      throw StateError('Unknown document or person');
    _documents[documentId] = document.forPeople(personIds);
  }

  /// Refuses deletion while documents reference the person; never deletes docs.
  void removeFamilyMember(String personId) {
    if (personId == selfId || !_people.containsKey(personId))
      throw StateError('Cannot remove person');
    if (_documents.values.any((doc) => doc.personIds.contains(personId)))
      throw StateError('Person has linked documents');
    _people.remove(personId);
  }

  /// Search document or person name; the optional person filter still narrows.
  List<ExperimentalDocumentDraft> search({
    String query = '',
    String? personId,
  }) {
    if (personId != null && !_people.containsKey(personId))
      throw StateError('Unknown person');
    final normalized = query.trim().toLowerCase();
    return List.unmodifiable(
      _documents.values.where(
        (doc) =>
            (personId == null || doc.personIds.contains(personId)) &&
            (doc.name.toLowerCase().contains(normalized) ||
                doc.personIds.any(
                  (id) => _people[id]!.toLowerCase().contains(normalized),
                )),
      ),
    );
  }
}
