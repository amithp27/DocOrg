import 'package:flutter/material.dart';
import 'package:vault_core/experimental_language_options.dart';

import '../l10n/interface_text.dart';

Future<String?> showDocSafeLanguagePicker(
  BuildContext context, {
  required String selectedCode,
  required Set<String> availableCodes,
}) => showDialog<String>(
  context: context,
  builder: (_) => DocSafeLanguagePicker(
    selectedCode: selectedCode,
    availableCodes: availableCodes,
  ),
);

/// Explicitly available catalogs only; do not offer a pretend translated UI.
class DocSafeLanguagePicker extends StatefulWidget {
  DocSafeLanguagePicker({
    super.key,
    required this.selectedCode,
    required Set<String> availableCodes,
  }) : availableCodes = Set.unmodifiable(availableCodes);
  final String selectedCode;
  final Set<String> availableCodes;

  @override
  State<DocSafeLanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<DocSafeLanguagePicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final choices = ExperimentalLanguage.values
        .where((language) => language.matchesSearch(query))
        .toList();
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
      insetPadding: const EdgeInsets.all(20),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: DocSafeText(
                    'Language',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: interfaceMessage(context, 'Cancel'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('languageSearch'),
              autofocus: false,
              maxLength: 80,
              decoration: const InputDecoration(
                label: DocSafeText('Search languages'),
                prefixIcon: Icon(Icons.search_rounded),
                counterText: '',
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            const SizedBox(height: 8),
            if (choices.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: DocSafeText('No languages found'),
              ),
            RadioGroup<String>(
              groupValue: widget.selectedCode,
              onChanged: (code) {
                if (code != null && widget.availableCodes.contains(code)) {
                  Navigator.pop(context, code);
                }
              },
              child: Column(
                children: [
                  for (final language in choices)
                    RadioListTile<String>(
                      key: ValueKey('language-${language.code}'),
                      value: language.code,
                      enabled: widget.availableCodes.contains(language.code),
                      contentPadding: EdgeInsets.zero,
                      title: Directionality(
                        textDirection: language.isRightToLeft
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: Text(language.nativeName),
                      ),
                      subtitle: language.nativeName == language.englishName
                          ? null
                          : Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(language.englishName),
                            ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
