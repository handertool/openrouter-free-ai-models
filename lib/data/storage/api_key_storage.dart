import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/ai_provider.dart';

/// Persists the user's OpenRouter API key in the Android Keystore-backed
/// secure storage. The key is never bundled with the app.
class ApiKeyStorage {
  ApiKeyStorage({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  static const _openRouterKey = 'openrouter_api_key';
  static const _geminiKey = 'gemini_api_key';
  static const _groqKey = 'groq_api_key';

  final FlutterSecureStorage _storage;

  String _key(AiProvider provider) => switch (provider) {
    AiProvider.openRouter => _openRouterKey,
    AiProvider.gemini => _geminiKey,
    AiProvider.groq => _groqKey,
    AiProvider.nvidia => 'nvidia_api_key',
  };

  Future<String?> read({AiProvider provider = AiProvider.openRouter}) =>
      _storage.read(key: _key(provider));

  Future<void> write(
    String apiKey, {
    AiProvider provider = AiProvider.openRouter,
  }) => _storage.write(key: _key(provider), value: apiKey);

  Future<void> delete({AiProvider provider = AiProvider.openRouter}) =>
      _storage.delete(key: _key(provider));
}
