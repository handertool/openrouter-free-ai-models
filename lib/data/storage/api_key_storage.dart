import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the user's OpenRouter API key in the Android Keystore-backed
/// secure storage. The key is never bundled with the app.
class ApiKeyStorage {
  ApiKeyStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'openrouter_api_key';

  final FlutterSecureStorage _storage;

  Future<String?> read() => _storage.read(key: _key);

  Future<void> write(String apiKey) => _storage.write(key: _key, value: apiKey);

  Future<void> delete() => _storage.delete(key: _key);
}
