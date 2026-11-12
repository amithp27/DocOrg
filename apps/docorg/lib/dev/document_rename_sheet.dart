import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../main.dart' show DocSafeIconAction;

class ExperimentalDocumentRenameSheet extends StatefulWidget {
  const ExperimentalDocumentRenameSheet({
    super.key,
    required this.wallet,
    required this.revision,
    required this.action,
    required this.initialName,
  });
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalWalletAction action;
  final String initialName;
  @override
  State<ExperimentalDocumentRenameSheet> createState() => _RenameState();
}

class _RenameState extends State<ExperimentalDocumentRenameSheet> {
  late final name = TextEditingController(text: widget.initialName);
  String? error;
  bool submitted = false;
  bool get current => widget.wallet.isCurrentAction(widget.action);
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!current) {
      name.clear();
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    name.dispose();
    super.dispose();
  }

  void save() {
    if (!current || submitted) {
      return;
    }
    if (name.text.trim().isEmpty || name.text.trim().runes.length > 120) {
      setState(() => error = 'Enter a name, up to 120 characters.');
      return;
    }
    submitted = true;
    Navigator.pop(context, name.text.trim());
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            current ? 'Edit document name' : 'Wallet locked',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (current) ...[
            const SizedBox(height: 20),
            TextField(
              key: const ValueKey('editDocumentName'),
              controller: name,
              maxLength: 120,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Document name',
                errorText: error,
              ),
              onSubmitted: (_) => save(),
            ),
            const SizedBox(height: 16),
            DocSafeIconAction(
              icon: Icons.check_rounded,
              label: 'Save',
              tooltip: 'Save document name',
              onPressed: save,
            ),
          ],
        ],
      ),
    ),
  );
}
