import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Only nonsecret device hints and explicit settings navigation. Wallet/user
/// preferences remain encrypted; this adapter never receives document content.
class DocSafeDevicePreferences {
  static const languageCodes = {
    'en',
    'hi',
    'ml',
    'ta',
    'kn',
    'as',
    'bn',
    'gu',
    'ur',
  };
  static const channel = MethodChannel(
    'docsafe.experimental.device_preferences',
  );
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<String?> readLanguageHint() async {
    if (!supported) return null;
    try {
      final value = await channel.invokeMethod<Object?>('readLanguage');
      return value is String && languageCodes.contains(value) ? value : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> saveLanguageHint(String code) async {
    if (!supported || !languageCodes.contains(code)) return false;
    try {
      return await channel.invokeMethod<Object?>('writeLanguage', code) == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> openAppSettings() async {
    if (!supported) return false;
    try {
      return await channel.invokeMethod<Object?>('openAppSettings') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
