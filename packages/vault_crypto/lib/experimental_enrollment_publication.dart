/// Preallocated metadata-only owner at a fully verified fresh destination.
/// No root/content key or store capability is transferred to this hook.
library;

import 'dart:typed_data';

abstract interface class ExperimentalBeforeEnrollmentPublication {
  /// Exact COPIES of the authenticated enrollment and verified committed head.
  Future<void> beforePublication(Uint8List enrollment, Uint8List verifiedHead);

  /// Synchronous stop; do not cancel/close global Root or store domains here.
  void revoke();

  /// ACK joins this owner's metadata/native callbacks AND actual local bodies.
  /// Failure retains the owner and blocks later Root/store cancellation/release.
  Future<void> close();
}
