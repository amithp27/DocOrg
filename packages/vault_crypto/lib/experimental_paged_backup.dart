/// Complete grouped paged backup and isolated restore candidate. Native UI,
/// password-prefix routing, preservation migration and adoption are separate.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_paged_archive.dart';
import 'experimental_recovery_envelope.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';

String _hex(Uint8List b) =>
    b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

final class ExperimentalPagedRestoreResult {
  ExperimentalPagedRestoreResult(this.fixtureId, Uint8List head)
    : _head = Uint8List.fromList(head);
  final String fixtureId;
  final Uint8List _head;
  Uint8List get head => Uint8List.fromList(_head);
}

final class ExperimentalPagedRestoreIncomplete implements Exception {
  ExperimentalPagedRestoreIncomplete(this.fixtureId, this.cause);
  final String? fixtureId;
  final Object cause;
  @override
  String toString() => 'Paged restore incomplete; original preserved';
}

final class ExperimentalPagedRestoreNeedsReconciliation implements Exception {
  ExperimentalPagedRestoreNeedsReconciliation(
    this.fixtureId,
    Uint8List head,
    this.cause,
  ) : _head = Uint8List.fromList(head);
  final String fixtureId;
  final Uint8List _head;
  final Object cause;
  Uint8List get expectedHead => Uint8List.fromList(_head);
  @override
  String toString() => 'Paged restore outcome needs reconciliation';
}

