import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

/// Shared search interaction for the wallet and folders. Filters stay visible
/// outside the input, with an accessible label and a 48-pixel minimum target.
class DocSafeDocumentSearch extends StatelessWidget {
  const DocSafeDocumentSearch({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.newestFirst,
    required this.onSortChanged,
    this.searchKey,
    this.hint = 'Search documents or family',
    this.enabled = true,
    this.people = const {},
    this.personId,
    this.onPersonChanged,
    this.types = const {},
    this.type,
    this.onTypeChanged,
    this.trailing,
    this.filterAlignment = WrapAlignment.center,
    this.compactFilters = false,
    this.showPersonFilter = true,
    this.sortIconOnly = false,
    this.sortLast = false,
    this.actions = const [],
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final Key? searchKey;
  final String hint;
  final bool enabled,
      newestFirst,
      compactFilters,
      showPersonFilter,
      sortIconOnly,
      sortLast;
  final List<Widget> actions;
  final WrapAlignment filterAlignment;
  final ValueChanged<bool> onSortChanged;
  final Map<String, String> people, types;
  final String? personId, type;
  final ValueChanged<String?>? onPersonChanged, onTypeChanged;
  final Widget? trailing;

  Widget _sortControl(BuildContext context) => _SearchFilter(
    compact: compactFilters,
    tooltip: 'Sort documents',
    iconOnly: sortIconOnly,
    icon: Icons.sort_rounded,
    label: interfaceMessage(
      context,
      newestFirst ? 'Newest first' : 'Oldest first',
    ),
    value: newestFirst ? 'new' : 'old',
    choices: {
      'new': interfaceMessage(context, 'Newest first'),
      'old': interfaceMessage(context, 'Oldest first'),
    },
    onSelected: !enabled ? null : (value) => onSortChanged(value == 'new'),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: searchKey,
        controller: controller,
        enabled: enabled,
        style: Theme.of(context).textTheme.bodyMedium,
        maxLength: 256,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: interfaceMessage(context, hint),
          hintStyle: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          counterText: '',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          filled: true,
          border: const OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: interfaceMessage(context, 'Clear search'),
                    onPressed: !enabled
                        ? null
                        : () {
                            controller.clear();
                            onChanged('');
                          },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      _SearchControls(
        alignment: filterAlignment,
        singleLine: compactFilters,
        children: [
          if (onPersonChanged != null && showPersonFilter)
            _SearchFilter(
              compact: compactFilters,
              tooltip: 'Filter by family member',
              icon: Icons.people_alt_outlined,
              label: people[personId] ?? interfaceMessage(context, 'Everyone'),
              value: personId ?? '',
              choices: {'': interfaceMessage(context, 'Everyone'), ...people},
              active: personId != null,
              onSelected: !enabled
                  ? null
                  : (value) => onPersonChanged!(value.isEmpty ? null : value),
            ),
          if (onTypeChanged != null)
            _SearchFilter(
              compact: compactFilters,
              tooltip: 'Filter document type',
              icon: Icons.description_outlined,
              label: types[type] ?? interfaceMessage(context, 'All types'),
              value: type ?? '',
              choices: {'': interfaceMessage(context, 'All types'), ...types},
              active: type != null,
              onSelected: !enabled
                  ? null
                  : (value) => onTypeChanged!(value.isEmpty ? null : value),
            ),
          if (!sortLast) _sortControl(context),
          if (personId != null || type != null)
            IconButton(
              tooltip: interfaceMessage(context, 'Reset filters'),
              icon: const Icon(Icons.filter_alt_off_outlined, size: 20),
              onPressed: !enabled
                  ? null
                  : () {
                      onPersonChanged?.call(null);
                      onTypeChanged?.call(null);
                    },
            ),
          ...actions,
          ?trailing,
          if (sortLast) _sortControl(context),
        ],
      ),
    ],
  );
}

class _SearchFilter extends StatelessWidget {
  const _SearchFilter({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.value,
    required this.choices,
    required this.onSelected,
    this.active = false,
    this.compact = false,
    this.iconOnly = false,
  });
  final String tooltip, label, value;
  final IconData icon;
  final Map<String, String> choices;
  final ValueChanged<String>? onSelected;
  final bool active, compact, iconOnly;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: interfaceMessage(context, tooltip),
      requestFocus: true,
      enabled: onSelected != null,
      initialValue: value,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final entry in choices.entries)
          CheckedPopupMenuItem(
            value: entry.key,
            checked: entry.key == value,
            child: Text(entry.value),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, maxWidth: 240),
        child: iconOnly
            ? Center(child: Icon(icon, size: 20))
            : compact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 8.5),
                  ),
                ],
              )
            : Chip(
                avatar: Icon(icon, size: 18),
                label: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                backgroundColor: active
                    ? colors.secondaryContainer
                    : colors.surfaceContainerHigh,
                side: BorderSide.none,
                labelStyle: const TextStyle(fontSize: 12),
              ),
      ),
    );
  }
}

class _SearchControls extends StatelessWidget {
  const _SearchControls({
    required this.alignment,
    required this.singleLine,
    required this.children,
  });
  final WrapAlignment alignment;
  final bool singleLine;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => singleLine
      ? Row(children: [for (final child in children) Expanded(child: child)])
      : Wrap(
          alignment: alignment,
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        );
}
