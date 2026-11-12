// Encrypted profile UI over the generated wallet. Provider adapters must be
// configured and authenticated externally; no sample/fabricated login fallback.
import 'dart:math';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:vault_core/experimental_account_session.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../main.dart' show DocSafeIconAction, muted;
import 'recovery_page.dart';
import 'profile_photos.dart';
import '../widgets/action_card.dart';

class ExperimentalEnrolledAccountPage extends StatefulWidget {
  const ExperimentalEnrolledAccountPage({
    super.key,
    required this.wallet,
    required this.revision,
    required this.account,
    this.adapters = const {},
    this.recoveryServices,
    this.authenticationOwnsFocus,
    this.uploadPhoto,
    this.workflowLocking = false,
    this.initialSetup = false,
  });
  final bool workflowLocking;
  final bool initialSetup;
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalAccountSession account;
  final Map<ExperimentalAccountProvider, ExperimentalAccountAdapter> adapters;
  final ExperimentalRecoveryServices? recoveryServices;
  final bool Function()? authenticationOwnsFocus;
  final Future<void> Function(String personId)? uploadPhoto;
  @override
  State<ExperimentalEnrolledAccountPage> createState() => _AccountState();
}

class _AccountState extends State<ExperimentalEnrolledAccountPage> {
  final official = TextEditingController();
  ExperimentalWalletAction? scope;
  ExperimentalPrivateHousehold? household;
  Uint8List? reviewedHead;
  bool dirty = false, pending = false;
  String? error;
  bool get current => scope != null && widget.wallet.isCurrentAction(scope!);
  Future<void> openRecovery() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ExperimentalRecoveryPage(
        wallet: widget.wallet,
        workflowLocking: widget.workflowLocking,
        revision: widget.revision,
        services: widget.recoveryServices,
        authenticationOwnsFocus: widget.authenticationOwnsFocus,
      ),
    ),
  );
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
    widget.account.addListener(accountChanged);
    final managed = widget.adapters.values
        .whereType<ExperimentalManagedAccountAdapter>()
        .toList();

    if (!widget.account.canAccessProfile &&
        !widget.account.needsProviderSignOut &&
        !widget.account.isPending &&
        managed.isEmpty) {
      widget.account.skipLogin();
    }
    if (widget.account.canAccessProfile) _load();
    if (!widget.account.canAccessProfile &&
        !widget.account.needsProviderSignOut &&
        managed.length == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(restore(managed.single));
      });
    }
  }

  void _load() {
    if (!widget.account.canAccessProfile ||
        widget.wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    scope = widget.wallet.beginAction();
    reviewedHead = widget.wallet.reviewedListing!.head;
    household =
        widget.wallet.reviewedListing!.household ??
        ExperimentalPrivateHousehold(profile: ExperimentalPrivateProfile());
    final profile = household!.profile;
    official.text = profile.officialName ?? profile.preferredName ?? '';
    dirty = false;
    error = null;
  }

  void changed() {
    if (!mounted) return;
    if (!current) {
      official.clear();
      household = null;
      reviewedHead = null;
      dirty = false;
      if (widget.initialSetup) _load();
    }
    setState(() {});
  }

  void accountChanged() {
    if (!mounted) return;
    if (!widget.account.canAccessProfile) {
      final hadPrivateScope = scope != null || household != null;
      scope = null;
      official.clear();
      household = null;
      reviewedHead = null;
      dirty = false;
      if (hadPrivateScope) {
        /* Provider logout does not relock the biometric session. */
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    widget.account.removeListener(accountChanged);
    // Leaving this route revokes its pending consent. A late SDK result may
    // not grant account access after Back, even though SDK I/O must still join.
    if (widget.account.isPending) widget.account.clearLocalSession();
    official.dispose();
    super.dispose();
  }

  Future<void> signIn(ExperimentalAccountAdapter adapter) async {
    setState(() {
      pending = true;
      error = null;
    });
    try {
      final outcome = await widget.account.signIn(adapter);
      if (mounted) {
        if (outcome == ExperimentalSignInOutcome.signedIn) {
          _load();
        } else if (outcome == ExperimentalSignInOutcome.cancelled) {
          error = 'Sign-in cancelled. Try again or skip login.';
        }
      }
    } catch (_) {
      if (mounted) error = 'Sign-in could not be completed. Try again.';
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  void skipLogin() {
    if (pending ||
        widget.account.isPending ||
        widget.account.needsProviderSignOut) {
      return;
    }
    widget.account.skipLogin();
    _load();
    setState(() => error = null);
  }

  Future<void> restore(ExperimentalManagedAccountAdapter adapter) async {
    if (widget.account.isPending || widget.account.canAccessProfile) return;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await widget.account.restore(adapter);
      if (mounted) _load();
    } catch (_) {
      if (mounted) {
        error = 'Session could not be restored. Try signing in again.';
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> signOut() async {
    if (pending || widget.account.isPending) return;
    if (dirty && current) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard unsaved changes and sign out?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await widget.account.signOut();
    } catch (_) {
      if (mounted) {
        error = 'Local profile locked. Provider sign-out needs another try.';
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> unlock() async {
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await widget.wallet.unlock();
      if (mounted) _load();
    } catch (_) {
      if (mounted) error = 'Wallet is still locked.';
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> persist(ExperimentalPrivateHousehold next) async {
    final action = scope, head = reviewedHead;
    if (action == null || head == null || !current || pending) return;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await widget.wallet.updateHousehold(
        household: next,
        reviewedHead: head,
        action: action,
      );
      if (mounted && current) _load();
    } catch (_) {
      if (mounted) {
        error =
            'Changes were not confirmed. Reopen the profile before retrying.';
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> photo(String id) async {
    if (pending || dirty || !current || widget.uploadPhoto == null) return;
    setState(() => pending = true);
    try {
      await widget.uploadPhoto!(id);
      if (mounted) _load();
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> save() async {
    try {
      if (official.text.trim().isEmpty) {
        setState(() => error = 'Enter your full name.');
        return;
      }
      final profile = ExperimentalPrivateProfile(
        preferredName: household!.profile.preferredName,
        officialName: official.text,
        birthDate: household!.profile.birthDate,
        address: household!.profile.address,
        languageTag: household!.profile.languageTag,
      );
      await persist(household!.withProfile(profile));
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Enter your full name, up to 120 characters.');
      }
    }
  }

  Future<void> member([ExperimentalFamilyMember? existing]) async {
    if (dirty || !current || pending) return;
    final action = scope!, before = household!;
    final value =
        await showModalBottomSheet<({String name, String? relationship})>(
          context: context,
          isScrollControlled: true,
          builder: (context) => _FamilySheet(
            revision: widget.revision,
            wallet: widget.wallet,
            scope: action,
            existing: existing,
          ),
        );
    if (!mounted ||
        value == null ||
        !widget.wallet.isCurrentAction(action) ||
        !current ||
        !identical(before, household)) {
      return;
    }
    try {
      String id;
      if (existing != null) {
        id = existing.id;
      } else {
        final random = Random.secure();
        var attempts = 0;
        do {
          id = List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
          if (++attempts > 8) {
            throw StateError('Cannot allocate family identity');
          }
        } while (before.personIds.contains(id));
      }
      final person = ExperimentalFamilyMember(
        id: id,
        name: value.name,
        relationship: value.relationship,
      );
      await persist(
        existing == null ? before.add(person) : before.rename(person),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Family member could not be saved. Existing documents are unchanged.',
        );
      }
    }
  }

  Future<void> remove(ExperimentalFamilyMember person) async {
    if (dirty || !current || pending) return;
    final action = scope!,
        before = household!,
        documents = widget.wallet.reviewedListing!.documents;
    if (documents.any((doc) => doc.personIds.contains(person.id)) ||
        (widget.wallet.reviewedListing?.trips?.trips.any(
              (trip) => trip.travelerIds.contains(person.id),
            ) ??
            false)) {
      setState(
        () => error = 'This member has linked documents or trips. Reassign them before removing the member.',
      );
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, child) => widget.wallet.isCurrentAction(action)
            ? AlertDialog(
                title: const Text('Remove family member?'),
                content: Text(person.name),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Remove'),
                  ),
                ],
              )
            : const AlertDialog(content: Text('Wallet locked')),
      ),
    );
    if (!mounted ||
        approved != true ||
        !widget.wallet.isCurrentAction(action) ||
        !current ||
        !identical(before, household)) {
      return;
    }
    await persist(
      before.remove(
        person.id,
        documentPeople: documents.map((doc) => doc.personIds),
      ),
    );
  }

  Widget field(
    TextEditingController controller,
    String label, {
    int lines = 1,
    int max = 120,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      key: ValueKey(label),
      controller: controller,
      enabled: !pending,
      maxLength: max,
      maxLines: lines,
      decoration: InputDecoration(labelText: label, counterText: ''),
      onChanged: (_) => setState(() => dirty = true),
    ),
  );
  Future<void> confirmLeave() async {
    if (!dirty || !current) return;
    final action = scope!;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, child) => widget.wallet.isCurrentAction(action)
            ? AlertDialog(
                title: const Text('Discard unsaved changes?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Keep editing'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Discard'),
                  ),
                ],
              )
            : const AlertDialog(content: Text('Wallet locked')),
      ),
    );
    if (!mounted || discard != true || !widget.wallet.isCurrentAction(action)) {
      return;
    }
    setState(() => dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = widget.account.canAccessProfile;
    return PopScope(
      canPop: !dirty || !current,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) await confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.initialSetup,
          title: Text(signedIn ? 'Profile' : 'User'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Text(error!, style: const TextStyle(color: muted)),
                    ),
                  if (!signedIn) ...[
                    Text(
                      'Your wallet, your choice',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Use an account or continue on this device. Your documents stay local.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final provider
                            in ExperimentalAccountProvider.values)
                          DocSafeActionCard(
                            icon: provider == ExperimentalAccountProvider.google
                                ? Icons.g_mobiledata_rounded
                                : Icons.apple,
                            label:
                                provider == ExperimentalAccountProvider.google
                                ? 'Google'
                                : 'Apple',
                            tooltip:
                                provider == ExperimentalAccountProvider.google
                                ? 'Continue with Google'
                                : 'Continue with Apple',
                            onPressed:
                                pending ||
                                    widget.account.isPending ||
                                    widget.account.needsProviderSignOut ||
                                    widget.adapters[provider] == null
                                ? null
                                : () => signIn(widget.adapters[provider]!),
                          ),
                        DocSafeActionCard(
                          icon: Icons.settings_backup_restore_rounded,
                          label: 'Recovery',
                          tooltip: 'Backup & recovery',
                          onPressed: pending || widget.account.isPending
                              ? null
                              : openRecovery,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (widget.adapters.isEmpty)
                      const Text(
                        'Account sign-in is awaiting provider configuration.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted),
                      ),
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton.icon(
                        key: const ValueKey('skipLogin'),
                        onPressed:
                            pending ||
                                widget.account.isPending ||
                                widget.account.needsProviderSignOut
                            ? null
                            : skipLogin,
                        icon: const Icon(Icons.phone_android_outlined),
                        label: const Text('Skip login'),
                      ),
                    ),
                  ] else if (!current || household == null) ...[
                    const Text(
                      'Unlock your wallet to open your private profile.',
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: DocSafeIconAction(
                        icon: Icons.lock_open_rounded,
                        label: 'Unlock',
                        tooltip: 'Unlock private profile',
                        onPressed: pending ? null : unlock,
                      ),
                    ),
                  ] else ...[
                    if (widget.account.isLocalOnly) ...[
                      const Row(
                        children: [
                          Icon(
                            Icons.phone_android_outlined,
                            size: 18,
                            color: muted,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Local account · stored on this device',
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
                    Center(
                      child: DocSafePerson(
                        wallet: widget.wallet,
                        personId: 'self',
                        name: official.text.isEmpty
                            ? 'Your photo'
                            : official.text,
                        size: 64,
                        onTap: pending || dirty || widget.uploadPhoto == null
                            ? null
                            : () => photo('self'),
                      ),
                    ),
                    Center(
                      child: TextButton.icon(
                        onPressed:
                            pending || dirty || widget.uploadPhoto == null
                            ? null
                            : () => photo('self'),
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: const Text(
                          'Add photo',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    field(official, 'Full name'),
                    Center(
                      child: DocSafeIconAction(
                        icon: Icons.save_outlined,
                        label: 'Save',
                        tooltip: 'Save encrypted profile',
                        onPressed: pending || !dirty ? null : save,
                      ),
                    ),
                    if (household!.profile.officialName?.isNotEmpty != true &&
                        household!.profile.preferredName?.isNotEmpty != true)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Save your name to add family members.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ),
                    if (household!.profile.officialName?.isNotEmpty == true ||
                        household!.profile.preferredName?.isNotEmpty ==
                            true) ...[
                      const SizedBox(height: 32),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Family',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DocSafeIconAction(
                            icon: Icons.person_add_alt_1_outlined,
                            label: 'Member',
                            tooltip: 'Add family member',
                            onPressed: pending || dirty ? null : () => member(),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Add the people whose documents you keep. Choose their name when saving a document or grouping files in a trip or folder.',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      if (dirty)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Save profile changes before editing family.',
                            style: TextStyle(color: muted),
                          ),
                        ),
                      if (household!.members.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Add family to link their documents.',
                            style: TextStyle(color: muted),
                          ),
                        ),
                      for (final person in household!.members)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              DocSafePerson(
                                wallet: widget.wallet,
                                personId: person.id,
                                name: person.name,
                                onTap:
                                    pending ||
                                        dirty ||
                                        widget.uploadPhoto == null
                                    ? null
                                    : () => photo(person.id),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: person.relationship == null
                                    ? const SizedBox.shrink()
                                    : Text(
                                        person.relationship!,
                                        style: const TextStyle(color: muted),
                                      ),
                              ),
                              const SizedBox(width: 8),
                              DocSafeIconAction(
                                compact: true,
                                icon: Icons.edit_outlined,
                                label: 'Edit',
                                tooltip: 'Edit family member',
                                onPressed: pending || dirty
                                    ? null
                                    : () => member(person),
                              ),
                              DocSafeIconAction(
                                compact: true,
                                icon: Icons.person_remove_outlined,
                                label: 'Remove',
                                tooltip: 'Remove family member',
                                onPressed: pending || dirty
                                    ? null
                                    : () => remove(person),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                    const Text(
                      'Preferences',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'English · translations in progress',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 20),
                    const SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Save to cloud'),
                      value: false,
                      onChanged: null,
                    ),
                  ],
                  if (signedIn)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: DocSafeIconAction(
                        icon: Icons.settings_backup_restore_rounded,
                        label: 'Recovery',
                        tooltip: 'Backup & recovery',
                        onPressed: pending || widget.account.isPending
                            ? null
                            : () => Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ExperimentalRecoveryPage(
                                    wallet: widget.wallet,
                                    workflowLocking: widget.workflowLocking,
                                    revision: widget.revision,
                                    services: widget.recoveryServices,
                                    authenticationOwnsFocus:
                                        widget.authenticationOwnsFocus,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (signedIn || widget.account.needsProviderSignOut) ...[
                    const SizedBox(height: 24),
                    Center(
                      child: DocSafeIconAction(
                        icon: widget.account.isLocalOnly
                            ? Icons.login_rounded
                            : Icons.logout_rounded,
                        label: widget.account.needsProviderSignOut
                            ? 'Retry'
                            : widget.account.isLocalOnly
                            ? 'Sign in'
                            : 'Logout',
                        tooltip: widget.account.isLocalOnly
                            ? 'Open sign-in options'
                            : 'Sign out of account',
                        onPressed: pending || widget.account.isPending
                            ? null
                            : signOut,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FamilySheet extends StatefulWidget {
  const _FamilySheet({
    required this.revision,
    required this.wallet,
    required this.scope,
    this.existing,
  });
  final ValueNotifier<int> revision;
  final ExperimentalWalletController wallet;
  final ExperimentalWalletAction scope;
  final ExperimentalFamilyMember? existing;
  @override
  State<_FamilySheet> createState() => _FamilySheetState();
}

class _FamilySheetState extends State<_FamilySheet> {
  late final name = TextEditingController(text: widget.existing?.name),
      relationship = TextEditingController(text: widget.existing?.relationship);
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!widget.wallet.isCurrentAction(widget.scope)) {
      name.clear();
      relationship.clear();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    name.dispose();
    relationship.dispose();
    super.dispose();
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
      child: !widget.wallet.isCurrentAction(widget.scope)
          ? const Text('Wallet locked')
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  maxLength: 120,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: relationship,
                  maxLength: 64,
                  decoration: const InputDecoration(
                    labelText: 'Relationship (optional)',
                  ),
                ),
                const SizedBox(height: 24),
                DocSafeIconAction(
                  icon: Icons.check_rounded,
                  label: 'Save',
                  tooltip: 'Save family member',
                  onPressed: name.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, (
                          name: name.text.trim(),
                          relationship: relationship.text.trim().isEmpty
                              ? null
                              : relationship.text.trim(),
                        )),
                ),
              ],
            ),
    ),
  );
}
