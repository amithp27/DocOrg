import 'package:vault_crypto/experimental_user_original_download.dart';

/// Explicitly injected admitted target services. Normal/generated launchers do
/// not supply these yet. No path, plaintext cache or provider fallback.
final class ExperimentalOriginalDownloadServices {
  const ExperimentalOriginalDownloadServices({
    required this.chooseTarget,
    required this.cancelSelection,
    required this.waitForForeground,
  });
  final ExperimentalOriginalTargetChooser chooseTarget;
  final Future<void> Function() cancelSelection, waitForForeground;
}
