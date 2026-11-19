// Developer-only: never imported by normal wallet main.dart.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';

import 'experimental_android_ciphertext_store.dart';

/// A selection write may have committed. Retain these exact opaque bytes and
/// explicitly read back/reconcile; never blindly retry or create another target.
/// This exception and its records grant no MAC/target/head verification authority.
final class ExperimentalWalletSelectionPublicationUncertain
    implements Exception {
  ExperimentalWalletSelectionPublicationUncertain._(this.cause, this._attempt);
  final Object cause;
  final _WalletSelectionAttempt _attempt;
  Uint8List? get expected =>
      _attempt.expected == null ? null : Uint8List.fromList(_attempt.expected!);
  Uint8List get next => Uint8List.fromList(_attempt.next);
  @override
  String toString() =>
      'Wallet selection requires exact readback reconciliation';
}

/// Exact key-free attempted hint effect. A lost ACK never authorizes a retry or
/// enrollment publication; join metadata and read the actual record first.
final class ExperimentalPendingWalletSelectionUncertain implements Exception {
  ExperimentalPendingWalletSelectionUncertain._(
    this.cause,
    Uint8List? expected,
    Uint8List? next,
  ) : _expected = expected == null ? null : Uint8List.fromList(expected),
      _next = next == null ? null : Uint8List.fromList(next);
  final Object cause;
  final Uint8List? _expected, _next;
  Uint8List? get expected =>
      _expected == null ? null : Uint8List.fromList(_expected);
  Uint8List? get next => _next == null ? null : Uint8List.fromList(_next);
  @override
  String toString() => 'Pending wallet review outcome requires exact readback';
}

final class _WalletSelectionAttempt {
  _WalletSelectionAttempt(Uint8List? expected, Uint8List next)
    : expected = expected == null ? null : Uint8List.fromList(expected),
      next = Uint8List.fromList(next);
  // Bounded immutable reconciliation intent, not a root/plaintext-key transfer.
  final Uint8List? expected;
  final Uint8List next;
}

/// Key-free metadata, never proof of enrollment MAC, source guard or wallet head.
/// Callers must compare SHA256 against authenticated guards after root unwrap.
final class ExperimentalUntrustedRetainedWalletState {
  ExperimentalUntrustedRetainedWalletState._(Uint8List record, Uint8List head)
    : _record = Uint8List.fromList(record),
      _head = Uint8List.fromList(head);
  final Uint8List _record, _head;
  Uint8List get record => Uint8List.fromList(_record);
  Uint8List get head => Uint8List.fromList(_head);
}

/// Separate metadata client: a lost old publication codec reply cannot occupy
/// this Dart client's admission slot. Native still refuses any active root RPC.
/// No key access/authentication or creation authority; cleanup never cancels a
/// replacement root's authentication. Keep a failed close owner and retry it.
final class ExperimentalAndroidUntrustedWalletStateClient {
  ExperimentalAndroidUntrustedWalletStateClient({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(ExperimentalAndroidRootCustody.channelName);
  final MethodChannel _channel;
  static const _timeout = Duration(seconds: 6);
  Future<ExperimentalUntrustedRetainedWalletState>? _pending;
  Future<void>? _closing, _joining;
  bool _closed = false, _needsNativeJoin = false;
  Future<ExperimentalUntrustedRetainedWalletState> readRetainedWalletState({
    required String enrollment,
    required Uint8List storeId,
  }) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(enrollment) ||
        enrollment == '00000000000000000000000000000000' ||
        storeId.length != 16 ||
        storeId.every((b) => b == 0)) {
      throw ArgumentError('Retained wallet identity');
    }
    if (_closed ||
        _pending != null ||
        _closing != null ||
        _joining != null ||
        _needsNativeJoin) {
      throw StateError('Metadata owner unavailable');
    }
    final settled = Completer<ExperimentalUntrustedRetainedWalletState>();
    final pending = settled.future;
    _pending = pending; // Register before invoking platform IO.
    _needsNativeJoin = true;
    // Timeout the RPC inside this owner body, so the old body settles exactly
    // once. Future.timeout observes late RPC errors without resuming this body.
    () async {
      final reply = await _channel
          .invokeMapMethod<String, dynamic>('readRetainedWalletState', {
            'enrollment': enrollment,
            'store': Uint8List.fromList(storeId),
          })
          .timeout(_timeout);
      final record = reply?['record'], head = reply?['head'];
      if (reply?.length != 2 ||
          record is! Uint8List ||
          record.length != 223 ||
          head is! Uint8List ||
          head.length != 129) {
        throw const FormatException('Retained metadata reply');
      }
      if (_closed) throw StateError('Metadata result revoked');
      _needsNativeJoin =
          false; // Successful native reply already joined its reader.
      return ExperimentalUntrustedRetainedWalletState._(record, head);
    }().then(
      (state) {
        if (identical(_pending, pending)) _pending = null;
        settled.complete(state);
      },
      onError: (Object error, StackTrace trace) {
        if (identical(_pending, pending)) _pending = null;
        settled.completeError(error, trace);
      },
    );
    return pending;
  }

