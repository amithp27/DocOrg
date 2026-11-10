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
  custom,
  creditCardPlaceholder,
  debitCardPlaceholder,
}

extension ExperimentalDocumentKindPolicy on ExperimentalDocumentKind {
  /// Card image handling is deferred pending its own design and review.
  bool get isDeferredPaymentCard =>
      this == ExperimentalDocumentKind.creditCardPlaceholder ||
      this == ExperimentalDocumentKind.debitCardPlaceholder;
}

final class ExperimentalDocumentDraft {
  ExperimentalDocumentDraft({
    required this.id,
    required this.kind,
    required this.name,
    required this.personId,
  }) {
    if (id.trim().isEmpty ||
        id.length > 128 ||
        name.trim().isEmpty ||
        name.length > 256 ||
        personId.trim().isEmpty ||
        personId.length > 128) {
      throw ArgumentError('Invalid synthetic document draft');
    }
  }

  final String id;
  final ExperimentalDocumentKind kind;
  final String name;

  /// Opaque reference only; it does not create an account or verify identity.
  final String personId;

  ExperimentalDocumentDraft forPerson(String newPersonId) =>
      ExperimentalDocumentDraft(
        id: id,
        kind: kind,
        name: name,
        personId: newPersonId,
      );

  bool get mayPrepareAsset => !kind.isDeferredPaymentCard;
}
