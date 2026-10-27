import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/openrouter/openrouter_client.dart';
import '../../data/openrouter/openrouter_exception.dart';
import '../../data/storage/api_key_storage.dart';

enum ApiKeyStatus { checking, missing, validating, ready }

class ApiKeyState extends Equatable {
  const ApiKeyState({required this.status, this.apiKey, this.error});

  final ApiKeyStatus status;
  final String? apiKey;
  final String? error;

  /// Display-safe form of the key, e.g. `sk-or-v1-••••••••a1b2`.
  String? get maskedKey => apiKey == null ? null : maskApiKey(apiKey!);

  @override
  List<Object?> get props => [status, apiKey, error];

  // Never let the raw key reach logs (Equatable's toString would include it).
  @override
  String toString() =>
      'ApiKeyState(status: $status, apiKey: $maskedKey, error: $error)';
}

String maskApiKey(String key) {
  const prefix = 'sk-or-v1-';
  final head = key.startsWith(prefix) ? prefix : '';
  final tail = key.length > head.length + 8
      ? key.substring(key.length - 4)
      : '';
  return '$head••••••••$tail';
}

class ApiKeyCubit extends Cubit<ApiKeyState> {
  ApiKeyCubit({required this._storage, required this._client})
    : super(const ApiKeyState(status: ApiKeyStatus.checking));

  final ApiKeyStorage _storage;
  final OpenRouterClient _client;

  Future<void> load() async {
    final key = await _storage.read();
    emit(
      key == null || key.isEmpty
          ? const ApiKeyState(status: ApiKeyStatus.missing)
          : ApiKeyState(status: ApiKeyStatus.ready, apiKey: key),
    );
  }

  /// Verifies the key against `GET /key` before persisting it.
  Future<void> save(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) {
      emit(
        const ApiKeyState(
          status: ApiKeyStatus.missing,
          error: 'Enter your OpenRouter API key.',
        ),
      );
      return;
    }
    emit(const ApiKeyState(status: ApiKeyStatus.validating));
    try {
      await _client.getKeyInfo(key);
      await _storage.write(key);
      emit(ApiKeyState(status: ApiKeyStatus.ready, apiKey: key));
    } on OpenRouterException catch (e) {
      emit(ApiKeyState(status: ApiKeyStatus.missing, error: e.friendlyMessage));
    }
  }

  /// Verifies [rawKey] and swaps it in for the current key. The current key
  /// stays active if verification fails. Returns an error message, or null on
  /// success.
  Future<String?> replace(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) return 'Enter the new API key.';
    if (key == state.apiKey) return 'This key is already in use.';
    try {
      await _client.getKeyInfo(key);
    } on OpenRouterException catch (e) {
      return e.friendlyMessage;
    }
    await _storage.write(key);
    emit(ApiKeyState(status: ApiKeyStatus.ready, apiKey: key));
    return null;
  }

  Future<void> remove() async {
    await _storage.delete();
    emit(const ApiKeyState(status: ApiKeyStatus.missing));
  }
}
