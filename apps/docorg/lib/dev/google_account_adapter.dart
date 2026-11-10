// Official Android SDK adapter only. No web plugin/script, tokens in settings,
// Drive scopes, backend login, cloud permission or vault-key derivation.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in_android/google_sign_in_android.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:vault_core/experimental_account_session.dart';

final class GoogleLoginConfiguration {
  GoogleLoginConfiguration(this.serverClientId) {
    if (serverClientId.length > 256 ||
        serverClientId.trim() != serverClientId ||
        !RegExp(r'^[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$')
            .hasMatch(serverClientId)) {
      throw ArgumentError('Invalid public Google client ID');
    }
  }
  final String serverClientId;
  static GoogleLoginConfiguration? fromEnvironment() {
    // This gate is deliberately false in ordinary builds. Public owned config
    // and live validation are required before changing it for a review build.
    const admitted = bool.fromEnvironment('DOCSAFE_GOOGLE_LOGIN_ADMITTED');
    const client = String.fromEnvironment('DOCSAFE_GOOGLE_SERVER_CLIENT_ID');
    if (!admitted ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    try {
      return GoogleLoginConfiguration(client);
    } catch (_) {
      return null;
    }
  }
}

/// Trusted SDK boundary. Only the real SDK implementation is provided by the
/// app; fictional test ports are never used as a missing-config fallback.
abstract interface class GoogleIdentitySdk {
  Future<void> initialize(String serverClientId);
  Future<String?> authenticate();
  Future<String?> restore();
  Future<void> signOut();
  Stream<String?> get subjectChanges;
}

final class AndroidGoogleIdentitySdk implements GoogleIdentitySdk {
  // The native plugin requires nonoverlapping calls, including across adapter
  // instances. Never start a replacement while a revoked request still joins.
  static bool _requestActive = false;
  Future<T> _request<T>(Future<T> Function() operation) async {
    if (_requestActive) throw StateError('Google request still active');
    _requestActive = true;
    try {
      return await operation();
    } finally {
      _requestActive = false;
    }
  }

  final _sdk = GoogleSignInAndroid();
  final _changes = StreamController<String?>.broadcast(sync: true);
  String? _client;
  Future<void>? _initializing;
  @override
  Future<void> initialize(String client) {
    if (_client != null && _client != client) {
      throw StateError('Google configuration changed');
    }
    _client = client;
    return _initializing ??= _sdk.init(InitParameters(serverClientId: client));
  }

  @override
  Stream<String?> get subjectChanges => _changes.stream;
  Future<String?> _subject(Future<AuthenticationResults?> future) async {
    try {
      final result = await future, subject = result?.user.id;
      _changes.add(subject);
      return subject;
    } on GoogleSignInException catch (error) {
      _changes.add(null);
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    } catch (_) {
      _changes.add(null);
      rethrow;
    }
  }

  @override
  Future<String?> authenticate() => _request(() {
    if (!_sdk.supportsAuthenticate()) {
      throw StateError('Native Google authentication unavailable');
    }
    return _subject(_sdk.authenticate(const AuthenticateParameters()));
  });

  @override
  Future<String?> restore() => _request(() {
    final result = _sdk.attemptLightweightAuthentication(
      const AttemptLightweightAuthenticationParameters(),
    );
    // This official API may show a returning-account chooser. Call only after
    // the user's User action, never as an invisible startup/background task.
    return _subject(result);
  });

  @override
  Future<void> signOut() => _request(() async {
    _changes.add(null);
    await _sdk.signOut(const SignOutParams());
  });
}

final class GoogleAccountAdapter implements ExperimentalManagedAccountAdapter {
  GoogleAccountAdapter({required this.configuration, required this.sdk});
  final GoogleLoginConfiguration configuration;
  final GoogleIdentitySdk sdk;
  Future<void>? _initializing;
  Future<void> _ready() =>
      _initializing ??= sdk.initialize(configuration.serverClientId);
  @override
  ExperimentalAccountProvider get provider =>
      ExperimentalAccountProvider.google;
  ExperimentalAccountIdentity? _identity(String? subject) => subject == null
      ? null
      : ExperimentalAccountIdentity(provider: provider, subject: subject);
  @override
  Stream<ExperimentalAccountIdentity?> get authenticationChanges =>
      sdk.subjectChanges.map(_identity);
  @override
  Future<ExperimentalAccountIdentity?> signIn() async {
    await _ready();
    return _identity(await sdk.authenticate());
  }

  @override
  Future<ExperimentalAccountIdentity?> restore() async {
    await _ready();
    return _identity(await sdk.restore());
  }

  @override
  Future<void> signOut() async {
    await _ready();
    await sdk.signOut();
  }
}

Map<ExperimentalAccountProvider, ExperimentalAccountAdapter>
configuredGoogleAdapters() {
  final configuration = GoogleLoginConfiguration.fromEnvironment();
  if (configuration == null) return const {};
  return {
    ExperimentalAccountProvider.google: GoogleAccountAdapter(
      configuration: configuration,
      sdk: AndroidGoogleIdentitySdk(),
    ),
  };
}
