import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/ui/api_key_screen.dart';

import '../helpers/fakes.dart';

class _FailingVisibilityRepository extends InMemoryChatRepository {
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<String?> getSetting(String key) async {
    if (failRead && key == 'visible_providers_v1') {
      throw Exception('Provider selection unavailable');
    }
    return super.getSetting(key);
  }

  @override
  Future<void> setSetting(String key, String value) async {
    if (failWrite && key == 'visible_providers_v1') {
      throw Exception('Provider selection cannot be saved');
    }
    await super.setSetting(key, value);
  }
}

void main() {
  Future<void> pumpApp(
    WidgetTester tester,
    InMemoryChatRepository repository, {
    Size size = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: testModels),
        keyStorage: ApiKeyStorage(),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openChatSettings(WidgetTester tester, Size size) async {
    if (size.width < 840) {
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.byKey(const Key('providerSettingsTile')));
    await tester.tap(find.byKey(const Key('providerSettingsTile')));
    await tester.pumpAndSettle();
  }

  Future<void> openSelectorIfCompact(WidgetTester tester) async {
    final toggle = find.byKey(const Key('providerToggle'));
    if (tester.widget(toggle) is PopupMenuButton<AiProvider>) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }
  }

  for (final size in [const Size(390, 844), const Size(1280, 900)]) {
    testWidgets('only selected provider tabs appear at $size', (tester) async {
      final repository = InMemoryChatRepository();
      final now = DateTime(2026);
      await repository.saveConversation(
        Conversation(
          id: 'existing',
          title: 'Saved chat',
          createdAt: now,
          updatedAt: now,
        ),
      );
      FlutterSecureStorage.setMockInitialValues({
        'openrouter_api_key': 'sk-openrouter',
        'gemini_api_key': 'AIza-saved',
      });
      await pumpApp(tester, repository, size: size);
      await openChatSettings(tester, size);

      final current = tester.widget<CheckboxListTile>(
        find.byKey(const Key('providerVisibility_openRouter')),
      );
      expect(current.value, isTrue);
      expect(current.onChanged, isNull);
      await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('providerVisibility_groq')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await openSelectorIfCompact(tester);
      expect(find.text('OpenRouter'), findsWidgets);
      expect(find.text('NVIDIA'), findsWidgets);
      expect(find.text('Gemini'), findsNothing);
      expect(find.text('Groq'), findsNothing);
      expect(
        await ApiKeyStorage().read(provider: AiProvider.gemini),
        'AIza-saved',
      );
      expect(repository.conversationsById['existing']?.title, 'Saved chat');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('provider selection is available before entering a key', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final repository = InMemoryChatRepository();
    await pumpApp(tester, repository);
    expect(find.byType(ApiKeyScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('manageProvidersButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('providerVisibility_groq')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openSelectorIfCompact(tester);
    expect(find.text('NVIDIA'), findsOneWidget);
    expect(find.text('Gemini'), findsNothing);
    expect(find.text('Groq'), findsNothing);
    await tester.tap(find.text('NVIDIA'));
    await tester.pumpAndSettle();
    expect(find.text('Connect NVIDIA'), findsOneWidget);
    await tester.tap(find.byKey(const Key('manageProvidersButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openSelectorIfCompact(tester);
    await tester.tap(find.text('Gemini'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Gemini'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'provider choices survive restart and hidden tabs can be restored',
    (tester) async {
      final repository = InMemoryChatRepository();
      FlutterSecureStorage.setMockInitialValues({
        'openrouter_api_key': 'sk-openrouter',
        'gemini_api_key': 'AIza-saved',
      });
      await pumpApp(tester, repository);
      await openChatSettings(tester, const Size(1280, 900));
      await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await pumpApp(tester, repository);
      await openSelectorIfCompact(tester);
      expect(find.text('Gemini'), findsNothing);
      expect(find.text('OpenRouter'), findsWidgets);
      if (tester.widget(find.byKey(const Key('providerToggle')))
          is PopupMenuButton<AiProvider>) {
        await tester.tap(find.text('OpenRouter').last);
        await tester.pumpAndSettle();
      }
      await openChatSettings(tester, const Size(1280, 900));
      await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openSelectorIfCompact(tester);
      expect(find.text('Gemini'), findsOneWidget);
      expect(
        await ApiKeyStorage().read(provider: AiProvider.gemini),
        'AIza-saved',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('invalid provider settings can be reset from the screen', (
    tester,
  ) async {
    final repository = InMemoryChatRepository();
    repository.settings['visible_providers_v1'] = 'invalid';
    FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'key'});
    await pumpApp(tester, repository);
    await openChatSettings(tester, const Size(1280, 900));
    expect(find.byKey(const Key('resetProvidersButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('resetProvidersButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('providerVisibility_nvidia')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openSelectorIfCompact(tester);
    expect(find.text('NVIDIA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('provider selection errors show retry and preserve choices', (
    tester,
  ) async {
    final repository = _FailingVisibilityRepository()..failRead = true;
    FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'key'});
    await pumpApp(tester, repository);
    await openChatSettings(tester, const Size(1280, 900));
    expect(
      find.textContaining('Could not load provider selection'),
      findsWidgets,
    );
    repository.failRead = false;
    await tester.tap(find.byKey(const Key('retryProvidersButton')));
    await tester.pumpAndSettle();
    repository.failWrite = true;
    await tester.tap(find.byKey(const Key('providerVisibility_gemini')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not save provider selection'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('providerVisibility_gemini')),
          )
          .value,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
