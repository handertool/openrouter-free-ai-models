import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final previousPlatform = debugDefaultTargetPlatformOverride;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = previousPlatform;
  });

  test(
    'uses the legacy keychain on macOS without a sharing entitlement',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      Map<String, String>? writtenOptions;
      messenger.setMockMethodCallHandler(channel, (call) async {
        writtenOptions = Map<String, String>.from(
          (call.arguments as Map)['options'] as Map,
        );
        return null;
      });

      await ApiKeyStorage().write('test-key');

      expect(writtenOptions?['usesDataProtectionKeychain'], 'false');
    },
  );
}
