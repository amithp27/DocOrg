import 'package:flutter/widgets.dart';
import 'package:vault_core/experimental_document_draft.dart';

import '../l10n/interface_text.dart';

/// Only built-in classifications are interface text. A custom type is saved
/// user text even when it happens to spell a built-in label or action.
String docSafeDocumentKindLabel(
  BuildContext context,
  ExperimentalDocumentKind kind,
) => interfaceMessage(context, switch (kind) {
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
});

String docSafeDocumentTypeLabel(
  BuildContext context,
  ExperimentalDocumentKind kind,
  String? customName,
) => customName ?? docSafeDocumentKindLabel(context, kind);

/// A localized type remains searchable by its established English label too.
/// Custom names are neither translated nor interpreted as built-in labels.
bool docSafeDocumentTypeMatches(
  BuildContext context,
  ExperimentalDocumentKind kind,
  String? customName,
  String query,
) {
  final term = query.trim().toLowerCase();
  if (customName != null) return customName.toLowerCase().contains(term);
  return kind.displayLabel.toLowerCase().contains(term) ||
      docSafeDocumentKindLabel(context, kind).toLowerCase().contains(term);
}
