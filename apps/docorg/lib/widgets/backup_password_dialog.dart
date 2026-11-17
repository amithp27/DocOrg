import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';

import '../l10n/interface_text.dart';

/// Owned input for a single operation. Callers clear it on every exit path;
/// never persist this object, the plaintext password or a password verifier.
final class DocSafeBackupPasswordInput {
  DocSafeBackupPasswordInput(this.password, this.hint);
  final Uint8List password;
  final String hint;
  void dispose() => password.fillRange(0, password.length, 0);
}

Future<DocSafeBackupPasswordInput?> showBackupPasswordDialog(
  BuildContext context, {
  required bool creating,
  String publicHint = '',
}) => DocSafeBackupPasswordPrompt().show(
  context,
  creating: creating,
  publicHint: publicHint,
);

/// Exact dialog ownership lets workflow cancellation close its own prompt and
/// never accidentally pop the page underneath it.
final class DocSafeBackupPasswordPrompt {
  DialogRoute<DocSafeBackupPasswordInput>? _route;
  Future<DocSafeBackupPasswordInput?>? _pending;
  bool _cancelled = false;

  Future<DocSafeBackupPasswordInput?> show(
    BuildContext context, {
    required bool creating,
    String publicHint = '',
    String? errorMessage,
  }) async {
    if (_cancelled || _route != null) {
      throw StateError('Password prompt unavailable');
    }
    final route = _route = DialogRoute<DocSafeBackupPasswordInput>(
      context: context,
      builder: (_) => _PasswordDialog(
        creating: creating,
        publicHint: publicHint,
        errorMessage: errorMessage,
      ),
    );
    try {
      final value = await (_pending = Navigator.of(
        context,
        rootNavigator: true,
      ).push(route));
      if (_cancelled) {
        value?.dispose();
        return null;
      }
      return value;
    } finally {
      if (identical(_route, route)) {
        _route = null;
        _pending = null;
      }
    }
  }

  Future<void> cancel() async {
    _cancelled = true;
    final route = _route, pending = _pending;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    final value = await pending;
    if (_cancelled) value?.dispose();
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.creating,
    required this.publicHint,
    this.errorMessage,
  });
  final bool creating;
  final String publicHint;
  final String? errorMessage;
  @override
  State<_PasswordDialog> createState() => _PasswordState();
}

class _PasswordState extends State<_PasswordDialog> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final hint = TextEditingController();
  final form = GlobalKey<FormState>();
  bool visible = false;

  @override
  void dispose() {
    for (final field in [password, confirmation, hint]) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  String? validatePassword(String? text) {
    if (!widget.creating && (text == null || text.isEmpty)) {
      return interfaceMessage(context, 'Enter your backup password.');
    }
    Uint8List? bytes;
    try {
      bytes = widget.creating
          ? ExperimentalPasswordBackupHeader.passwordBytes(text ?? '')
          : ExperimentalPasswordBackupHeader.passwordBytesForRestore(
              text ?? '',
            );
      return null;
    } catch (_) {
      return interfaceMessage(
        context,
        'Use at least 15 characters. Shorten very long passwords.',
      );
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
    }
  }

  void submit() {
    if (!(form.currentState?.validate() ?? false)) return;
    // Frozen NFC combines canonical equivalents across keyboards. Preserve
    // case/spaces; never retain the password beyond this one operation.
    final bytes = widget.creating
        ? ExperimentalPasswordBackupHeader.passwordBytes(password.text)
        : ExperimentalPasswordBackupHeader.passwordBytesForRestore(
            password.text,
          );
    Navigator.pop(
      context,
      DocSafeBackupPasswordInput(
        bytes,
        widget.creating ? hint.text : widget.publicHint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DocSafeText(
      widget.creating ? 'Protect your backup' : 'Open your backup',
    ),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.errorMessage != null) ...[
                DocSafeText(
                  widget.errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 16),
              ],
              if (!widget.creating && widget.publicHint.isNotEmpty) ...[
                const DocSafeText('Password hint from this backup'),
                const SizedBox(height: 8),
                Text(
                  widget.publicHint,
                  key: const ValueKey('backup-public-hint'),
                ),
                const SizedBox(height: 20),
              ],
              TextFormField(
                key: const ValueKey('backup-password'),
                controller: password,
                obscureText: !visible,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                enableSuggestions: false,
                maxLength: 1024,
                validator: validatePassword,
                decoration: InputDecoration(
                  labelText: interfaceMessage(context, 'Backup password'),
                  counterText: '',
                  suffixIcon: IconButton(
                    tooltip: interfaceMessage(
                      context,
                      visible ? 'Hide password' : 'Show password',
                    ),
                    onPressed: () => setState(() => visible = !visible),
                    icon: Icon(
                      visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
              ),
              if (widget.creating) ...[
                const SizedBox(height: 16),
                const DocSafeText(
                  'Existing backups keep their original password.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('backup-password-confirm'),
                  controller: confirmation,
                  obscureText: !visible,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  enableSuggestions: false,
                  maxLength: 1024,
                  decoration: InputDecoration(
                    counterText: '',
                    labelText: interfaceMessage(
                      context,
                      'Confirm backup password',
                    ),
                  ),
                  validator: (text) =>
                      ExperimentalPasswordBackupHeader.passwordsMatch(
                        text ?? '',
                        password.text,
                      )
                      ? null
                      : interfaceMessage(context, 'Passwords do not match.'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('backup-password-hint'),
                  controller: hint,
                  maxLength: 240,
                  decoration: InputDecoration(
                    counterText: '',
                    labelText: interfaceMessage(
                      context,
                      'Password hint (optional)',
                    ),
                  ),
                  validator: (text) {
                    final value = text ?? '';
                    try {
                      ExperimentalPasswordBackupHeader.validateHint(value);
                    } catch (_) {
                      return interfaceMessage(
                        context,
                        'Shorten your password hint.',
                      );
                    }
                    if (ExperimentalPasswordBackupHeader.hintRevealsPassword(
                      value,
                      password.text,
                    )) {
                      return interfaceMessage(
                        context,
                        'The hint must not contain your password.',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                const DocSafeText(
                  'Anyone with the backup can read its hint. Avoid sensitive information.',
                ),
              ],
              const SizedBox(height: 16),
              const DocSafeText(
                'Keep your backup password safe. DocSafe cannot reset it.',
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const DocSafeText('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const DocSafeText('Continue')),
    ],
  );
}
