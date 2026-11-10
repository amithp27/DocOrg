/// Synthetic in-memory traveler projection. No storage, upload or sharing.
library;

import 'experimental_document_draft.dart';
import 'experimental_family_documents.dart';

final class ExperimentalTripTravelers {
  ExperimentalTripTravelers(this._family);
  final ExperimentalFamilyDocuments _family;
  final Set<String> _tagged = {};
  static const maxTravelers = 32;

  Set<String> get tagged => Set.unmodifiable(_tagged);

  void tag(String personId) {
    if (!_family.people.containsKey(personId))
      throw StateError('Unknown person');
    if (!_tagged.contains(personId) && _tagged.length >= maxTravelers) {
      throw StateError('Too many travelers');
    }
    _tagged.add(personId);
  }

  void untag(String personId) => _tagged.remove(personId);

  /// Existing local records only: no copies, downloads, permissions or sync.
  /// Missing travelers are errors rather than silently linked to another person.
  Map<String, List<ExperimentalDocumentDraft>> identityDocuments() {
    final result = <String, List<ExperimentalDocumentDraft>>{};
    for (final personId in _tagged) {
      final documents = _family
          .search(personId: personId)
          .where(
            (doc) =>
                doc.kind == ExperimentalDocumentKind.aadhaar ||
                doc.kind == ExperimentalDocumentKind.taxPan ||
                doc.kind == ExperimentalDocumentKind.passport,
          );
      result[personId] = List.unmodifiable(documents);
    }
    return Map.unmodifiable(result);
  }
}
