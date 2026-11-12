import 'dart:async';

import 'package:test/test.dart';
import 'package:vault_core/experimental_account_session.dart';

final class Adapter implements ExperimentalManagedAccountAdapter {
  final events = StreamController<ExperimentalAccountIdentity?>.broadcast(
    sync: true,
  );
  Future<ExperimentalAccountIdentity?>? restored;
  Completer<void>? logout;
  int restores = 0, logouts = 0;
  ExperimentalAccountIdentity identity([
    String subject = 'fictional-subject',
  ]) => ExperimentalAccountIdentity(provider: provider, subject: subject);
  @override
  ExperimentalAccountProvider get provider =>
      ExperimentalAccountProvider.google;
  @override
  Stream<ExperimentalAccountIdentity?> get authenticationChanges =>
      events.stream;
  @override
  Future<ExperimentalAccountIdentity?> restore() {
    restores++;
    return restored ?? Future.value(identity());
  }

  @override
  Future<ExperimentalAccountIdentity?> signIn() async => identity();
  @override
  Future<void> signOut() async {
    logouts++;
    await logout?.future;
  }
}

void main() {
  late Adapter adapter;
  late ExperimentalAccountSession account;
  setUp(() {
    adapter = Adapter();
    account = ExperimentalAccountSession();
  });
  tearDown(() async {
    await account.dispose();
    await adapter.events.close();
  });
  test('SDK restoration accepts only a matching provider identity and does not unlock data', () async {
    expect(await account.restore(adapter), ExperimentalSignInOutcome.signedIn);
    expect(account.provider, ExperimentalAccountProvider.google);
    expect(adapter.restores, 1);
    adapter.events.add(adapter.identity());
    expect(account.canAccessProfile, isTrue);
    adapter.events.add(adapter.identity('other-subject'));
    expect(account.canAccessProfile, isFalse);
    expect(account.provider, isNull);
    adapter.events.add(adapter.identity());
    expect(account.canAccessProfile, isFalse);
  });
  test(
    'missing or revoked SDK session never leaves local profile access',
    () async {
      adapter.restored = Future.value(null);
      expect(
        await account.restore(adapter),
        ExperimentalSignInOutcome.cancelled,
      );
      expect(account.canAccessProfile, isFalse);
      adapter.restored = null;
      await account.restore(adapter);
      adapter.events.add(null);
      expect(account.canAccessProfile, isFalse);
    },
  );
  test(
    'late restored identity after clear cannot revive the session',
    () async {
      final delayed = Completer<ExperimentalAccountIdentity?>();
      adapter.restored = delayed.future;
      final result = account.restore(adapter);
      await Future<void>.delayed(Duration.zero);
      account.clearLocalSession();
      delayed.complete(adapter.identity());
      expect(await result, ExperimentalSignInOutcome.superseded);
      expect(account.canAccessProfile, isFalse);
    },
  );
  test('logout clears access immediately and blocks new restoration until SDK logout joins', () async {
    await account.signIn(adapter);
    adapter.logout = Completer<void>();
    final loggedOut = account.signOut();
    expect(account.canAccessProfile, isFalse);
    expect(account.isPending, isTrue);
    await expectLater(account.restore(adapter), throwsStateError);
    expect(account.skipLogin, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(adapter.logouts, 1);
    adapter.logout!.complete();
    await loggedOut;
    expect(account.isPending, isFalse);
    expect(account.canAccessProfile, isFalse);
  });
  test(
    'provider observer errors and closure revoke rather than restore access',
    () async {
      await account.signIn(adapter);
      adapter.events.addError(StateError('Fictional SDK failure'));
      expect(account.canAccessProfile, isFalse);
      await account.restore(adapter);
      await adapter.events.close();
      expect(account.canAccessProfile, isFalse);
    },
  );
  test(
    'observer revocation during final pending notification reports superseded',
    () async {
      account.addListener(() {
        if (!account.isPending && account.canAccessProfile)
          account.clearLocalSession();
      });
      expect(
        await account.restore(adapter),
        ExperimentalSignInOutcome.superseded,
      );
      expect(account.canAccessProfile, isFalse);
    },
  );
  test(
    'disposed account refuses SDK restoration without starting it',
    () async {
      await account.dispose();
      await expectLater(account.restore(adapter), throwsStateError);
      expect(adapter.restores, 0);
    },
  );
  test('disposal joins pending SDK restoration while its late result stays revoked', () async {
    final delayed = Completer<ExperimentalAccountIdentity?>();
    adapter.restored = delayed.future;
    final restoring = account.restore(adapter);
    await Future<void>.delayed(Duration.zero);
    var joined = false;
    final disposed = account.dispose().then((_) => joined = true);
    await Future<void>.delayed(Duration.zero);
    expect(joined, isFalse);
    expect(account.canAccessProfile, isFalse);
    delayed.complete(adapter.identity());
    await disposed;
    expect(await restoring, ExperimentalSignInOutcome.superseded);
    expect(account.canAccessProfile, isFalse);
  });
}
