import 'package:flutter/services.dart';

import 'experimental_android_original_target.dart';
import 'original_download_services.dart';

typedef ExperimentalOriginalDownloadScope = ({
  String enrollment,
  Uint8List store,
});

/// Concrete Android composition. This is not native/provider admission.
final class ExperimentalAndroidOriginalDownloadServices {
  // Independently enforced by the native bridge. Change only after admission.
  static const realDownloadAdmitted = false;

  static ExperimentalOriginalDownloadServices create({
    required ExperimentalOriginalDownloadScope? Function() scope,
    required Future<void> Function() waitForForeground,
    MethodChannel channel = const MethodChannel(
      ExperimentalAndroidOriginalTarget.channelName,
    ),
  }) {
    ExperimentalAndroidOriginalTarget? owner;
    var selecting = false;
    return ExperimentalOriginalDownloadServices(
      chooseTarget: (hint, registerOwner) async {
        if (selecting || (owner != null && !owner!.isReleased)) {
          throw StateError('Original Download cleanup required');
        }
        final binding = scope();
        if (binding == null) throw StateError('Original wallet unavailable');
        final store = Uint8List.fromList(binding.store);
        bool current() {
          final now = scope();
          if (now == null ||
              now.enrollment != binding.enrollment ||
              now.store.length != store.length) {
            return false;
          }
          for (var i = 0; i < store.length; i++) {
            if (now.store[i] != store[i]) return false;
          }
          return true;
        }

        selecting = true;
        try {
          return await ExperimentalAndroidOriginalTarget.select(
            enrollment: binding.enrollment,
            storeId: store,
            hint: hint,
            isCurrent: current,
            registerOwner: (value) {
              // Retain the exact owner even if caller registration throws.
              owner = value;
              registerOwner(value);
            },
            channel: channel,
          );
        } finally {
          selecting = false;
        }
      },
      cancelSelection: () async {
        // Capture before awaiting: an old cancellation cannot switch owners.
        final selected = owner;
        if (selected != null && !selected.isReleased) {
          await selected.interrupt();
        }
      },
      waitForForeground: waitForForeground,
    );
  }
}
