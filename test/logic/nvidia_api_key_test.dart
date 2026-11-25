import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/nvidia/nvidia_client.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/logic/api_key/api_key_cubit.dart';

import '../helpers/fakes.dart';

class _AcceptingNvidiaClient extends NvidiaClient {
  @override
  Future<void> validateApiKey(String apiKey) async {}
}

class _FailingWriteApiKeyStorage extends ApiKeyStorage {
  @override
  Future<void> write(
    String apiKey, {
    AiProvider provider = AiProvider.openRouter,
  }) async {
    throw PlatformException(code: 'keychain', message: 'Access denied');
  }
}

void main() {
  test(
    'keychain write failure exits validating state and reports an error',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = InMemoryChatRepository()
        ..settings['ai_provider'] = 'nvidia';
      final cubit = ApiKeyCubit(
        storage: _FailingWriteApiKeyStorage(),
        client: FakeOpenRouterClient(),
        nvidiaClient: _AcceptingNvidiaClient(),
        settings: settings,
      );
      await cubit.load();

      await cubit.save('nvapi-authorized-test-key');

      expect(cubit.state.status, ApiKeyStatus.missing);
      expect(cubit.state.error, contains('secure storage'));
      await cubit.close();
    },
  );

  test('failed NVIDIA verification never saves or replaces a key', () async {
    FlutterSecureStorage.setMockInitialValues({
      'nvidia_api_key': 'nvapi-existing-sensitive-key',
      'openrouter_api_key': 'openrouter-key',
    });
    final settings = InMemoryChatRepository();
    settings.settings['ai_provider'] = 'nvidia';
    final storage = ApiKeyStorage();
    final cubit = ApiKeyCubit(
      storage: storage,
      client: FakeOpenRouterClient(),
      nvidiaClient: NvidiaClient(
        clientFactory: () => MockClient(
          (request) async => request.method == 'GET'
              ? http.Response(
                  '{"data":[{"id":"meta/llama-3.1-8b-instruct"}]}',
                  200,
                )
              : http.Response('{"error":{"message":"Invalid key"}}', 401),
        ),
      ),
      settings: settings,
    );
    await cubit.load();
    expect(cubit.state.toString(), isNot(contains('existing-sensitive')));
    expect(await cubit.replace('invalid-new-key'), isNotNull);
    expect(
      await storage.read(provider: AiProvider.nvidia),
      'nvapi-existing-sensitive-key',
    );
    expect(await storage.read(), 'openrouter-key');
    await cubit.remove();
    await cubit.save('invalid-new-key');
    expect(cubit.state.status, ApiKeyStatus.missing);
    expect(cubit.state.error, isNotNull);
    expect(await storage.read(provider: AiProvider.nvidia), isNull);
    await cubit.close();
  });
}
