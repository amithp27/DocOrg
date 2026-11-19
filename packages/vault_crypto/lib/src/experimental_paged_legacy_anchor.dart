part of '../experimental_wallet_catalog.dart';

/// An authenticated legacy closure under the SAME wallet root, exact key
/// session and source capability. Not a preservation or publication capability.
final class ExperimentalVerifiedLegacyAnchor {
  ExperimentalVerifiedLegacyAnchor._(
    this._session,
    this._source,
    Uint8List head,
    List<ExperimentalPagedClosureObject> objects,
    this._snapshots,
    this._roles,
    this._latestRecovery,
  ) : _head = Uint8List.fromList(head),
      objects = List.unmodifiable(objects);
  final ExperimentalPagedWalletSession _session;
  final ExperimentalCiphertextSource _source;
  final Uint8List _head;
  final List<ExperimentalPagedClosureObject> objects;
  final Set<String> _snapshots;
  final Map<String, String> _roles;
  final List<ExperimentalRecoveryRegistration> _latestRecovery;
  int get snapshotCount {
    _session._checkActive();
    return _snapshots.length;
  }

  Uint8List get head {
    _session._checkActive();
    return Uint8List.fromList(_head);
  }
}

final class ExperimentalPagedLegacyCleanupRequired implements Exception {
  ExperimentalPagedLegacyCleanupRequired._(this._owners, this.cause);
  final _LegacyOwners _owners;
  final Object cause;
  void retryClose() => _owners.close();
  @override
  String toString() => 'Mixed history verification requires cleanup';
}

final class _LegacyOwners {
  final _closers = <void Function()>[];
  bool _closing = false;
  void close() {
    if (_closing) return;
    _closing = true;
    Object? error;
    StackTrace? trace;
    final pending = <void Function()>[];
    for (final closer in _closers.toList()) {
      try {
        closer();
      } catch (e, s) {
        pending.add(closer);
        error ??= e;
        trace ??= s;
      }
    }
    _closers
      ..clear()
      ..addAll(pending);
    _closing = false;
    if (error != null) Error.throwWithStackTrace(error, trace!);
  }
}

extension ExperimentalPagedLegacyOperations on ExperimentalPagedWalletSession {
  void _requireLegacyAnchor(
    ExperimentalVerifiedLegacyAnchor anchor,
    Uint8List head, {
    ExperimentalCiphertextSource? source,
  }) {
    _checkActive();
    if (!identical(anchor._session, this) ||
        head.length != anchor._head.length ||
        !_sodium.memcmp(head, anchor._head) ||
        (source != null && !identical(anchor._source, source)))
      throw StateError('Foreign legacy anchor');
  }

