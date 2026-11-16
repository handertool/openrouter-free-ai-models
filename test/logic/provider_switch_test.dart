import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/gemini/gemini_client.dart';
import 'package:openrouter_free_ai_models/data/groq/groq_client.dart';
import 'package:openrouter_free_ai_models/data/nvidia/nvidia_client.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_client.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/ui/api_key_screen.dart';
import 'package:openrouter_free_ai_models/ui/model_picker_sheet.dart';

import '../helpers/fakes.dart';

class _FakeGeminiClient extends GeminiClient {
  @override
  Future<void> validateApiKey(String apiKey) async {}

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async => const [
    AiModel(id: 'gemini-3.8-flash', name: 'Gemini 3.8 Flash'),
  ];

  @override
  Stream<ChatChunk> streamChat({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    bool liveData = false,
    String? systemContext,
    int? maxOutputTokens,
  }) => Stream.value(ChatChunk(content: 'Gemini reply', model: model));
}

class _FakeGroqClient extends GroqClient {
  @override
  Future<void> validateApiKey(String apiKey) async {}

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async => const [
    AiModel(
      id: 'llama-3.3-70b-versatile',
      name: 'Llama 3.3 70B',
      contextLength: 131072,
      maxCompletionTokens: 32768,
      supportedParameters: [],
    ),
  ];

  @override
  Stream<ChatChunk> streamChat({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    bool liveData = false,
    String? systemContext,
    int? maxOutputTokens,
  }) => Stream.value(ChatChunk(content: 'Groq reply', model: model));
}

class _FakeNvidiaClient extends NvidiaClient {
  @override
  Future<void> validateApiKey(String apiKey) async {}

  @override
  Future<List<AiModel>> listFreeModels({String? apiKey}) async => const [
    AiModel(id: 'meta/llama-3.1-8b-instruct', name: 'NVIDIA Llama'),
  ];

  @override
  Stream<ChatChunk> streamChat({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    bool liveData = false,
    String? systemContext,
    int? maxOutputTokens,
  }) => Stream.value(ChatChunk(content: 'NVIDIA reply', model: model));
}

void main() {
  void disableAnimations(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  testWidgets('NVIDIA key setup and chat remain isolated from OpenRouter', (
    tester,
  ) async {
    disableAnimations(tester);
    final repository = InMemoryChatRepository();
    FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'sk-1'});
    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: testModels),
        nvidiaClient: _FakeNvidiaClient(),
        keyStorage: ApiKeyStorage(),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('NVIDIA'));
    await tester.pumpAndSettle();
    expect(find.text('Connect NVIDIA'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('apiKeyField')), 'nvapi-test');
    await tester.ensureVisible(find.text('Verify & save'));
    await tester.tap(find.text('Verify & save'));
    await tester.pumpAndSettle();
    expect(
      await ApiKeyStorage().read(provider: AiProvider.nvidia),
      'nvapi-test',
    );
    expect(await ApiKeyStorage().read(), 'sk-1');
    await tester.enterText(find.byKey(const Key('composerField')), 'Hello');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(find.text('NVIDIA reply'), findsOneWidget);
    expect(repository.conversationsById.keys.single, startsWith('nvidia:'));
    await tester.tap(find.text('OpenRouter').first);
    await tester.pumpAndSettle();
    expect(find.text('NVIDIA reply'), findsNothing);
    expect(repository.conversationsById, hasLength(1));
  });

  testWidgets(
    'switches provider, shows Gemini models and sends through Gemini',
    (tester) async {
      disableAnimations(tester);
      final repository = InMemoryChatRepository();
      final openRouter = FakeOpenRouterClient(models: testModels);
      FlutterSecureStorage.setMockInitialValues({
        'openrouter_api_key': 'sk-1',
        'gemini_api_key': 'AIza-test',
      });

      await tester.pumpWidget(
        FreeChatApp(
          client: openRouter,
          geminiClient: _FakeGeminiClient(),
          keyStorage: ApiKeyStorage(),
          repository: repository,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gemini'));
      await tester.pumpAndSettle();

      expect(find.byType(ApiKeyScreen), findsNothing);
      expect(find.byKey(const Key('composerField')), findsOneWidget);
      await tester.tap(find.byKey(const Key('modelButton')));
      await tester.pumpAndSettle();
      expect(find.byType(ModelPickerSheet), findsOneWidget);
      expect(find.text('Gemini 3.8 Flash'), findsWidgets);
      await tester.tap(find.text('Gemini 3.8 Flash').last);
      await tester.pumpAndSettle();
      expect(find.text('47/50'), findsNothing);

      await tester.enterText(find.byKey(const Key('composerField')), 'Hello');
      await tester.tap(find.byKey(const Key('sendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Gemini reply'), findsOneWidget);
      expect(repository.conversationsById, hasLength(1));
      expect(repository.conversationsById.keys.single, startsWith('gemini:'));
    },
  );

  testWidgets('prompts for a Gemini key when switching without one', (
    tester,
  ) async {
    disableAnimations(tester);
    FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'sk-1'});
    final repository = InMemoryChatRepository();
    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: testModels),
        geminiClient: _FakeGeminiClient(),
        keyStorage: ApiKeyStorage(),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gemini'));
    await tester.pumpAndSettle();

    expect(find.byType(ApiKeyScreen), findsOneWidget);
    expect(find.text('Connect Gemini'), findsOneWidget);
    expect(find.text('View Gemini limits'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('apiKeyField')), 'AIza-new');
    await tester.ensureVisible(find.text('Verify & save'));
    await tester.tap(find.text('Verify & save'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('composerField')), findsOneWidget);
    expect(await ApiKeyStorage().read(provider: AiProvider.gemini), 'AIza-new');
    expect(await ApiKeyStorage().read(), 'sk-1');
    expect(await repository.getSetting('ai_provider'), 'gemini');
  });

  testWidgets('switches to Groq and sends through the Groq client', (
    tester,
  ) async {
    disableAnimations(tester);
    final repository = InMemoryChatRepository();
    FlutterSecureStorage.setMockInitialValues({
      'openrouter_api_key': 'sk-1',
      'groq_api_key': 'gsk-test',
    });

    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: testModels),
        geminiClient: _FakeGeminiClient(),
        groqClient: _FakeGroqClient(),
        keyStorage: ApiKeyStorage(),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groq'));
    await tester.pumpAndSettle();

    expect(find.byType(ApiKeyScreen), findsNothing);
    expect(find.byKey(const Key('groqLimitsButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('modelButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining('active Groq chat models'), findsOneWidget);
    await tester.tap(find.text('Llama 3.3 70B').last);
    await tester.pumpAndSettle();
    expect(find.text('Groq reply'), findsNothing);

    await tester.enterText(find.byKey(const Key('composerField')), 'Hello');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.text('Groq reply'), findsOneWidget);
    expect(repository.conversationsById.keys.single, startsWith('groq:'));
    expect(await repository.getSetting('ai_provider'), 'groq');
  });
}
