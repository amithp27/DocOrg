import 'package:docorg/dev/device_preferences.dart';
import 'package:docorg/dev/reminder_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DocSafeDevicePreferences.channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DocSafeReminderNotifications.channel, null);
  });
  test(
    'unknown or malformed language hints and nonboolean replies fail closed',
    () async {
      final calls = <MethodCall>[];
      Object? response = 'unknown';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DocSafeDevicePreferences.channel, (
            call,
          ) async {
            calls.add(call);
            return response;
          });
      expect(await DocSafeDevicePreferences.readLanguageHint(), isNull);
      response = {'language': 'en'};
      expect(await DocSafeDevicePreferences.readLanguageHint(), isNull);
      response = 'ur';
      expect(await DocSafeDevicePreferences.readLanguageHint(), 'ur');
      response = 'true';
      expect(await DocSafeDevicePreferences.openAppSettings(), isFalse);
      final count = calls.length;
      expect(await DocSafeDevicePreferences.saveLanguageHint('xx'), isFalse);
      expect(calls.length, count);
    },
  );
  test('notification adapter never guesses permission on missing or malformed reply', () async {
    expect(await DocSafeReminderNotifications.permissionGranted(), isFalse);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DocSafeReminderNotifications.channel,
          (_) async => 1,
        );
    expect(await DocSafeReminderNotifications.requestPermission(), isFalse);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DocSafeReminderNotifications.channel,
          (_) async => throw PlatformException(code: 'denied'),
        );
    expect(await DocSafeReminderNotifications.clearSchedule(), isFalse);
  });
}
