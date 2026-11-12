import 'dart:async';

import 'package:test/test.dart';
import 'package:vault_core/experimental_account_session.dart';

final class _RecordingAdapter implements ExperimentalAccountAdapter {
  bool called = false;
  @override
  ExperimentalAccountProvider get provider =>
      ExperimentalAccountProvider.google;
  @override
  Future<ExperimentalAccountIdentity?> signIn() async {
    called = true;
    return ExperimentalAccountIdentity(
      provider: provider,
      subject: 'synthetic-subject',
    );
  }
}

final class _FakeAdapter implements ExperimentalAccountAdapter {
  _FakeAdapter(this.provider, this.result);
  @override
  final ExperimentalAccountProvider provider;
  final Future<ExperimentalAccountIdentity?> result;
  @override
  Future<ExperimentalAccountIdentity?> signIn() => result;
}

void main() {
  test(
    'skip login grants local profile mode without provider identity',
    () async {
      final session = ExperimentalAccountSession();
      session.skipLogin();
      expect(session.canAccessProfile, isTrue);
      expect(session.isLocalOnly, isTrue);
      expect(session.isSignedIn, isFalse);
      expect(session.provider, isNull);
      await expectLater(session.signIn(_RecordingAdapter()), throwsStateError);
      await session.signOut();
      expect(session.canAccessProfile, isFalse);
      expect(session.isLocalOnly, isFalse);
      await session.signIn(_RecordingAdapter());
      expect(session.isSignedIn, isTrue);
      expect(session.isLocalOnly, isFalse);
      expect(session.skipLogin, throwsStateError);
      await session.dispose();
    },
  );
  test(
    'skip cannot supersede pending consent, revocation or disposal',
    () async {
      final session = ExperimentalAccountSession();
      final result = Completer<ExperimentalAccountIdentity?>();
      final pending = session.signIn(
        _FakeAdapter(ExperimentalAccountProvider.google, result.future),
      );
      expect(session.skipLogin, throwsStateError);
      session.clearLocalSession();
      expect(session.skipLogin, throwsStateError);
      result.complete(null);
      await pending;
      session.skipLogin();
      session.clearLocalSession();
      expect(session.canAccessProfile, isFalse);
      await session.dispose();
      expect(session.skipLogin, throwsStateError);
    },
  );
  test('reentrant observer revocation cannot start or accept a superseded provider flow', () async {
    for (final beforeProvider in [true, false]) {
      final session = ExperimentalAccountSession();
      var revoked = false;
      session.addListener(() {
        if (!revoked &&
            (beforeProvider ? session.isPending : session.canAccessProfile)) {
          revoked = true;
          session.clearLocalSession();
        }
      });
      final adapter = _RecordingAdapter();
      expect(
        await session.signIn(adapter),
        ExperimentalSignInOutcome.superseded,
      );
      expect(adapter.called, !beforeProvider);
      expect(session.canAccessProfile, isFalse);
      expect(session.isPending, isFalse);
    }
  });
  test('account clearing synchronously notifies observers even if another observer fails', () async {
    final session = ExperimentalAccountSession();
    var cleared = false;
    session.addListener(() => throw StateError('Synthetic observer failure'));
    session.addListener(() {
      if (!session.canAccessProfile) cleared = true;
    });
    await session.signIn(
      _FakeAdapter(
        ExperimentalAccountProvider.google,
        Future.value(
          ExperimentalAccountIdentity(
            provider: ExperimentalAccountProvider.google,
            subject: 'synthetic-subject',
          ),
        ),
      ),
    );
    cleared = false;
    session.clearLocalSession();
    expect(cleared, isTrue);
    expect(session.canAccessProfile, isFalse);
    expect(session.provider, isNull);
  });
  test('late provider errors after session clear are superseded', () async {
    final session = ExperimentalAccountSession();
    final pending = Completer<ExperimentalAccountIdentity?>();
    final signingIn = session.signIn(
      _FakeAdapter(ExperimentalAccountProvider.apple, pending.future),
    );
    session.clearLocalSession();
    pending.completeError(StateError('stale provider failure'));
    expect(await signingIn, ExperimentalSignInOutcome.superseded);
    expect(session.canAccessProfile, isFalse);
    expect(session.isPending, isFalse);
  });
  ExperimentalAccountIdentity identity(ExperimentalAccountProvider provider) =>
      ExperimentalAccountIdentity(
        provider: provider,
        subject: 'synthetic-subject',
      );

  test(
    'profile access requires a successful matching provider result',
    () async {
      final session = ExperimentalAccountSession();
      expect(session.canAccessProfile, isFalse);
      final cancelled = _FakeAdapter(
        ExperimentalAccountProvider.google,
        Future.value(null),
      );
      expect(
        await session.signIn(cancelled),
        ExperimentalSignInOutcome.cancelled,
      );
      expect(session.canAccessProfile, isFalse);
      final mismatch = _FakeAdapter(
        ExperimentalAccountProvider.google,
        Future.value(identity(ExperimentalAccountProvider.apple)),
      );
      await expectLater(session.signIn(mismatch), throwsStateError);
      expect(session.canAccessProfile, isFalse);
      final valid = _FakeAdapter(
        ExperimentalAccountProvider.apple,
        Future.value(identity(ExperimentalAccountProvider.apple)),
      );
      expect(await session.signIn(valid), ExperimentalSignInOutcome.signedIn);
      expect(session.canAccessProfile, isTrue);
      expect(session.provider, ExperimentalAccountProvider.apple);
      session.clearLocalSession();
      expect(session.canAccessProfile, isFalse);
    },
  );

  test(
    'late provider result cannot restore profile access after session clear',
    () async {
      final session = ExperimentalAccountSession();
      final pending = Completer<ExperimentalAccountIdentity?>();
      final adapter = _FakeAdapter(
        ExperimentalAccountProvider.google,
        pending.future,
      );
      final signingIn = session.signIn(adapter);
      await expectLater(session.signIn(adapter), throwsStateError);
      session.clearLocalSession();
      pending.complete(identity(ExperimentalAccountProvider.google));
      expect(await signingIn, ExperimentalSignInOutcome.superseded);
      expect(session.canAccessProfile, isFalse);
      expect(session.isPending, isFalse);
    },
  );

  test(
    'provider errors and invalid subjects do not grant profile access',
    () async {
      final session = ExperimentalAccountSession();
      final adapter = _FakeAdapter(
        ExperimentalAccountProvider.google,
        Future.error(StateError('failed')),
      );
      await expectLater(session.signIn(adapter), throwsStateError);
      expect(session.canAccessProfile, isFalse);
      expect(
        () => ExperimentalAccountIdentity(
          provider: ExperimentalAccountProvider.google,
          subject: ' ',
        ),
        throwsArgumentError,
      );
    },
  );
}