  /// Exact cleanup-only native ACK plus bounded local-body join. Failure keeps
  /// the native-join fence; retry is explicit and never cancels authentication.
  Future<void> retryWalletSelectionCleanup() {
    final existing = _joining;
    if (existing != null) return existing;
    final done = Completer<void>();
    _joining = done.future; // Register before invoking cleanup IO.
    _join().then(
      (_) {
        _joining = null;
        done.complete();
      },
      onError: (Object error, StackTrace trace) {
        _joining = null;
        done.completeError(error, trace);
      },
    );
    return done.future;
  }

  Future<void> _join() async {
    final pending = _pending;
    final ack = _channel
        .invokeMethod<Object?>('retryWalletSelectionCleanup')
        .then<void>((value) {
          if (value != null) {
            throw const FormatException('Metadata cleanup reply');
          }
        });
    await Future.wait<void>([
      ack,
      if (pending != null) pending.then<void>((_) {}, onError: (Object _) {}),
    ], eagerError: true).timeout(_timeout);
    _needsNativeJoin = false;
  }

  Future<void> close() {
    _closed = true;
    return _closing ??= _close();
  }

  Future<void> _close() async {
    try {
      await retryWalletSelectionCleanup();
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}

final class ExperimentalAndroidRootCustody
    implements ExperimentalEnrollmentRootPort {
  ExperimentalAndroidRootCustody({
    MethodChannel? channel,
    Future<void> Function()? waitForForeground,
    this.createEnrollment = false,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _waitForForeground = waitForForeground ?? (() async {});
  static const channelName = 'docsafe.synthetic.root_custody';
  static Future<int?> repairSyntheticOrphans() =>
      const MethodChannel(channelName)
          .invokeMethod<int>('repairSyntheticOrphans');
  final bool createEnrollment;
  String? _enrollmentId;
  Uint8List? _storeId;
  @override
  String? get enrollmentId => _enrollmentId;
  @override
  Uint8List? get storeId =>
      _storeId == null ? null : Uint8List.fromList(_storeId!);
  static Future<List<String>?> listEnrollments() async {
    try {
      return await const MethodChannel(channelName)
          .invokeListMethod<String>('listEnrollments');
    } on PlatformException catch (error) {
      if (error.code == 'storage_format_unsupported') {
        throw const ExperimentalUnsupportedStorageFormat(
          ExperimentalStorageComponent.enrollment,
        );
      }
      rethrow;
    }
  }

  final MethodChannel _channel;
  final Future<void> Function()? _waitForForeground;
  Uint8List? _pendingPlaintext, _authenticatedVault, _enrollmentAttempt;
  bool _publishedTarget = false, _selectionNeedsJoin = false;
  final _selectionBuffers = <Uint8List>{};
  Completer<void>? _selectionSettled;
  ExperimentalWalletSelectionPublicationUncertain? _uncertainSelection;
  static const walletSelectionBytes = 1716;
  static const _cleanupTimeout = Duration(seconds: 6);

  // Register every barrier/error handler immediately, including while the ACK is
  // pending. Timeout ends this attempt only: the exact pending selection and its
  // publication intent remain owned until the original codec callback settles.
  Future<void> _joinCleanup(
    Future<Object?> acknowledgement,
    Iterable<Future<void>?> barriers,
    String replyName,
  ) async {
    final ack = acknowledgement.then<void>((reply) {
      if (reply != null) throw FormatException(replyName);
    });
    await Future.wait<void>([
      ack,
      ...barriers.whereType<Future<void>>(),
    ], eagerError: true).timeout(_cleanupTimeout);
  }

  Future<void>? _cancelling, _closing, _selectionRetrying;
  bool get awaitingAuthentication => _authenticating && !_closed;
  int _generation = 0;
  bool _busy = false, _closed = false, _authenticating = false;
  String? backing;
  void _check() {
    if (_closed) throw StateError('Root custody closed');
  }

  void _begin({
    bool authentication = false,
    bool walletSelection = false,
    bool enrollmentReconciliation = false,
    bool pendingSelectionReconciliation = false,
  }) {
    _check();
    if (_busy ||
        (_pendingSelectionUncertain != null &&
            !pendingSelectionReconciliation) ||
        _cancelling != null ||
        _selectionRetrying != null ||
        (!enrollmentReconciliation &&
            _enrollmentAttempt != null &&
            !_publishedTarget) ||
        (!walletSelection && _selectionNeedsJoin)) {
      throw StateError('Root operation or selection cleanup pending');
    }
    _busy = true;
    _authenticating = authentication;
  }

  void _fresh(int generation) {
    _check();
    if (generation != _generation) throw StateError('Root result revoked');
  }

  Uint8List _vault(Uint8List id) {
    if (id.length != 16 || id.every((x) => x == 0)) {
      throw ArgumentError('Invalid vault');
    }
    return Uint8List.fromList(id);
  }

  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vaultId) async {
    final vault = _vault(vaultId);
    if (root.length != 32) throw ArgumentError('Root bounds');
    _begin(authentication: true);
    final generation = _generation;
    Uint8List? bytes;
    try {
      bytes = Uint8List.fromList(root);
      _pendingPlaintext = bytes;
      final reply = await _channel.invokeMapMethod<String, dynamic>('wrap', {
        'root': bytes,
        'vault': vault,
        if (createEnrollment) 'enroll': true,
      });
      _fresh(generation);
      final envelope = reply?['envelope'], security = reply?['backing'];
      if (envelope is! Uint8List ||
          envelope.length != 100 ||
          !const ['TEE', 'StrongBox', 'hardware'].contains(security)) {
        throw const FormatException('Invalid protected root response');
      }
      await _waitForForeground?.call();
      _fresh(generation);
      if (createEnrollment) {
        final locator = reply?['enrollment'], store = reply?['store'];
        if (locator is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
            store is! Uint8List ||
            store.length != 16 ||
            store.every((b) => b == 0)) {
          throw const FormatException('Invalid enrollment reservation');
        }
        _enrollmentId = locator;
        _storeId = Uint8List.fromList(store);
        _publishedTarget = false;
      }
      _authenticatedVault = Uint8List.fromList(vault);
      backing = security as String;
      return Uint8List.fromList(envelope);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (identical(_pendingPlaintext, bytes)) _pendingPlaintext = null;
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vaultId) async {
    final vault = _vault(vaultId);
    if (envelope.length != 100) throw ArgumentError('Envelope bounds');
    _begin(authentication: true);
    final generation = _generation;
    Uint8List? bytes;
    try {
      final received = await _channel.invokeMethod<Uint8List>('unwrap', {
        'envelope': Uint8List.fromList(envelope),
        'vault': vault,
      });
      // Engine/codec replies can be read-only views. Own a bounded mutable
      // copy; never claim to erase the framework-owned IPC buffer.
      if (received == null || received.length != 32) {
        throw const FormatException('Invalid recovered root');
      }
      bytes = Uint8List.fromList(received);
      _pendingPlaintext = bytes;
      _fresh(generation);
      await _waitForForeground?.call();
      _fresh(generation);
      _authenticatedVault = Uint8List.fromList(vault);
      return Uint8List.fromList(bytes);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (identical(_pendingPlaintext, bytes)) _pendingPlaintext = null;
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<void> publishEnrollment(Uint8List encoded) async {
    if (!createEnrollment ||
        encoded.length != 223 ||
        _enrollmentId == null ||
        _authenticatedVault == null ||
        _enrollmentAttempt != null) {
      throw StateError('No fresh authenticated bounded enrollment to publish');
    }
    _begin();
    final generation = _generation;
    final attempt = Uint8List.fromList(encoded);
    _enrollmentAttempt =
        attempt; // Exact intent separate from the wiped transfer.
    final transfer = Uint8List.fromList(attempt);
    try {
      final reply = await _channel
          .invokeMethod<Object?>('publishEnrollment', {
            'enrollment': _enrollmentId,
            'record': transfer,
          })
          .timeout(_cleanupTimeout);
      _fresh(generation);
      if (reply != null) {
        throw const FormatException('Enrollment publication reply');
      }
      _publishedTarget = true;
    } finally {
      transfer.fillRange(0, transfer.length, 0);
      _busy = false;
      _authenticating = false;
    }
  }

  /// Exact same fresh target/attempt only; native rereads its retained registry.
  /// True is syntax/readback confirmation, not MAC/head verification or adoption.
  /// False means missing publication and never triggers a write/new reservation.
  Future<bool> reconcileEnrollmentPublication(Uint8List expected) async {
    final attempt = _enrollmentAttempt;
    if (!createEnrollment ||
        expected.length != 223 ||
        attempt == null ||
        !_sameSelection(attempt, expected) ||
        _authenticatedVault == null ||
        _enrollmentId == null) {
      throw StateError('No exact live enrollment publication attempt');
    }
    _begin(enrollmentReconciliation: true);
    final generation = _generation;
    try {
      final reply = await _channel
          .invokeMethod<Object?>('reconcileEnrollmentPublication', {
            'enrollment': _enrollmentId,
            'expected': Uint8List.fromList(attempt),
          })
          .timeout(_cleanupTimeout);
      _fresh(generation);
      if (reply is! bool) {
        throw const FormatException('Enrollment reconciliation reply');
      }
      if (reply) _publishedTarget = true;
      return reply;
    } finally {
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator)) {
      throw ArgumentError('Invalid enrollment locator');
    }
    _begin();
    final generation = _generation;
    // A rejected new selection must not leave a previous wallet's store binding
    // available as an implicit fallback. Native published data is untouched.
    _enrollmentId = null;
    _storeId = null;
    _authenticatedVault = null;
    _publishedTarget = false;
    backing = null;
    try {
      final reply = await _channel.invokeMapMethod<String, dynamic>(
        'loadEnrollment',
        {'enrollment': locator},
      );
      _fresh(generation);
      final record = reply?['record'],
          store = reply?['store'],
          security = reply?['backing'];
      if (record is! Uint8List ||
          record.length != 223 ||
          store is! Uint8List ||
          store.length != 16 ||
          store.every((b) => b == 0) ||
          !const ['TEE', 'StrongBox', 'hardware'].contains(security)) {
        throw const FormatException('Invalid loaded enrollment');
      }
      await _waitForForeground?.call();
      _fresh(generation);
      _enrollmentId = locator;
      _storeId = Uint8List.fromList(store);
      _publishedTarget = true;
      backing = security as String;
      return Uint8List.fromList(record);
    } on PlatformException catch (error) {
      _fresh(generation);
      if (error.code == 'storage_format_unsupported') {
        throw const ExperimentalUnsupportedStorageFormat(
          ExperimentalStorageComponent.enrollment,
        );
      }
      rethrow;
    } finally {
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<ExperimentalAndroidCiphertextStore> openStore({required bool create}) {
    _check();
    final enrollment = _enrollmentId, store = _storeId;
    if (_busy ||
        _cancelling != null ||
        _selectionNeedsJoin ||
        (_enrollmentAttempt != null && !_publishedTarget) ||
        enrollment == null ||
        store == null ||
        (create && !createEnrollment)) {
      throw StateError('No active enrolled store binding');
    }
    return ExperimentalAndroidCiphertextStore.openEnrolled(
      enrollment: enrollment,
      storeId: store,
      create: create,
    );
  }

  /// Uses this already-created root reservation only; never publishes/adopts it.
  Future<ExperimentalAndroidCiphertextStore> openMigrationStore(
    ExperimentalAndroidCiphertextStore source,
  ) {
    _check();
    final enrollment = _enrollmentId, store = _storeId;
    if (_busy ||
        _cancelling != null ||
        _selectionNeedsJoin ||
        (_enrollmentAttempt != null && !_publishedTarget) ||
        !createEnrollment ||
        enrollment == null ||
        store == null) {
      throw StateError('No fresh enrolled migration reservation');
    }
    return source.openMigrationTarget(enrollment: enrollment, storeId: store);
  }

  static bool _sameSelection(Uint8List? a, Uint8List? b) {
    if (a == null || b == null) return a == null && b == null;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Uint8List _ownSelection(Uint8List bytes) {
    final copy = Uint8List.fromList(bytes);
    _selectionBuffers.add(copy);
    return copy;
  }

  void _releaseSelection(Uint8List bytes) {
    bytes.fillRange(0, bytes.length, 0);
    _selectionBuffers.remove(bytes);
  }

  Completer<void> _selectionBegin({
    bool pendingSelectionReconciliation = false,
  }) {
    if (_selectionNeedsJoin) {
      throw StateError('Native selection cleanup pending');
    }
    _begin(
      walletSelection: true,
      pendingSelectionReconciliation: pendingSelectionReconciliation,
    );
    final settled = Completer<void>();
    _selectionSettled =
        settled; // Before channel IO or a cancellation callback.
    return settled;
  }

  void _selectionEnd(Completer<void> settled) {
    _busy = false;
    _authenticating = false;
    settled.complete();
    if (identical(_selectionSettled, settled)) _selectionSettled = null;
  }

  ExperimentalPendingWalletSelectionUncertain? _pendingSelectionUncertain;

  /// Cold, untrusted metadata only. After failure first join the SAME custody's
  /// retryWalletSelectionCleanup; never close/cancel root domains for this read.
  Future<Uint8List?> readPendingWalletSelection() async {
    final settled = _selectionBegin(pendingSelectionReconciliation: true),
        generation = _generation;
    Uint8List? owned;
    try {
      _selectionNeedsJoin = true;
      final raw = await _channel
          .invokeMethod<Object?>('readPendingWalletSelection')
          .timeout(_cleanupTimeout);
      if (raw != null && raw is! Uint8List) {
        throw const FormatException('Pending selection reply');
      }
      if (raw is Uint8List) {
        ExperimentalPendingWalletSelection.decode(raw);
        owned = _ownSelection(raw);
      }
      _fresh(generation);
      _selectionNeedsJoin = false;
      final uncertain = _pendingSelectionUncertain;
      // A lost STAGE permits publication only after its exact proposed hint is
      // actually present. Absence/foreign bytes require explicit recovery.
      // For a lost CLEAR, exact absence is the expected completed effect.
      if (uncertain != null && _sameSelection(owned, uncertain._next)) {
        _pendingSelectionUncertain = null;
      }
      return owned == null ? null : Uint8List.fromList(owned);
    } on PlatformException catch (error) {
      if (error.code == 'pending_selection_format_unsupported') {
        throw const ExperimentalUnsupportedPendingWalletSelectionFormat();
      }
      rethrow;
    } finally {
      if (owned != null) _releaseSelection(owned);
      _selectionEnd(settled);
    }
  }

  /// Stage BEFORE enrollment publication, using an authenticated fresh native
  /// reservation and its exact encrypted enrollment record. Still only a hint.
  Future<void> stagePendingWalletSelection({
    required Uint8List next,
    required Uint8List enrollmentRecord,
  }) async {
    final hint = ExperimentalPendingWalletSelection.decode(next);
    if (enrollmentRecord.length != 223 ||
        _publishedTarget ||
        _authenticatedVault == null ||
        _enrollmentId == null ||
        _storeId == null ||
        hint.locator.map((b) => b.toRadixString(16).padLeft(2, '0')).join() !=
            _enrollmentId ||
        !_sameSelection(hint.storeId, _storeId)) {
      throw StateError('No fresh exact pending target');
    }
    return _changePendingWalletSelection(
      next: hint.encode(),
      record: Uint8List.fromList(enrollmentRecord),
    );
  }

  /// Exact byte/op CAS of the review hint only; never deletes a wallet.
  Future<void> clearPendingWalletSelection(Uint8List expected) async {
    final frozen = ExperimentalPendingWalletSelection.decode(expected).encode();
    return _changePendingWalletSelection(expected: frozen);
  }

  Future<void> _changePendingWalletSelection({
    Uint8List? next,
    Uint8List? record,
    Uint8List? expected,
  }) async {
    if (_pendingSelectionUncertain != null) {
      throw StateError('Pending selection needs readback');
    }
    final settled = _selectionBegin(), generation = _generation;
    final attempt = ExperimentalPendingWalletSelectionUncertain._(
      StateError('Pending write outcome unknown'),
      expected,
      next,
    );
    Uint8List? a, b, c;
    var invoked = false;
    try {
      a = expected == null ? null : _ownSelection(expected);
      b = next == null ? null : _ownSelection(next);
      c = record == null ? null : _ownSelection(record);
      _selectionNeedsJoin = true;
      invoked = true;
      final reply = await _channel
          .invokeMethod<Object?>(
            next == null
                ? 'clearPendingWalletSelection'
                : 'stagePendingWalletSelection',
            {
              'expected': a,
              'next': ?b,
              'record': ?c,
            },
          )
          .timeout(_cleanupTimeout);
      _fresh(generation);
      if (reply != null) {
        throw const FormatException('Pending selection mutation reply');
      }
      _selectionNeedsJoin = false;
    } catch (error) {
      if (invoked) {
        final uncertain = ExperimentalPendingWalletSelectionUncertain._(
          error,
          attempt._expected,
          attempt._next,
        );
        _pendingSelectionUncertain = uncertain;
        throw uncertain;
      }
      rethrow;
    } finally {
      if (a != null) _releaseSelection(a);
      if (b != null) _releaseSelection(b);
      if (c != null) _releaseSelection(c);
      _selectionEnd(settled);
    }
  }

  /// Untrusted key-free bytes/null only. Native performs syntax and file bounds,
  /// not MAC verification. After unwrap, authenticate the target enrollment and
  /// selection MAC/expected binding and wallet head before any adoption decision.
  /// Missing selection is null; malformed/unknown versions NEVER become null.
  /// After an error/timeout, ordered readback uses this SAME target port:
  /// `await retryWalletSelectionCleanup(); return readWalletSelection();`
  /// Never close a temporary root port to do this: general root cancellation
  /// affects the native root domain, including a replacement authentication.
  Future<Uint8List?> readWalletSelection() async {
    final settled = _selectionBegin(), generation = _generation;
    Uint8List? ownedReply;
    try {
      _selectionNeedsJoin = true;
      final reply = await _channel
          .invokeMethod<Object?>('readWalletSelection')
          .timeout(_cleanupTimeout);
      if (reply != null &&
          (reply is! Uint8List || reply.length != walletSelectionBytes)) {
        throw const FormatException('Wallet selection reply bounds');
      }
      if (reply is Uint8List) ownedReply = _ownSelection(reply);
      _fresh(generation);
      _selectionNeedsJoin =
          false; // Native joins its exact descriptor before reply.
      final uncertain = _uncertainSelection;
      if (uncertain != null &&
          (_sameSelection(ownedReply, uncertain._attempt.expected) ||
              _sameSelection(ownedReply, uncertain._attempt.next))) {
        _uncertainSelection =
            null; // Exact readback only, still not authentication.
      }
      return ownedReply == null ? null : Uint8List.fromList(ownedReply);
    } on PlatformException catch (error) {
      _fresh(generation);
      if (error.code == 'selection_format_unsupported') {
        throw const FormatException(
          'Unsupported wallet selection; preserve existing wallets',
        );
      }
      rethrow;
    } finally {
      if (ownedReply != null) _releaseSelection(ownedReply);
      _selectionEnd(settled);
    }
  }

  /// Syntax/CAS publication only. Caller must FIRST verify selection MAC, exact
  /// authenticated target enrollment/digest and complete target head. Native also
  /// requires this live authenticated PUBLISHED target; no enrollment is adopted,
  /// deleted or switched here. Every failed/late attempted publication requires
  /// explicit exact readback; this adapter never retries a publication.
  Future<void> publishWalletSelection({
    required Uint8List? expected,
    required Uint8List next,
  }) async {
    if (next.length != walletSelectionBytes ||
        expected != null && expected.length != walletSelectionBytes) {
      throw ArgumentError('Wallet selection record bounds');
    }
    _check();
    if (_uncertainSelection != null) {
      throw StateError('Wallet selection requires reconciliation');
    }
    final enrollment = _enrollmentId,
        store = _storeId,
        vault = _authenticatedVault;
    if (!_publishedTarget ||
        enrollment == null ||
        store == null ||
        vault == null ||
        next
                .sublist(68, 84)
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join() !=
            enrollment ||
        !_sameSelection(Uint8List.sublistView(next, 100, 116), store) ||
        !_sameSelection(Uint8List.sublistView(next, 84, 100), vault)) {
      throw StateError('No exact authenticated published selection target');
    }
    final attempt = _WalletSelectionAttempt(expected, next);
    final settled = _selectionBegin(), generation = _generation;
    Uint8List? a, b;
    var invoked = false;
    try {
      a = expected == null ? null : _ownSelection(expected);
      b = _ownSelection(next);
      _selectionNeedsJoin = true;
      invoked = true;
      final reply = await _channel
          .invokeMethod<Object?>('publishWalletSelection', {
            'expected': a,
            'next': b,
          })
          .timeout(_cleanupTimeout);
      _fresh(generation);
      if (reply != null) {
        throw const FormatException('Wallet selection publication reply');
      }
      _selectionNeedsJoin = false;
    } catch (error) {
      if (invoked) {
        final uncertain = ExperimentalWalletSelectionPublicationUncertain._(
          error,
          attempt,
        );
        _uncertainSelection = uncertain;
        throw uncertain;
      }
      rethrow;
    } finally {
      if (a != null) _releaseSelection(a);
      if (b != null) _releaseSelection(b);
      _selectionEnd(settled);
    }
  }

  /// Exact quiescent-journal cleanup only. Safe to retry through a replacement
  /// Activity/root channel, even after this Dart custody was closed. It does not
  /// cancel or clean the replacement root's authentication, keys, pending request
  /// or stores; an active journal is refused. Uncertain publication still needs
  /// exact readback plus independent MAC/target/head verification afterwards.
  Future<void> retryWalletSelectionCleanup() {
    final existing = _selectionRetrying;
    if (existing != null) return existing;
    final done = Completer<void>();
    _selectionRetrying = done.future;
    final pendingSelection = _selectionSettled?.future;
    () async {
      await _joinCleanup(
        _channel.invokeMethod<Object?>('retryWalletSelectionCleanup'),
        [pendingSelection],
        'Selection cleanup reply',
      );
      _selectionNeedsJoin = false;
    }().then(
      (_) {
        _selectionRetrying = null;
        done.complete();
      },
      onError: (Object error, StackTrace trace) {
        _selectionRetrying = null;
        done.completeError(error, trace);
      },
    );
    return done.future;
  }

  /// General root cancellation retains its existing global native-root-domain
  /// semantics. Adoption must release/join the source STORE before root-port
  /// cleanup/replacement; use the cleanup-only method above for an old journal.
  @override
  Future<void> cancel() {
    _generation++;
    _authenticating = false;
    _pendingPlaintext?.fillRange(0, _pendingPlaintext!.length, 0);
    _authenticatedVault = null;
    for (final bytes in _selectionBuffers) {
      bytes.fillRange(0, bytes.length, 0);
    }
    return _cancelling ??= _cancelNative();
  }

  Future<void> _cancelNative() async {
    final pendingSelection = _selectionSettled?.future;
    final selectionRetry = _selectionRetrying;
    try {
      // Signal native cancellation BEFORE joining captured codec/cleanup replies.
      // A timeout retains all ownership; only this attempt's latch is cleared.
      await _joinCleanup(_channel.invokeMethod<Object?>('cancel'), [
        pendingSelection,
        selectionRetry,
      ], 'Root cancellation reply');
      _selectionNeedsJoin = false;
    } finally {
      _cancelling = null;
    }
  }

  @override
  Future<void> close() {
    _closed = true;
    return _closing ??= _release();
  }

  Future<void> _release() async {
    try {
      await cancel();
      final reply = await _channel
          .invokeMethod<Object?>('cleanup')
          .timeout(_cleanupTimeout);
      if (reply != null) throw const FormatException('Root cleanup reply');
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