/// Retains every failed key/store cleanup owner. After attempted publication,
/// expectedHead is a reconciliation hint, never permission to retry or delete.
final class ExperimentalPagedBackupCleanupRequired implements Exception {
  ExperimentalPagedBackupCleanupRequired._(
    this._owner,
    this.cause,
    this.fixtureId, {
    ExperimentalSyntheticCiphertextStore? store,
    Uint8List? expectedHead,
    List<Object> cleanupErrors = const [],
  }) : _store = store,
       _expectedHead = expectedHead == null
           ? null
           : Uint8List.fromList(expectedHead),
       cleanupErrors = List.unmodifiable(cleanupErrors);
  final _Operation _owner;
  ExperimentalSyntheticCiphertextStore? _store;
  final Object cause;
  final String? fixtureId;
  final Uint8List? _expectedHead;
  final List<Object> cleanupErrors;
  bool get publicationMayHaveOccurred => _expectedHead != null;
  Uint8List? get expectedHead =>
      _expectedHead == null ? null : Uint8List.fromList(_expectedHead);
  Future<void> retryClose() async {
    Object? failure;
    StackTrace? trace;
    try {
      await _store?.close();
      _store = null;
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    try {
      _owner.close();
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  @override
  String toString() => 'Paged backup operation requires retained cleanup';
}

final class _Operation {
  _Operation(this.externalCheck);
  final void Function() externalCheck;
  SecureKey? root, inventory;
  ExperimentalPagedWalletSession? session;
  ExperimentalOpenedPagedSnapshot? snapshot;
  void Function()? childRevoke;
  bool active = true;
  void Function()? onClosed;
  void check() {
    if (!active) throw StateError('Paged backup operation revoked');
    externalCheck();
    if (!active) throw StateError('Paged backup operation revoked');
  }

  void close() {
    active = false;
    Object? error;
    StackTrace? trace;
    void attempt(void Function() action) {
      try {
        action();
      } catch (e, s) {
        error ??= e;
        trace ??= s;
      }
    }

    attempt(() {
      childRevoke?.call();
      childRevoke = null;
    });
    attempt(() {
      snapshot?.close();
      snapshot = null;
    });
    attempt(() {
      session?.close();
      session = null;
    });
    attempt(() {
      inventory?.dispose();
      inventory = null;
    });
    attempt(() {
      root?.dispose();
      root = null;
    });
    if (error != null) Error.throwWithStackTrace(error!, trace!);
    // A failed disposal must retain the parent revocation/retry handle.
    onClosed?.call();
    onClosed = null;
  }
}

Stream<Uint8List> writeExperimentalPagedBackup({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required SecureKey recoveryKey,
  required Uint8List vaultId,
  required Uint8List envelopeId,
  required Uint8List recoveryEnvelope,
  required Uint8List reviewedHead,
  required ExperimentalCiphertextSource source,
  required void Function() checkActive,
  void Function(void Function()? revoke)? registerKeyRevocation,
}) {
  if (vaultId.length != 16 ||
      envelopeId.length != 16 ||
      recoveryEnvelope.length != 111 ||
      reviewedHead.length != 129 ||
      rootKey.length != 32 ||
      recoveryKey.length != 32)
    throw ArgumentError('Paged backup input bounds');
  return _writeBackup(
    sodium,
    rootKey,
    recoveryKey,
    Uint8List.fromList(vaultId),
    Uint8List.fromList(envelopeId),
    Uint8List.fromList(recoveryEnvelope),
    Uint8List.fromList(reviewedHead),
    source,
    checkActive,
    registerKeyRevocation,
  );
}

Stream<Uint8List> _writeBackup(
  SodiumSumo sodium,
  SecureKey rootKey,
  SecureKey recoveryKey,
  Uint8List vault,
  Uint8List envelopeId,
  Uint8List envelope,
  Uint8List head,
  ExperimentalCiphertextSource source,
  void Function() check,
  void Function(void Function()?)? register,
) async* {
  final owner = _Operation(check), previous = source.onRevoked;
  void revoke() {
    Object? failure;
    try {
      owner.close();
    } catch (e) {
      failure = e;
    } finally {
      previous?.call();
    }
    if (failure != null)
      throw ExperimentalPagedBackupCleanupRequired._(owner, failure, null);
  }

  source.onRevoked = revoke;
  owner.onClosed = () {
    if (identical(source.onRevoked, revoke)) source.onRevoked = previous;
    register?.call(null);
  };
  try {
    register?.call(revoke);
    owner.check();
    owner.root = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recoveryKey,
      expectedVaultId: vault,
      expectedEnvelopeId: envelopeId,
      encoded: envelope,
    );
    if (!rootKey.runUnlockedSync(
      (a) => owner.root!.runUnlockedSync((b) => sodium.memcmp(a, b)),
    ))
      throw const FormatException('Recovery root differs');
    owner.root!.dispose();
    owner.root = null;
    owner.check();
    owner.inventory = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: 'DSPINV02',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    owner.session = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    owner.snapshot = await owner.session!.openSnapshot(
      head: head,
      source: source,
    );
    owner.check();
    final registration = owner.snapshot!.recovery?.entries
        .where((e) => sodium.memcmp(e.envelopeId, envelopeId))
        .toList();
    if (registration == null ||
        registration.length != 1 ||
        !sodium.memcmp(registration.single.recoveryEnvelope, envelope))
      throw const FormatException('Selected recovery registration missing');
    final proof = await owner.session!.verifySnapshot(
      owner.snapshot!,
      legacyRootKey: rootKey,
      registerKeyRevocation: (callback) => owner.childRevoke = callback,
    );
    owner.check();
    final actual = await source.readHead();
    owner.check();
    if (actual == null ||
        actual.length != head.length ||
        !sodium.memcmp(actual, head))
      throw StateError('Reviewed backup head changed');
    yield* ExperimentalPagedArchive.write(
      sodium: sodium,
      inventoryKey: owner.inventory!,
      vaultId: vault,
      envelopeId: envelopeId,
      envelope: envelope,
      head: head,
      objects: [
        for (final object in proof.objects)
          ExperimentalPagedArchiveObject(
            ExperimentalPagedArchiveEntry(
              objectId: object.objectId,
              kind: object.kind.wire,
              ciphertextBytes: object.ciphertextBytes,
              digest: object.digest,
            ),
            () => source.readObject(object.objectId),
          ),
      ],
      checkActive: owner.check,
    );
    owner.check();
  } finally {
    try {
      owner.close();
    } catch (error) {
      throw ExperimentalPagedBackupCleanupRequired._(owner, error, null);
    }
  }
}

/// Creator must allocate a NEW empty owned destination and may borrow root only
/// during its callback. Every failed/uncertain destination is retained. No erase,
/// overwrite, blind retry or live-wallet adoption is performed by this engine.
Future<ExperimentalPagedRestoreResult> restoreExperimentalPagedBackup({
  required SodiumSumo sodium,
  required SecureKey recoveryKey,
  required Uint8List expectedVaultId,
  required Uint8List expectedEnvelopeId,
  required Stream<Uint8List> archive,
  required Future<ExperimentalSyntheticCiphertextStore> Function(
    SecureKey root,
    Uint8List vaultId,
  )
  createIsolated,
  required void Function() checkActive,
  void Function()? onRecoveryKeyConsumed,
  void Function(void Function()? revoke)? registerKeyRevocation,
}) async {
  if (expectedVaultId.length != 16 ||
      expectedEnvelopeId.length != 16 ||
      recoveryKey.length != 32)
    throw ArgumentError('Paged restore input bounds');
  final vault = Uint8List.fromList(expectedVaultId),
      envelopeId = Uint8List.fromList(expectedEnvelopeId),
      owner = _Operation(checkActive);
  ExperimentalSyntheticCiphertextStore? store;
  Uint8List? head, envelope;
  bool attempted = false;
  final transported = <String, ExperimentalPagedArchiveEntry>{};
  Object? failure;
  StackTrace? failureTrace;
  ExperimentalPagedRestoreResult? result;
  void revoke() {
    try {
      owner.close();
    } catch (e) {
      throw ExperimentalPagedBackupCleanupRequired._(
        owner,
        e,
        store?.fixtureId,
      );
    }
  }

  owner.onClosed = () => registerKeyRevocation?.call(null);
  try {
    registerKeyRevocation?.call(revoke);
    owner.check();
    await ExperimentalPagedArchive.read(
      sodium: sodium,
      archive: archive,
      checkActive: owner.check,
      bootstrap: (header) async {
        owner.check();
        if (!sodium.memcmp(vault, header.vaultId) ||
            !sodium.memcmp(envelopeId, header.envelopeId))
          throw const FormatException('Paged restore identity mismatch');
        head = header.head;
        envelope = header.envelope;
        owner.root = ExperimentalRecoveryEnvelope.unwrap(
          sodium: sodium,
          recoveryKey: recoveryKey,
          expectedVaultId: vault,
          expectedEnvelopeId: envelopeId,
          encoded: envelope!,
        );
        onRecoveryKeyConsumed?.call();
        owner.check();
        owner.inventory = sodium.crypto.kdf.deriveFromKey(
          masterKey: owner.root!,
          context: 'DSPINV02',
          subkeyId: BigInt.zero,
          subkeyLen: 32,
        );
        owner.session = ExperimentalPagedWalletSession.open(
          sodium: sodium,
          rootKey: owner.root!,
          vaultId: vault,
        );
        owner.check();
        return owner.inventory!;
      },
      consume: (entry, bytes) async {
        owner.check();
        if (store == null) {
          store = await createIsolated(owner.root!, Uint8List.fromList(vault));
          store!.onRevoked = revoke;
          owner.check();
          if (await store!.readHead() != null)
            throw StateError('Restore destination not empty');
          owner.check();
        }
        transported[_hex(entry.objectId)] = entry;
        await store!.installObject(entry.objectId, bytes);
        owner.check();
      },
    );
    owner.check();
    if (store == null || head == null)
      throw const FormatException('Incomplete paged backup');
    owner.snapshot = await owner.session!.openSnapshot(
      head: head!,
      source: store!,
    );
    owner.check();
    final registration = owner.snapshot!.recovery?.entries
        .where((e) => sodium.memcmp(e.envelopeId, envelopeId))
        .toList();
    if (registration == null ||
        registration.length != 1 ||
        !sodium.memcmp(registration.single.recoveryEnvelope, envelope!))
      throw const FormatException('Restored recovery registration differs');
    final proof = await owner.session!.verifySnapshot(
      owner.snapshot!,
      legacyRootKey: owner.root!,
      registerKeyRevocation: (callback) => owner.childRevoke = callback,
    );
    owner.check();
    if (proof.objects.length != transported.length)
      throw const FormatException('Paged archive dependency set differs');
    for (final object in proof.objects) {
      final entry = transported[_hex(object.objectId)];
      if (entry == null ||
          entry.kind != object.kind.wire ||
          entry.ciphertextBytes != object.ciphertextBytes ||
          !sodium.memcmp(entry.digest, object.digest))
        throw const FormatException('Paged archive dependency differs');
    }
    try {
      await owner.session!.publishRestoredSnapshot(
        proof,
        store: store!,
        checkCurrent: owner.check,
      );
      attempted = true;
    } on ExperimentalCommitOutcomeUnknown {
      attempted = true;
      rethrow;
    }
    owner.check();
    result = ExperimentalPagedRestoreResult(store!.fixtureId, head!);
  } catch (error, stack) {
    failure = error;
    failureTrace = stack;
  }
  final cleanup = <Object>[];
  ExperimentalSyntheticCiphertextStore? retainedStore;
  try {
    await store?.close();
  } catch (error) {
    cleanup.add(error);
    retainedStore = store;
  }
  try {
    owner.close();
  } catch (error) {
    cleanup.add(error);
  }
  if (cleanup.isNotEmpty) {
    throw ExperimentalPagedBackupCleanupRequired._(
      owner,
      failure ?? cleanup.first,
      store?.fixtureId,
      store: retainedStore,
      expectedHead: attempted ? head : null,
      cleanupErrors: cleanup,
    );
  }
  if (failure != null) {
    final cause = failure;
    if (attempted && store != null && head != null)
      throw ExperimentalPagedRestoreNeedsReconciliation(
        store!.fixtureId,
        head!,
        cause,
      );
    Error.throwWithStackTrace(
      ExperimentalPagedRestoreIncomplete(store?.fixtureId, cause),
      failureTrace ?? StackTrace.current,
    );
  }
  return result!;
}
