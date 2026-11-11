import 'dart:typed_data';

import 'package:vault_crypto/experimental_document_view.dart';

final class ExperimentalPrivateFrame {
  ExperimentalPrivateFrame(
    this.width,
    this.height,
    this.pages,
    this.page,
    this.rgba,
  );
  final int width, height, pages, page;
  final Uint8List rgba;
  void dispose() => rgba.fillRange(0, rgba.length, 0);
}

/// Shared renderer contract; each platform separately proves privacy, bounded
/// output, revocation and cleanup. Implementing this is not native admission.
abstract interface class ExperimentalPrivateDocumentView
    implements ExperimentalPrivateDocumentQuarantine {
  void Function()? get onRevoked;
  set onRevoked(void Function()? callback);
  Future<ExperimentalPrivateFrame> render({required String kind, int page = 0});
}