  /// Borrows root only for this operation. Legacy history retains its existing
  /// conservative bounds and missing-history refusal. Source lease is external.
  Future<ExperimentalVerifiedLegacyAnchor> verifyLegacyAnchor({
    required SecureKey rootKey,
    required Uint8List head,
    required ExperimentalCiphertextSource source,
    required void Function() checkCurrent,
    void Function(void Function()? revoke)? registerKeyRevocation,
    void Function(Future<void> Function() close, bool retain)? registerVerificationCleanup,
  }) async {
    _checkActive();
    if (rootKey.length != 32 || head.length != 129 || head[4] != 1)
      throw ArgumentError('Legacy anchor bounds');
    final frozen = Uint8List.fromList(head), owners = _LegacyOwners();
    var revoked = false;
    final previous = source.onRevoked;
    void invalidate() {
      revoked = true;
      try {
        owners.close();
      } catch (error) {
        throw ExperimentalPagedLegacyCleanupRequired._(owners, error);
      }
    }

    void onSourceRevoked() {
      Object? failure;
      try {
        invalidate();
      } catch (error) {
        failure = error;
      }
      try {
        previous?.call();
      } catch (error) {
        failure ??= error;
      }
      if (failure != null) throw failure;
    }

    void check() {
      if (revoked) throw StateError('Legacy anchor revoked');
      _checkActive();
      checkCurrent();
      if (revoked) throw StateError('Legacy anchor revoked');
      _checkActive();
    }

    Object? failure;
    try {
      source.onRevoked = onSourceRevoked;
      registerKeyRevocation?.call(invalidate);
      check();
      // Prove the borrowed legacy root derives this exact paged head key. No
      // existing objects are written and no challenge material leaves this call.
      final probe = ExperimentalPagedManifestCipher.open(
        sodium: _sodium,
        rootKey: rootKey,
        vaultId: _vault,
      );
      owners._closers.add(probe.close);
      check();
      final challenge = sealManifest(
        _sodium.randombytes.buf(16),
        ExperimentalPagedManifest.root(
          snapshotId: _sodium.randombytes.buf(16),
          createdAtUtc: DateTime.utc(1970),
          recordCount: 0,
          references: [],
        ),
      );
      probe.openHead(sealHead(challenge));
      owners.close();
      check();
      void Function()? legacyRevoke;
      final cut = await verifyExperimentalRetainedHistory(
        sodium: _sodium,
        rootKey: rootKey,
        vaultId: _vault,
        head: frozen,
        readObject: source.readObject,
        checkActive: check,
        registerVerificationCleanup: registerVerificationCleanup,
        registerKeyRevocation: (callback) {
          if (callback != null) {
            legacyRevoke = callback;
            owners._closers.add(callback);
          } else if (legacyRevoke != null) {
            owners._closers.remove(legacyRevoke);
            legacyRevoke = null;
          }
        },
      );
      check();
      final objects = <String, ExperimentalPagedClosureObject>{},
          roles = <String, String>{},
          snapshots = <String>{};
      List<ExperimentalRecoveryRegistration>? latest;
      void role(String id, String value) {
        final old = roles[id];
        if (old != null && old != value)
          throw const FormatException('Legacy identity role collision');
        roles[id] = value;
      }

      void add(ExperimentalPagedClosureObject object) {
        final id = _hex(object._id);
        role(id, 'object:${object.kind.wire}');
        final old = objects[id];
        if (old != null &&
            (old.kind != object.kind ||
                old.ciphertextBytes != object.ciphertextBytes ||
                !_sodium.memcmp(old._digest, object._digest)))
          throw const FormatException('Legacy closure conflict');
        objects[id] = object;
      }

      for (final retained in cut.snapshots) {
        check();
        final keys = ExperimentalWalletCatalogSession.open(
          sodium: _sodium,
          rootKey: rootKey,
          vaultId: _vault,
        );
        owners._closers.add(keys.close);
        check();
        final authenticated = keys.openHead(retained.head),
            catalog = retained.catalog;
        final opened = keys.openCatalog(authenticated, catalog);
        check();
        final snapshot = _hex(authenticated.snapshotId);
        if (!snapshots.add(snapshot))
          throw const FormatException('Repeated legacy snapshot');
        role(snapshot, 'snapshot');
        add(
          ExperimentalPagedClosureObject._(
            ExperimentalPagedClosureKind.legacyCatalog,
            authenticated.catalogId,
            catalog.length,
            _sodium.crypto.genericHash.call(message: catalog, outLen: 32),
          ),
        );
        for (final doc in keys.documents(opened))
          role(_hex(doc.documentId), 'document');
        final recovery =
            keys.recovery(opened)?.entries ??
            const <ExperimentalRecoveryRegistration>[];
        latest ??= List.unmodifiable(recovery);
        for (final entry in recovery) {
          final actual = await _readPage(
            entry.envelopeId,
            entry.recoveryEnvelope.length,
            source.readObject,
          );
          check();
          if (!_sodium.memcmp(actual, entry.recoveryEnvelope))
            throw const FormatException('Retained recovery object differs');
          add(
            ExperimentalPagedClosureObject._(
              ExperimentalPagedClosureKind.envelope,
              entry.envelopeId,
              actual.length,
              entry.digest,
            ),
          );
        }
        keys.close();
        owners._closers.remove(keys.close);
      }
      for (final payload in cut.payloads)
        add(
          ExperimentalPagedClosureObject._(
            ExperimentalPagedClosureKind.payload,
            payload.id,
            payload.length,
            payload.digest,
          ),
        );
      check();
      return ExperimentalVerifiedLegacyAnchor._(
        this,
        source,
        frozen,
        objects.values.toList(),
        Set.unmodifiable(snapshots),
        Map.unmodifiable(roles),
        latest ?? const [],
      );
    } catch (error) {
      // Partial open failures are independent owners, even when later cleanup
      // replaces the operation error with a mixed-history cleanup exception.
      if (error is ExperimentalPagedOpeningCleanupRequired)
        owners._closers.add(error.retryClose);
      if (error is ExperimentalCatalogOpeningCleanupRequired)
        owners._closers.add(error.retryClose);
      failure = error;
      rethrow;
    } finally {
      try {
        owners.close();
        registerKeyRevocation?.call(null);
      } catch (error) {
        throw ExperimentalPagedLegacyCleanupRequired._(
          owners,
          failure ?? error,
        );
      } finally {
        if (identical(source.onRevoked, onSourceRevoked))
          source.onRevoked = previous;
      }
    }
  }
}
