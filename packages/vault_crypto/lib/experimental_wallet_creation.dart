/// Owned creation of a new empty encrypted wallet. No automatic replacement,
/// deletion, software-key fallback or production-format admission.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_enrollment_publication.dart';
import 'experimental_device_enrollment.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';

enum ExperimentalWalletCreationPhase {
  idle,
  creating,
  checking,
  publishing,
  complete,
  cancelled,
  failed,
  cleanupRequired,
}

final class ExperimentalWalletCreationFailure implements Exception {
  const ExperimentalWalletCreationFailure({
    required this.cleanupRequired,
    required this.publicationMayHaveCommitted,
  });
  final bool cleanupRequired, publicationMayHaveCommitted;
  @override
  String toString() => 'Wallet setup did not finish; existing files were kept';
}

/// Supply a NEW enrollment-creation port and register this owner before start.
/// Native creation remains responsible for actual hardware authentication,
/// exclusive reservation and crash-safe nonoverwriting publication.
final class ExperimentalWalletCreation {
  ExperimentalWalletCreation({
    required this.port,
    this.onChanged,
    this.pagedStorage = false,
    this.beforeEnrollmentPublication,
  });

  /// Explicit staged format selection; existing enrollment bytes are untouched.
  final bool pagedStorage;
  final ExperimentalBeforeEnrollmentPublication? beforeEnrollmentPublication;
  final ExperimentalEnrollmentRootPort port;
  final void Function()? onChanged;
  ExperimentalSyntheticCiphertextStore? _store;
  ExperimentalWalletCatalogSession? _keys;
  ExperimentalPagedWalletSession? _paged;
  SecureKey? _root;
  Uint8List? _transfer;
  Future<String>? _running;
  Future<void>? _cancelling;
  Future<List<Object>>? _cleaning;
  bool _cancelled = false,
      _busy = false,
      _finished = false,
      _portClosed = false,
      _publicationAttempted = false;
  ExperimentalWalletCreationPhase _phase = ExperimentalWalletCreationPhase.idle;
  ExperimentalWalletCreationPhase get phase => _phase;
  bool get isBusy =>
      _busy ||
      _cancelling != null ||
      _phase == ExperimentalWalletCreationPhase.cleanupRequired;
  bool get publicationMayHaveCommitted => _publicationAttempted;
  void _state(ExperimentalWalletCreationPhase phase) {
    _phase = phase;
    try {
      onChanged?.call();
    } catch (_) {
      /* UI cannot defeat cleanup. */
    }
  }

  void _check() {
    if (_cancelled) throw StateError('Wallet creation revoked');
    _keys?.checkActive();
    _paged?.checkActive();
  }

  ExperimentalWalletCreationFailure _failure(bool cleanup) =>
      ExperimentalWalletCreationFailure(
        cleanupRequired: cleanup,
        publicationMayHaveCommitted: _publicationAttempted,
      );
  List<Object> _wipe() {
    final errors = <Object>[];
    try {
      _transfer?.fillRange(0, _transfer!.length, 0);
      _transfer = null;
    } catch (error) {
      errors.add(error);
    }
    try {
      _keys?.close();
      _keys = null;
    } catch (error) {
      errors.add(error);
    }
    try {
      _paged?.close();
      _paged = null;
    } catch (error) {
      errors.add(error);
    }
    try {
      _root?.dispose();
      _root = null;
    } catch (error) {
      errors.add(error);
    }
    return errors;
  }

  Future<List<Object>> _cleanup() {
    final pending = _cleaning;
    if (pending != null) return pending;
    final done = Completer<List<Object>>();
    _cleaning = done.future;
    () async {
      final errors = _wipe();
      try {
        await beforeEnrollmentPublication?.close();
      } catch (error) {
        errors.add(error);
        _cleaning = null;
        done.complete(errors);
        return;
      }
      try {
        await _store?.close();
        _store = null;
      } catch (error) {
        errors.add(error);
      }
      if (!_portClosed) {
        try {
          await port.close();
          _portClosed = true;
        } catch (error) {
          errors.add(error);
        }
      }
      _cleaning = null;
      done.complete(errors);
    }();
    return done.future;
  }

