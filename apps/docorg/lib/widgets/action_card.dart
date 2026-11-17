import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

/// A whole-card target with the same icon/caption language as other actions.
class DocSafeActionCard extends StatelessWidget {
  const DocSafeActionCard({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onPressed,
    this.extent,
    this.labelFontSize = 10.5,
  });
  final double? extent;
  final double labelFontSize;
  final IconData icon;
  final String label, tooltip;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final side =
        extent ??
        (MediaQuery.textScalerOf(context).scale(11) > 16.5 ? 128.0 : 100.0);
    final small = side < 96;
    final foreground = onPressed == null
        ? Theme.of(context).disabledColor
        : colors.primary;
    return Tooltip(
      message: interfaceMessage(context, tooltip),
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: interfaceMessage(context, tooltip),
        onTap: onPressed,
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: side,
            child: Material(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                onTap: onPressed,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: EdgeInsets.all(small ? 8 : 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: small ? 28 : 36, color: foreground),
                      SizedBox(height: small ? 8 : 10),
                      Flexible(
                        child: DocSafeText(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: labelFontSize,
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
