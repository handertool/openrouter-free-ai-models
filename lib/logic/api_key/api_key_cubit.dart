import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';

import '../../data/gemini/gemini_client.dart';
import '../../data/groq/groq_client.dart';
import '../../data/nvidia/nvidia_client.dart';
import '../../data/models/ai_provider.dart';
import '../../data/openrouter/openrouter_client.dart';
import '../../data/openrouter/openrouter_exception.dart';
import '../../data/storage/api_key_storage.dart';
import '../../data/storage/chat_repository.dart';

enum ApiKeyStatus { checking, missing, validating, ready }

class ApiKeyState extends Equatable {
  const ApiKeyState({
    required this.status,
    this.provider = AiProvider.openRouter,
    this.apiKey,
    this.error,
  });

  final ApiKeyStatus status;
  final AiProvider provider;
  final String? apiKey;
  final String? error;

  /// Display-safe form of the key, e.g. `sk-or-v1-••••••••a1b2`.
  String? get maskedKey =>
      apiKey == null ? null : maskApiKey(apiKey!, provider: provider);

  @override
  List<Object?> get props => [status, provider, apiKey, error];

  // Never let the raw key reach logs (Equatable's toString would include it).
  @override
  String toString() =>
      'ApiKeyState(status: $status, provider: $provider, '
      'apiKey: $maskedKey, error: $error)';
}

String maskApiKey(String key, {AiProvider provider = AiProvider.openRouter}) {
  final prefix = switch (provider) {
    AiProvider.openRouter => 'sk-or-v1-',
    AiProvider.gemini => 'AIza',
    AiProvider.groq => 'gsk_',
    AiProvider.nvidia => 'nvapi-',
  };
  final head = key.startsWith(prefix) ? prefix : '';
  final tail = key.length > head.length + 8
      ? key.substring(key.length - 4)
      : '';
  return '$head••••••••$tail';
}

class ApiKeyCubit extends Cubit<ApiKeyState> {
  ApiKeyCubit({
    required this._storage,
    required this._client,
    this.geminiClient,
    this.groqClient,
    this.nvidiaClient,
    this.settings,
  }) : super(const ApiKeyState(status: ApiKeyStatus.checking));

  final ApiKeyStorage _storage;
  final OpenRouterClient _client;
  final GeminiClient? geminiClient;
  final GroqClient? groqClient;
  final NvidiaClient? nvidiaClient;
  final ChatRepository? settings;
  static const _providerSetting = 'ai_provider';

  Future<void> load() async {
    final savedProvider = await settings?.getSetting(_providerSetting);
    final provider = AiProvider.values.firstWhere(
      (value) => value.name == savedProvider,
      orElse: () => AiProvider.openRouter,
    );
    final key = await _storage.read(provider: provider);
    emit(
      key == null || key.isEmpty
          ? ApiKeyState(status: ApiKeyStatus.missing, provider: provider)
          : ApiKeyState(
              status: ApiKeyStatus.ready,
              provider: provider,
              apiKey: key,
            ),
    );
  }

  Future<void> selectProvider(AiProvider provider) async {
    if (provider == state.provider) return;
    await settings?.setSetting(_providerSetting, provider.name);
    emit(ApiKeyState(status: ApiKeyStatus.checking, provider: provider));
    final key = await _storage.read(provider: provider);
    emit(
      key == null || key.isEmpty
          ? ApiKeyState(status: ApiKeyStatus.missing, provider: provider)
          : ApiKeyState(
              status: ApiKeyStatus.ready,
              provider: provider,
              apiKey: key,
            ),
    );
  }

  Future<void> _validate(String key) async {
    if (state.provider == AiProvider.nvidia) {
      final client = nvidiaClient;
      if (client == null) {
        throw StateError('NVIDIA API key validation is not configured.');
      }
      await client.validateApiKey(key);
      return;
    }
    if (state.provider == AiProvider.gemini) {
      final client = geminiClient;
      if (client == null) {
        throw StateError('Gemini API key validation is not configured.');
      }
      await client.validateApiKey(key);
      return;
    }
    if (state.provider == AiProvider.groq) {
      final client = groqClient;
      if (client == null) {
        throw StateError('Groq API key validation is not configured.');
      }
      await client.validateApiKey(key);
      return;
    }
    await _client.getKeyInfo(key);
  }

  /// Verifies the key against `GET /key` before persisting it.
  Future<void> save(String rawKey) async {
    final key = rawKey.trim();
    final provider = state.provider;
    if (key.isEmpty) {
      emit(
        ApiKeyState(
          status: ApiKeyStatus.missing,
          provider: provider,
          error: 'Enter your ${provider.label} API key.',
        ),
      );
      return;
    }
    emit(ApiKeyState(status: ApiKeyStatus.validating, provider: provider));
    try {
      await _validate(key);
    } on OpenRouterException catch (e) {
      emit(
        ApiKeyState(
          status: ApiKeyStatus.missing,
          provider: provider,
          error: e.friendlyMessage,
        ),
      );
      return;
    } on PlatformException {
      emit(
        ApiKeyState(
          status: ApiKeyStatus.missing,
          provider: provider,
          error: 'Could not verify the API key. Check your connection and try again.',
        ),
      );
      return;
    }
    try {
      await _storage.write(key, provider: provider);
    } on PlatformException {
      emit(
        ApiKeyState(
          status: ApiKeyStatus.missing,
          provider: provider,
          error: 'Could not save the API key to secure storage. Check your device permissions and try again.',
        ),
      );
      return;
    }
    emit(
      ApiKeyState(status: ApiKeyStatus.ready, provider: provider, apiKey: key),
    );
  }

  /// Verifies [rawKey] and swaps it in for the current key. The current key
  /// stays active if verification fails. Returns an error message, or null on
  /// success.
  Future<String?> replace(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) return 'Enter the new ${state.provider.label} API key.';
    if (key == state.apiKey) return 'This key is already in use.';
    try {
      await _validate(key);
    } on OpenRouterException catch (e) {
      return e.friendlyMessage;
    } on PlatformException {
      return 'Could not verify the API key. Check your connection and try again.';
    }
    try {
      await _storage.write(key, provider: state.provider);
    } on PlatformException {
      return 'Could not save the API key to secure storage. Check your device permissions and try again.';
    }
    emit(
      ApiKeyState(
        status: ApiKeyStatus.ready,
        provider: state.provider,
        apiKey: key,
      ),
    );
    return null;
  }

  Future<void> remove() async {
    await _storage.delete(provider: state.provider);
    emit(ApiKeyState(status: ApiKeyStatus.missing, provider: state.provider));
  }
}