  Future<String> create() {
    if (_running != null || _finished || _cancelled) {
      throw StateError('Wallet creation is one-shot');
    }
    _busy = true;
    return _running = _create();
  }

  Future<Uint8List> _createPagedHead(SodiumSumo sodium, Uint8List vault) async {
    _check();
    final keys = _paged = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: _root!,
      vaultId: vault,
    );
    final candidate = keys.buildSnapshot(
      documents: const [],
      createdAtUtc: DateTime.now().toUtc(),
      nextObjectId: () => sodium.randombytes.buf(16),
    );
    for (final object in candidate.objects) {
      await _store!.installObject(
        object.objectId,
        Stream.value(object.ciphertext),
      );
      _check();
    }
    _state(ExperimentalWalletCreationPhase.checking);
    _check();
    final complete = await keys.verifyTraversal(
      head: candidate.head,
      publishedHead: null,
      source: _store!,
      checkCurrent: _check,
    );
    _check();
    await keys.publishTraversal(
      complete,
      store: _store!,
      expectedHead: null,
      checkCurrent: _check,
    );
    _check();
    return Uint8List.fromList(candidate.head);
  }

  Future<String> _create() async {
    String? locator;
    Object? failure;
    try {
      _state(ExperimentalWalletCreationPhase.creating);
      _check();
      final sodium = await SodiumSumoInit.init();
      _check();
      final vault = sodium.randombytes.buf(16);
      if (vault.every((b) => b == 0))
        throw StateError('Wallet identity unavailable');
      _root = sodium.secureRandom(32);
      final transfer = _root!.runUnlockedSync(Uint8List.fromList);
      _transfer = transfer;
      late Uint8List wrapper;
      try {
        wrapper = await port.wrap(transfer, vault);
      } finally {
        transfer.fillRange(0, transfer.length, 0);
        if (identical(_transfer, transfer)) _transfer = null;
      }
      _check();
      locator = port.enrollmentId;
      final store = port.storeId;
      if (locator == null ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
          locator == '00000000000000000000000000000000' ||
          store == null ||
          store.length != 16 ||
          store.every((b) => b == 0) ||
          wrapper.length != 100) {
        throw const FormatException('Incomplete wallet reservation');
      }
      final enrollment = Uint8List.fromList([
        for (var n = 0; n < 32; n += 2)
          int.parse(locator.substring(n, n + 2), radix: 16),
      ]);
      final key = Uint8List.fromList(wrapper.sublist(24, 40));
      final record = ExperimentalDeviceEnrollment.seal(
        sodium: sodium,
        rootKey: _root!,
        vaultId: vault,
        enrollmentId: enrollment,
        keyId: key,
        storeId: store,
        wrappedRoot: wrapper,
        createdAtUtc: DateTime.now().toUtc(),
      );
      ExperimentalDeviceEnrollment.open(
        sodium: sodium,
        rootKey: _root!,
        encoded: record,
        expectedVaultId: vault,
        expectedEnrollmentId: enrollment,
        expectedKeyId: key,
        expectedStoreId: store,
      );
      _check();
      _store = await port.openStore(create: true);
      _store!.onRevoked = () {
        _cancelled = true;
        _wipe();
      };
      _check();
      if (await _store!.readHead() != null)
        throw StateError('Existing store retained');
      _check();
      late Uint8List verifiedHead;
      if (pagedStorage) {
        verifiedHead = await _createPagedHead(sodium, vault);
      } else {
        _keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: _root!,
          vaultId: vault,
        );
        final sealed = _keys!.seal(
          historyGenesis: true,
          snapshotId: sodium.randombytes.buf(16),
          catalogId: sodium.randombytes.buf(16),
          documents: [],
        );
        final head = _keys!.openHead(sealed.head);
        await _store!.installObject(
          head.catalogId,
          Stream.value(sealed.catalog),
        );
        _check();
        _state(ExperimentalWalletCreationPhase.checking);
        _check();
        final bytes = BytesBuilder();
        await for (final part in _store!.readObject(head.catalogId)) {
          _check();
          if (part.isEmpty ||
              part.length > 65536 ||
              bytes.length + part.length >
                  ExperimentalWalletCatalogSession.maxPlaintextBytes + 93) {
            throw const FormatException('Initial catalog bounds');
          }
          bytes.add(part);
        }
        _check();
        final opened = _keys!.openCatalog(head, bytes.takeBytes());
        final proof = await _keys!.verifyAll(
          opened,
          readCiphertext: _store!.readObject,
          createQuarantine: () =>
              throw StateError('Unexpected new-wallet payload'),
        );
        _check();
        verifiedHead = _keys!.headForCommit(proof, sealed.head);
        await _store!.commitHead(null, verifiedHead);
        _check();
        final actual = await _store!.readHead();
        _check();
        if (actual == null || !sodium.memcmp(actual, verifiedHead))
          throw StateError('Created head needs reconciliation');
      }
      await _store!.close();
      _store = null;
      _check();
      _state(ExperimentalWalletCreationPhase.publishing);
      _check();
      final hook = beforeEnrollmentPublication;
      if (hook != null) {
        await hook.beforePublication(
          Uint8List.fromList(record),
          Uint8List.fromList(verifiedHead),
        );
        _check();
        await hook.close();
        _check();
      }
      _publicationAttempted = true;
      await port.publishEnrollment(record);
      _check();
    } catch (error) {
      failure = error;
    }
    final cleanup = await _cleanup();
    _busy = false;
    _finished = true;
    if (cleanup.isNotEmpty) {
      _state(ExperimentalWalletCreationPhase.cleanupRequired);
      throw _failure(true);
    }
    if (failure != null || _cancelled) {
      _state(
        _cancelled
            ? ExperimentalWalletCreationPhase.cancelled
            : ExperimentalWalletCreationPhase.failed,
      );
      throw _failure(false);
    }
    _state(ExperimentalWalletCreationPhase.complete);
    return locator!;
  }

  Future<void> cancel() {
    if (_finished && !isBusy) return Future.value();
    final pending = _cancelling;
    if (pending != null) return pending;
    _cancelled = true;
    final revokeFailures = _wipe();
    try {
      beforeEnrollmentPublication?.revoke();
    } catch (error) {
      revokeFailures.add(error);
    }
    final done = Completer<void>();
    _cancelling = done.future;
    () async {
      try {
        final errors = <Object>[...revokeFailures];
        Future<void> attempt(Future<void> Function() call) async {
          try {
            await call();
          } catch (error) {
            errors.add(error);
          }
        }

        var metadataJoined = false;
        await attempt(() async {
          await beforeEnrollmentPublication?.close();
          metadataJoined = true;
        });
        if (!metadataJoined) throw _failure(true);
        await Future.wait([
          if (!_portClosed) attempt(port.cancel),
          if (_store != null) attempt(_store!.cancel),
        ]);
        if (errors.isNotEmpty) throw _failure(true);
        try {
          await _running;
        } catch (_) {}
        errors.addAll(await _cleanup());
        if (errors.isNotEmpty) throw _failure(true);
        _busy = false;
        _finished = true;
        _state(ExperimentalWalletCreationPhase.cancelled);
        done.complete();
      } catch (error, trace) {
        _state(ExperimentalWalletCreationPhase.cleanupRequired);
        done.completeError(error, trace);
      } finally {
        _cancelling = null;
      }
    }();
    return done.future;
  }
}
