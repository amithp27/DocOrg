/// Synthetic in-memory document classification. No file intake, encryption,
/// persistence, parsing or identity verification is implemented here.
library;

import 'dart:convert';

import 'experimental_document_file_metadata.dart';
import 'experimental_reminder_values.dart';

/// Reviewed intake metadata only; no source path/bytes, account identity or key.
final class ExperimentalDocumentIntakeMetadata {
  ExperimentalDocumentIntakeMetadata({
    required this.kind,
    required Set<String> personIds,
    String? friendlyName,
    String? customTypeName,
    this.reminder,
  }) : customTypeName = customTypeName == null
           ? null
           : experimentalDocumentTypeName(customTypeName),
       personIds = Set.unmodifiable(personIds),
       friendlyName = friendlyName == null || friendlyName.trim().isEmpty
           ? null
           : friendlyName.trim() {
    if (this.customTypeName != null && kind != ExperimentalDocumentKind.custom)
      throw ArgumentError('Custom type requires custom document');
    if (reminder != null && !kind.supportsDocumentReminder)
      throw ArgumentError('Document kind has no expiry or renewal reminder');
    final name = this.friendlyName;
    if (name != null &&
        (name.runes.length > 120 ||
            utf8.encode(name).length > 480 ||
            utf8.decode(utf8.encode(name), allowMalformed: false) != name ||
            name.runes.any((r) => r < 32 || r == 127)))
      throw ArgumentError('Document name bounds');
    final policy = ExperimentalDocumentDraft(
      id: 'pending',
      kind: kind,
      name: name ?? 'pending',
      personIds: this.personIds,
    );
    if (!policy.mayPrepareAsset)
      throw StateError('Payment-card images are deferred');
  }
  final ExperimentalDocumentKind kind;
  final Set<String> personIds;
  final String? friendlyName, customTypeName;
  final DocumentReminderDraft? reminder;
}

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
  bool get supportsDocumentReminder => const {
    ExperimentalDocumentKind.passport,
    ExperimentalDocumentKind.drivingLicence,
    ExperimentalDocumentKind.visa,
    ExperimentalDocumentKind.insurance,
    ExperimentalDocumentKind.workOrEducationId,
    ExperimentalDocumentKind.vehicleRegistration,
    ExperimentalDocumentKind.flights,
    ExperimentalDocumentKind.stays,
    ExperimentalDocumentKind.cabsRentals,
    ExperimentalDocumentKind.travelDocument,
    ExperimentalDocumentKind.property,
    ExperimentalDocumentKind.custom,
  }.contains(this);
  bool get usesRenewalReminder =>
      this == ExperimentalDocumentKind.insurance ||
      this == ExperimentalDocumentKind.vehicleRegistration;

  String get displayLabel => switch (this) {
    ExperimentalDocumentKind.passport => 'Passport',
    ExperimentalDocumentKind.drivingLicence => 'Driving licence',
    ExperimentalDocumentKind.taxPan => 'PAN',
    ExperimentalDocumentKind.aadhaar => 'Aadhar',
    ExperimentalDocumentKind.voterId => 'Voter ID',
    ExperimentalDocumentKind.workOrEducationId => 'Work / education ID',
    ExperimentalDocumentKind.insurance => 'Insurance',
    ExperimentalDocumentKind.property => 'Property',
    ExperimentalDocumentKind.vehicleRegistration => 'Vehicle RC',
    ExperimentalDocumentKind.visa => 'VISA',
    ExperimentalDocumentKind.travelDocument => 'Travel tickets',
    ExperimentalDocumentKind.custom => 'Custom document',
    ExperimentalDocumentKind.creditCardPlaceholder => 'Credit card',
    ExperimentalDocumentKind.debitCardPlaceholder => 'Debit card',
    ExperimentalDocumentKind.flights => 'Flights',
    ExperimentalDocumentKind.stays => 'Stays',
    ExperimentalDocumentKind.cabsRentals => 'Cabs/Rentals',
  };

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
