/// Private viewer staging contract. Native privacy, renderer and grant behavior
/// still require platform proof; this is not a share/download authorization.
library;

import 'experimental_stream_decryption.dart';

/// discard must be idempotent and safe to retry for this exact owned staging object.
abstract interface class ExperimentalPrivateDocumentQuarantine
    implements ExperimentalPlaintextQuarantine {
  /// Finalize immutable private output only after complete crypto verification.
  Future<void> seal();

  /// Synchronously deny new reads/rendering; asynchronous discard follows.
  void revoke();
}
