import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

import '../main.dart' show DocSafeIconAction, accent, ink;

/// One reachable creation action. Backend authorization stays with its owner.
class DocSafeWalletAddButton extends StatelessWidget {
  const DocSafeWalletAddButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 64,
    child: FloatingActionButton(
      heroTag: 'wallet-add',
      tooltip: interfaceMessage(context, 'Add to wallet'),
      backgroundColor: accent,
      foregroundColor: ink,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onPressed: onPressed,
      child: const ExcludeSemantics(
        child: SizedBox.square(
          dimension: 26,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _PlusStroke(width: 26, height: 4),
              _PlusStroke(width: 4, height: 26),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PlusStroke extends StatelessWidget {
  const _PlusStroke({required this.width, required this.height});
  final double width, height;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: ink,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// A dismissible route keeps Android Back and accessibility focus predictable.
class DocSafeWalletCreateMenu extends StatelessWidget {
  const DocSafeWalletCreateMenu({
    super.key,
    required this.onDocument,
    required this.onTrip,
    required this.documentTooltip,
  });
  final VoidCallback? onDocument, onTrip;
  final String documentTooltip;

  @override
  Widget build(BuildContext context) => Dialog(
    alignment: Alignment.bottomRight,
    insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
    constraints: const BoxConstraints(maxWidth: 280),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          _Choice(
            icon: Icons.description_outlined,
            label: 'Document',
            tooltip: documentTooltip,
            onPressed: onDocument,
          ),
          _Choice(
            icon: Icons.flight_takeoff_rounded,
            label: 'Trip',
            tooltip: 'Create trip',
            onPressed: onTrip,
          ),
        ],
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onPressed,
  });
  final IconData icon;
  final String label, tooltip;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 88, minHeight: 88),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: DocSafeIconAction(
          icon: icon,
          label: label,
          tooltip: tooltip,
          onPressed: onPressed,
        ),
      ),
    ),
  );
}
