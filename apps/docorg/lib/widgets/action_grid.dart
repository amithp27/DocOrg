import 'package:flutter/material.dart';

/// A bounded three-column action grid; the surrounding scroll view handles
/// short windows and larger text without shrinking touch targets.
class DocSafeActionGrid extends StatelessWidget {
  const DocSafeActionGrid({
    super.key,
    required this.width,
    required this.children,
  });
  final double width;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final rows = (children.length / 3).ceil();
    final side = (width - 24) / 3;
    return SizedBox(
      width: width,
      height: side * rows + 12 * (rows - 1),
      child: Column(
        children: [
          for (var row = 0; row < rows; row++) ...[
            if (row > 0) const SizedBox(height: 12),
            Row(
              children: [
                for (var col = 0; col < 3; col++) ...[
                  if (col > 0) const SizedBox(width: 12),
                  SizedBox.square(
                    dimension: side,
                    child: row * 3 + col < children.length
                        ? Material(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: children[row * 3 + col],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
