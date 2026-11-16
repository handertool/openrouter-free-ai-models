import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/logic/api_key/api_key_cubit.dart';
import 'package:openrouter_free_ai_models/logic/context/context_cubit.dart';
import 'package:openrouter_free_ai_models/logic/models/models_cubit.dart';
import 'package:openrouter_free_ai_models/ui/context_settings_screen.dart';

import '../helpers/fakes.dart';

class _WriteFailureRepository extends InMemoryChatRepository {
  @override
  Future<void> setSetting(String key, String value) async {
    throw StateError('Write failed');
  }
}

class _SettingTrackingRepository extends InMemoryChatRepository {
  final writtenKeys = <String>[];

  @override
  Future<void> setSetting(String key, String value) async {
    writtenKeys.add(key);
    await super.setSetting(key, value);
  }
}

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 900)]) {
    testWidgets('Context settings navigation and saving at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'key'});
      final repository = InMemoryChatRepository();
      await tester.pumpWidget(
        FreeChatApp(
          client: FakeOpenRouterClient(models: testModels),
          keyStorage: ApiKeyStorage(),
          repository: repository,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('composerField')), 'Draft');
      if (size.width < 840) {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byKey(const Key('contextSettingsTile')));
      await tester.tap(find.byKey(const Key('contextSettingsTile')));
      await tester.pumpAndSettle();
      expect(find.byType(ContextSettingsScreen), findsOneWidget);
      expect(find.text('Unknown capacity'), findsOneWidget);
      await tester.tap(find.byKey(const Key('contextBudgetOption_32768')));
      await tester.pumpAndSettle();
      expect(repository.settings['context_input_tokens_v1'], '32768');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Draft'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed save restores the displayed saved selection', (
    tester,
  ) async {
    final repository = _WriteFailureRepository();
    final settings = ContextCubit(
      repository: repository,
      provider: AiProvider.openRouter,
    );
    await settings.load();
    final models = ModelsCubit(
      client: FakeOpenRouterClient(),
      repository: InMemoryChatRepository(),
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: settings),
          BlocProvider.value(value: models),
        ],
        child: const MaterialApp(
          home: ContextSettingsScreen(provider: AiProvider.openRouter),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('contextBudgetOption_32768')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('contextBudgetOption_0')))
          .selected,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await settings.close();
    await models.close();
  });

  testWidgets(
    'displays model-limited effective input budget and output reserve',
    (tester) async {
      final repository = InMemoryChatRepository();
      final context = ContextCubit(
        repository: repository,
        provider: AiProvider.openRouter,
      );
      await context.load();
      await context.setInputTokens(131072);
      final models = ModelsCubit(
        client: FakeOpenRouterClient(
          models: const [
            AiModel(
              id: 'small',
              name: 'Small',
              contextLength: 4096,
              maxCompletionTokens: 500,
            ),
          ],
        ),
        repository: repository,
      );
      await models.load();
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: context),
            BlocProvider.value(value: models),
          ],
          child: const MaterialApp(
            home: ContextSettingsScreen(provider: AiProvider.openRouter),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4,096 tokens'), findsOneWidget);
      expect(find.text('2,796 estimated tokens'), findsOneWidget);
      expect(
        find.byTooltip('500 output + 800 safety tokens reserved'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await context.close();
      await models.close();
    },
  );

  testWidgets('shows explicit unknown and insufficient capacity states', (
    tester,
  ) async {
    final repository = InMemoryChatRepository();
    final settings = ContextCubit(
      repository: repository,
      provider: AiProvider.openRouter,
    );
    await settings.load();
    final models = ModelsCubit(
      client: FakeOpenRouterClient(
        models: const [
          AiModel(
            id: 'unknown',
            name: 'Unknown capacity model',
            maxCompletionTokens: 500,
          ),
          AiModel(
            id: 'tiny',
            name: 'Tiny model',
            contextLength: 100,
            maxCompletionTokens: 500,
          ),
        ],
      ),
      repository: repository,
    );
    await models.load();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: settings),
          BlocProvider.value(value: models),
        ],
        child: const MaterialApp(
          home: ContextSettingsScreen(provider: AiProvider.openRouter),
        ),
      ),
    );
    expect(find.text('Unknown capacity'), findsOneWidget);

    await models.select('tiny');
    await tester.pumpAndSettle();
    expect(find.text('Cannot fit request with reserves'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await settings.close();
    await models.close();
  });

  testWidgets(
    'model selection updates capacity without changing saved budget',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'key'});
      final repository = _SettingTrackingRepository()
        ..settings['context_input_tokens_v1'] = '16384';
      final settings = ContextCubit(
        repository: repository,
        provider: AiProvider.openRouter,
      );
      await settings.load();
      final models = ModelsCubit(
        client: FakeOpenRouterClient(
          models: const [
            AiModel(
              id: 'small',
              name: 'Small model',
              contextLength: 4096,
              maxCompletionTokens: 500,
            ),
            AiModel(
              id: 'large',
              name: 'Large model',
              contextLength: 32768,
              maxCompletionTokens: 500,
            ),
          ],
        ),
        repository: repository,
      );
      await models.load();
      final apiKey = ApiKeyCubit(
        storage: ApiKeyStorage(),
        client: FakeOpenRouterClient(),
      );
      await apiKey.load();
      final initialBudgetWrites = repository.writtenKeys
          .where((key) => key == 'context_input_tokens_v1')
          .length;

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: settings),
            BlocProvider.value(value: models),
            BlocProvider.value(value: apiKey),
          ],
          child: const MaterialApp(
            home: ContextSettingsScreen(provider: AiProvider.openRouter),
          ),
        ),
      );
      expect(find.text('4,096 tokens'), findsOneWidget);
      expect(find.text('2,796 estimated tokens'), findsOneWidget);
      await tester.tap(find.byKey(const Key('contextModelSelector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large model').last);
      await tester.pumpAndSettle();

      expect(find.text('32,768 tokens'), findsOneWidget);
      expect(find.text('16,384 estimated tokens'), findsOneWidget);
      expect(repository.settings['context_input_tokens_v1'], '16384');
      expect(
        repository.writtenKeys
            .where((key) => key == 'context_input_tokens_v1')
            .length,
        initialBudgetWrites,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await settings.close();
      await models.close();
      await apiKey.close();
    },
  );
}
