/// Synthetic in-memory document classification. No file intake, encryption,
/// persistence, parsing or identity verification is implemented here.
library;

enum ExperimentalDocumentKind {
  passport,
  drivingLicence,
  taxPan,
  aadhaar,
  voterId,
  workOrEducationId,
  insurance,
  property,
  vehicleRegistration,
  visa,
  travelDocument,
  custom,
  creditCardPlaceholder,
  debitCardPlaceholder,
  flights,
  stays,
  cabsRentals,
}

extension ExperimentalDocumentKindPolicy on ExperimentalDocumentKind {
  /// Card image handling is deferred pending its own design and review.
  bool get isDeferredPaymentCard =>
      this == ExperimentalDocumentKind.creditCardPlaceholder ||
      this == ExperimentalDocumentKind.debitCardPlaceholder;

  bool get isPersonalIdentity => switch (this) {
    ExperimentalDocumentKind.passport ||
    ExperimentalDocumentKind.drivingLicence ||
    ExperimentalDocumentKind.taxPan ||
    ExperimentalDocumentKind.aadhaar ||
    ExperimentalDocumentKind.voterId ||
    ExperimentalDocumentKind.workOrEducationId ||
    ExperimentalDocumentKind.visa => true,
    _ => false,
  };
}

final class ExperimentalDocumentDraft {
  ExperimentalDocumentDraft({
    required this.id,
    required this.kind,
    required this.name,
    required Set<String> personIds,
  }) : personIds = Set.unmodifiable(personIds) {
    if (id.trim().isEmpty ||
        id.length > 128 ||
        name.trim().isEmpty ||
        name.length > 256 ||
        personIds.isEmpty ||
        personIds.length > 32 ||
        (kind.isPersonalIdentity && personIds.length != 1) ||
        personIds.any((id) => id.trim().isEmpty || id.length > 128)) {
      throw ArgumentError('Invalid synthetic document draft');
    }
  }

  final String id;
  final ExperimentalDocumentKind kind;
  final String name;

  /// Opaque reference only; it does not create an account or verify identity.
  final Set<String> personIds;

  ExperimentalDocumentDraft forPeople(Set<String> newPersonIds) =>
      ExperimentalDocumentDraft(
        id: id,
        kind: kind,
        name: name,
        personIds: newPersonIds,
      );

  bool get mayPrepareAsset => !kind.isDeferredPaymentCard;
}
