// Explicit development entry point. Never use real documents in UI review.
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'dev/ui_review_host.dart';
import 'main.dart' show DocSafeApp;

void main() {
  if (!kDebugMode) throw StateError('UI review requires a debug build');
  runApp(
    const DocSafeApp(
      reviewNotice: 'UI REVIEW · Fictional data · File/account actions are simulated · Resets on refresh',
      home: UiReviewHost(),
    ),
  );
}
