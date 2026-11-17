import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

/// Expansion is transient UI state; opening it never writes private metadata.
class DocSafePreferencesSection extends StatelessWidget {
  const DocSafePreferencesSection({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const PageStorageKey('docsafe-preferences'),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 20),
    maintainState: true,
    shape: const Border(),
    collapsedShape: const Border(),
    leading: const Icon(Icons.tune_rounded),
    title: const DocSafeText(
      'Preferences',
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    children: children,
  );
}
