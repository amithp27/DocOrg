import 'package:vault_crypto/experimental_user_original_download.dart';

/// Explicitly injected target services. Android composition is default-off
/// pending native admission. No path, plaintext cache or provider fallback.
final class ExperimentalOriginalDownloadServices {
  const ExperimentalOriginalDownloadServices({
    required this.chooseTarget,
    required this.cancelSelection,
    required this.waitForForeground,
    this.publish,
  });
  final ExperimentalOriginalTargetChooser chooseTarget;
  final Future<void> Function()? publish;
  final Future<void> Function() cancelSelection, waitForForeground;
}
