import 'package:flutter/material.dart';
import 'package:vault_core/experimental_document_draft.dart';

IconData docSafeDocumentIcon(ExperimentalDocumentKind kind) => switch (kind) {
  ExperimentalDocumentKind.taxPan => Icons.badge_outlined,
  ExperimentalDocumentKind.aadhaar => Icons.fingerprint_rounded,
  ExperimentalDocumentKind.drivingLicence => Icons.directions_car_outlined,
  ExperimentalDocumentKind.passport => Icons.public_rounded,
  _ => Icons.description_outlined,
};
