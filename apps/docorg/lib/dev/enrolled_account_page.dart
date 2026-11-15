import '../l10n/interface_text.dart';
// Encrypted profile UI over the generated wallet. Provider adapters must be
// configured and authenticated externally; no sample/fabricated login fallback.
import 'dart:math';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:vault_crypto/experimental_wallet_intake.dart';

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
    this.onSetupComplete,
    this.pickPortrait,
    this.storePortrait,
  });
  final bool workflowLocking;
  final bool initialSetup;
  final VoidCallback? onSetupComplete;
  final Future<Uint8List?> Function(ExperimentalIntakeRoute route)?
  pickPortrait;
  final Future<void> Function(String personId, Uint8List bytes)? storePortrait;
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
  Timer? _nameTimer;
  Future<void>? _nameSaving;
  TextEditingValue? _failedNameDraft;
  bool get nameError =>
      error?.startsWith('Enter your full name') == true ||
      error?.startsWith('Your last name change') == true;
  Future<void> flushName() async {
    _nameTimer?.cancel();
    final running = _nameSaving;
    if (running != null) {
      await running;
      if (mounted && dirty && error == null) await flushName();
      return;
    }
    if (!mounted || !dirty || !current || pending) return;
    final done = Completer<void>();
    _nameSaving = done.future;
    try {
      await save();
    } finally {
      _nameSaving = null;
      done.complete();
    }
    if (mounted && dirty && error == null) await flushName();
  }

  void nameChanged() {
    setState(() {
      dirty = true;
      error = null;
    });
    _nameTimer?.cancel();
    _nameTimer = Timer(
      const Duration(milliseconds: 700),
      () => unawaited(flushName()),
    );
  }

  Future<void> finishSetup() async {
    if (official.text.trim().isEmpty) {
      setState(() => error = 'Enter your full name.');
      return;
    }
    await flushName();
    if (mounted &&
        !dirty &&
        current &&
        household?.profile.officialName?.trim().isNotEmpty == true) {
      widget.onSetupComplete?.call();
    }
  }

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
    final saved = profile.officialName ?? profile.preferredName ?? '';
    if (official.text != saved) official.text = saved;
    dirty = false;
    error = null;
    if (_failedNameDraft != null) {
      // A failed acknowledgement can follow a successful commit. Reopening
      // authenticates the catalog before deciding whether any draft remains.
      if (_failedNameDraft!.text.trim() != saved) {
        official.value = _failedNameDraft!;
        dirty = true;
        error = 'Your last name change was not saved. Check it and try again.';
      }
      _failedNameDraft = null;
    }
  }

  void changed() {
    if (!mounted) return;
    if (!current) {
      _nameTimer?.cancel();
      if (_nameSaving != null && dirty && official.text.isNotEmpty) {
        _failedNameDraft = official.value;
      }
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
    _nameTimer?.cancel();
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
          title: const DocSafeText('Discard unsaved changes and sign out?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const DocSafeText('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const DocSafeText('Sign out'),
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

  Future<bool> persist(
    ExperimentalPrivateHousehold next, {
    bool preserveNameDraft = false,
  }) async {
    final action = scope, head = reviewedHead;
    if (action == null || head == null || !current || pending) return false;
    setState(() {
      pending = true;
      error = null;
    });
    try {
      await waitForProfilePortraits(widget.wallet);
      if (!current) throw StateError('Profile changed');
      await widget.wallet.updateHousehold(
        household: next,
        reviewedHead: head,
        action: action,
      );
      if (mounted && current) {
        _failedNameDraft = null;
        final draft = official.value;
        _load();
        if (preserveNameDraft &&
            draft.text.trim() != next.profile.officialName) {
          official.value = draft;
          dirty = true;
        }
      }
      return true;
    } catch (_) {
      if (mounted) {
        error =
            'Changes were not confirmed. Reopen the profile before retrying.';
      }
      return false;
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> photo(String id) async {
    await flushName();
    if (pending || dirty || !current || widget.uploadPhoto == null) return;
    setState(() => pending = true);
    try {
      await widget.uploadPhoto!(id);
      if (mounted) _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'The photo update was not confirmed. Reopen the profile to check it.',
        );
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  bool hasPhoto(String id) =>
      widget.wallet.reviewedListing?.documents.any(
        (doc) => isProfilePortrait(doc) && doc.personIds.contains(id),
      ) ==
      true;

  Future<void> previewPhoto(String id, String name) async {
    await flushName();
    if (!mounted || pending || dirty || !current) return;
    if (!hasPhoto(id)) {
      await photo(id);
      return;
    }
    final action = widget.wallet.beginAction();
    final head = Uint8List.fromList(widget.wallet.reviewedListing!.head);
    await showDialog<void>(
      context: context,
      builder: (_) => DocSafePortraitPreview(
        wallet: widget.wallet,
        personId: id,
        name: name,
        revision: widget.revision,
        action: action,
        reviewedHead: head,
      ),
    );
  }

  Future<void> save() async {
    try {
      if (official.text.trim().isEmpty) {
        setState(() => error = 'Enter your full name.');
        return;
      }
      if (official.text.trim() == household!.profile.officialName) {
        setState(() {
          official.text = official.text.trim();
          dirty = false;
          error = null;
        });
        return;
      }
      final profile = ExperimentalPrivateProfile(
        preferredName: household!.profile.preferredName,
        officialName: official.text,
        birthDate: household!.profile.birthDate,
        address: household!.profile.address,
        languageTag: household!.profile.languageTag,
      );
      await persist(household!.withProfile(profile), preserveNameDraft: true);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Enter your full name, up to 120 characters.');
      }
    }
  }

  Future<void> member([ExperimentalFamilyMember? existing]) async {
    await flushName();
    await waitForProfilePortraits(widget.wallet);
    if (!mounted || dirty || !current || pending) return;
    final action = scope!, before = household!;
    final value =
        await showModalBottomSheet<
          ({String name, String? relationship, Uint8List? photo})
        >(
          context: context,
          isScrollControlled: true,
          builder: (context) => _FamilySheet(
            revision: widget.revision,
            wallet: widget.wallet,
            scope: action,
            existing: existing,
            pickPortrait: widget.pickPortrait,
          ),
        );
    if (!mounted ||
        value == null ||
        !widget.wallet.isCurrentAction(action) ||
        !current ||
        !identical(before, household)) {
      value?.photo?.fillRange(0, value.photo!.length, 0);
      return;
    }
    var memberSaved = false;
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
      final saved = await persist(
        existing == null ? before.add(person) : before.rename(person),
      );
      memberSaved = saved;
      if (saved && value.photo != null && widget.storePortrait != null) {
        await widget.storePortrait!(id, value.photo!);
        if (mounted) _load();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = memberSaved
              ? 'Member is saved. The photo was not confirmed; reopen the profile to check it.'
              : 'Member changes were not confirmed. Reopen the profile to check before retrying.',
        );
      }
    } finally {
      value.photo?.fillRange(0, value.photo!.length, 0);
    }
  }

  Future<void> remove(ExperimentalFamilyMember person) async {
    await flushName();
    await waitForProfilePortraits(widget.wallet);
    if (!mounted || dirty || !current || pending) return;
    final action = scope!,
        before = household!,
        documents = widget.wallet.reviewedListing!.documents;
    if (documents.any(
          (doc) => !isProfilePortrait(doc) && doc.personIds.contains(person.id),
        ) ||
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
                title: const DocSafeText('Remove family member?'),
                content: Text(person.name),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const DocSafeText('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const DocSafeText('Remove'),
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
    try {
      for (final portrait in documents.where(
        (d) => isProfilePortrait(d) && d.personIds.contains(person.id),
      )) {
        await widget.wallet.deleteDocument(
          documentId: portrait.documentId,
          reviewedHead: widget.wallet.reviewedListing!.head,
          action: widget.wallet.beginAction(),
        );
      }
      if (!mounted || widget.wallet.phase != ExperimentalWalletPhase.ready) {
        return;
      }
      clearProfilePortraits(widget.wallet);
      _load();
      await persist(
        household!.remove(
          person.id,
          documentPeople: widget.wallet.reviewedListing!.documents.map(
            (doc) => doc.personIds,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Removal was not confirmed. Reopen the profile to check before retrying.',
        );
      }
    }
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
      enabled: !pending || (label == 'Full name' && _nameSaving != null),
      textInputAction: TextInputAction.done,
      onEditingComplete: () {
        FocusScope.of(context).unfocus();
        unawaited(widget.initialSetup ? finishSetup() : flushName());
      },
      maxLength: max,
      maxLines: lines,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorText: label == 'Full name' && nameError ? error : null,
        errorMaxLines: 3,
      ),
      onChanged: (_) => nameChanged(),
    ),
  );
  Future<void> confirmLeave() async {
    await flushName();
    if (!mounted || pending) return;
    if (dirty) {
      if (widget.initialSetup || !current) return;
      final useSaved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const DocSafeText('Name not saved'),
          content: const DocSafeText(
            'Keep editing, or return to the last saved name.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const DocSafeText('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const DocSafeText('Use saved name'),
            ),
          ],
        ),
      );
      if (!mounted || useSaved != true || !current) return;
      _failedNameDraft = null;
      _load();
    }
    if (widget.initialSetup) {
      await finishSetup();
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = widget.account.canAccessProfile;
    return PopScope(
      canPop: (!dirty && !pending) || !current,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) await confirmLeave();
      },
      child: Scaffold(
        bottomNavigationBar: widget.initialSetup
            ? Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: SafeArea(
                  child: Center(
                    heightFactor: 1,
                    child: DocSafeIconAction(
                      icon: Icons.arrow_forward_rounded,
                      label: 'Continue',
                      tooltip: 'Open wallet',
                      onPressed: pending ? null : finishSetup,
                    ),
                  ),
                ),
              )
            : null,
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
                  if (error != null && !nameError)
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
                    const DocSafeText(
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
                      const DocSafeText(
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
                        label: const DocSafeText('Skip login'),
                      ),
                    ),
                  ] else if (!current || household == null) ...[
                    const DocSafeText(
                      'Unlock your wallet to open your private profile.',
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: DocSafeIconAction(
                        icon: Icons.lock_rounded,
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
                    Row(
                      key: const ValueKey('profileIdentityRow'),
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        DocSafePerson(
                          wallet: widget.wallet,
                          personId: 'self',
                          name: official.text.isEmpty
                              ? 'Your photo'
                              : official.text,
                          size: 64,
                          showName: false,
                          onTap:
                              pending ||
                                  dirty ||
                                  (!hasPhoto('self') &&
                                      widget.uploadPhoto == null)
                              ? null
                              : () => previewPhoto('self', official.text),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: field(official, 'Full name')),
                        const SizedBox(width: 8),
                        DocSafeIconAction(
                          compact: true,
                          onPressed:
                              pending || dirty || widget.uploadPhoto == null
                              ? null
                              : () => photo('self'),
                          icon: Icons.add_a_photo_outlined,
                          label: 'Photo',
                          tooltip: hasPhoto('self')
                              ? 'Change profile photo'
                              : 'Add photo',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (dirty ||
                        (household!.profile.officialName?.isNotEmpty != true &&
                            household!.profile.preferredName?.isNotEmpty !=
                                true))
                      Text(
                        pending
                            ? 'Saving…'
                            : dirty
                            ? 'Changes not saved yet'
                            : 'Enter your name to get started',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 11, color: muted),
                      ),
                    if (household!.profile.officialName?.isNotEmpty != true &&
                        household!.profile.preferredName?.isNotEmpty != true)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Your name saves automatically. Add family after it is saved.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ),
                    if (household!.profile.officialName?.isNotEmpty == true ||
                        household!.profile.preferredName?.isNotEmpty ==
                            true) ...[
                      const SizedBox(height: 28),
                      const Divider(),
                      const SizedBox(height: 20),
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
                            'Your name changes are saving…',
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
                                        (!hasPhoto(person.id) &&
                                            widget.uploadPhoto == null)
                                    ? null
                                    : () =>
                                          previewPhoto(person.id, person.name),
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
                                icon: Icons.delete_outline_rounded,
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
                    const SizedBox(height: 28),
                    const Divider(),
                    const SizedBox(height: 24),
                    const DocSafeText(
                      'Preferences',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const DocSafeText(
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
    this.pickPortrait,
  });
  final Future<Uint8List?> Function(ExperimentalIntakeRoute route)?
  pickPortrait;
  final ValueNotifier<int> revision;
  final ExperimentalWalletController wallet;
  final ExperimentalWalletAction scope;
  final ExperimentalFamilyMember? existing;
  @override
  State<_FamilySheet> createState() => _FamilySheetState();
}

class _FamilySheetState extends State<_FamilySheet> {
  Uint8List? portrait;
  ui.Image? preview;
  bool choosing = false, transferred = false;
  String? photoError;
  Future<void> choose(ExperimentalIntakeRoute route) async {
    if (choosing || widget.pickPortrait == null) return;
    setState(() {
      choosing = true;
      photoError = null;
    });
    Uint8List? bytes;
    ui.Codec? codec;
    try {
      bytes = await widget.pickPortrait!(route);
      if (bytes == null ||
          !mounted ||
          !widget.wallet.isCurrentAction(widget.scope)) {
        return;
      }
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted || !widget.wallet.isCurrentAction(widget.scope)) {
        frame.image.dispose();
        return;
      }
      setState(() {
        portrait?.fillRange(0, portrait!.length, 0);
        portrait = bytes;
        bytes = null;
        preview?.dispose();
        preview = frame.image;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => photoError = 'Photo was not changed. Try another JPEG or PNG.',
        );
      }
    } finally {
      codec?.dispose();
      bytes?.fillRange(0, bytes!.length, 0);
      if (mounted) setState(() => choosing = false);
    }
  }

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
      portrait?.fillRange(0, portrait!.length, 0);
      portrait = null;
      preview?.dispose();
      preview = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    if (!transferred) portrait?.fillRange(0, portrait!.length, 0);
    preview?.dispose();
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
          ? const DocSafeText('Wallet locked')
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (preview != null)
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: ClipOval(
                      child: RawImage(image: preview, fit: BoxFit.cover),
                    ),
                  ),
                if (widget.pickPortrait != null)
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 16,
                    children: [
                      DocSafeIconAction(
                        icon: Icons.photo_library_outlined,
                        label: 'Select',
                        tooltip: 'Select family photo',
                        onPressed: choosing
                            ? null
                            : () => choose(ExperimentalIntakeRoute.select),
                      ),
                      DocSafeIconAction(
                        icon: Icons.photo_camera_outlined,
                        label: 'Capture',
                        tooltip: 'Capture family photo',
                        onPressed: choosing
                            ? null
                            : () => choose(ExperimentalIntakeRoute.capture),
                      ),
                    ],
                  ),
                if (photoError != null)
                  Text(photoError!, style: const TextStyle(color: muted)),
                const SizedBox(height: 12),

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
                  icon: Icons.save_outlined,
                  label: 'Save',
                  tooltip: 'Save family member',
                  onPressed: choosing || transferred || name.text.trim().isEmpty
                      ? null
                      : () {
                          if (transferred) return;
                          transferred = true;
                          Navigator.pop(context, (
                            name: name.text.trim(),
                            relationship: relationship.text.trim().isEmpty
                                ? null
                                : relationship.text.trim(),
                            photo: portrait,
                          ));
                        },
                ),
              ],
            ),
    ),
  );
}
