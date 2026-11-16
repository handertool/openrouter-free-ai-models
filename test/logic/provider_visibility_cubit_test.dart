import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/logic/providers/provider_visibility_cubit.dart';

import '../helpers/fakes.dart';

class _SettingsRepository extends InMemoryChatRepository {
  bool failRead = false;
  bool failWrite = false;
  bool delayFirstWrite = false;
  final firstWriteStarted = Completer<void>();
  final releaseFirstWrite = Completer<void>();

  @override
  Future<String?> getSetting(String key) async {
    if (failRead && key == 'visible_providers_v1') {
      throw Exception('Settings read failed');
    }
    return super.getSetting(key);
  }

  @override
  Future<void> setSetting(String key, String value) async {
    if (key == 'visible_providers_v1') {
      if (failWrite) throw Exception('Settings write failed');
      if (delayFirstWrite && !firstWriteStarted.isCompleted) {
        firstWriteStarted.complete();
        await releaseFirstWrite.future;
      }
    }
    await super.setSetting(key, value);
  }
}

void main() {
  test('all providers are visible by default', () async {
    final cubit = ProviderVisibilityCubit(repository: InMemoryChatRepository());
    await cubit.load();
    expect(cubit.state.loaded, isTrue);
    expect(cubit.state.providers, AiProvider.values);
    await cubit.close();
  });

  test('visibility selections survive a new session', () async {
    final repository = InMemoryChatRepository();
    final cubit = ProviderVisibilityCubit(repository: repository);
    await cubit.load();
    await cubit.setVisible(
      AiProvider.gemini,
      false,
      currentProvider: AiProvider.openRouter,
    );
    await cubit.setVisible(
      AiProvider.groq,
      false,
      currentProvider: AiProvider.openRouter,
    );
    final restored = ProviderVisibilityCubit(repository: repository);
    await restored.load();
    expect(restored.state.providers, [
      AiProvider.openRouter,
      AiProvider.nvidia,
    ]);
    await cubit.close();
    await restored.close();
  });

  test('the current provider cannot be hidden', () async {
    final cubit = ProviderVisibilityCubit(repository: InMemoryChatRepository());
    await cubit.load();
    await expectLater(
      cubit.setVisible(
        AiProvider.openRouter,
        false,
        currentProvider: AiProvider.openRouter,
      ),
      throwsStateError,
    );
    expect(cubit.state.providers, AiProvider.values);
    await cubit.close();
  });

  test(
    'an active provider omitted from saved settings remains accessible',
    () async {
      final repository = InMemoryChatRepository();
      repository.settings['visible_providers_v1'] = '["gemini"]';
      final cubit = ProviderVisibilityCubit(repository: repository);
      await cubit.load();
      await cubit.setVisible(
        AiProvider.gemini,
        false,
        currentProvider: AiProvider.openRouter,
      );
      final restored = ProviderVisibilityCubit(repository: repository);
      await restored.load();
      expect(restored.state.providers, [AiProvider.openRouter]);
      await cubit.close();
      await restored.close();
    },
  );

  test(
    'failed saves leave the previous selection and can be retried',
    () async {
      final repository = _SettingsRepository()..failWrite = true;
      final cubit = ProviderVisibilityCubit(repository: repository);
      await cubit.load();
      expect(
        await cubit.setVisible(
          AiProvider.gemini,
          false,
          currentProvider: AiProvider.openRouter,
        ),
        isFalse,
      );
      expect(cubit.state.providers, AiProvider.values);
      expect(cubit.state.error, isNotNull);
      repository.failWrite = false;
      expect(
        await cubit.setVisible(
          AiProvider.gemini,
          false,
          currentProvider: AiProvider.openRouter,
        ),
        isTrue,
      );
      final restored = ProviderVisibilityCubit(repository: repository);
      await restored.load();
      expect(restored.state.providers, [
        AiProvider.openRouter,
        AiProvider.groq,
        AiProvider.nvidia,
      ]);
      await cubit.close();
      await restored.close();
    },
  );

  test(
    'loading errors are visible and a retry restores the saved selection',
    () async {
      final repository = _SettingsRepository()..failRead = true;
      repository.settings['visible_providers_v1'] = '["openRouter","nvidia"]';
      final cubit = ProviderVisibilityCubit(repository: repository);
      await cubit.load();
      expect(cubit.state.loaded, isFalse);
      expect(cubit.state.error, isNotNull);
      repository.failRead = false;
      await cubit.load();
      expect(cubit.state.providers, [AiProvider.openRouter, AiProvider.nvidia]);
      await cubit.close();
    },
  );

  test('invalid saved preferences can be reset explicitly', () async {
    final repository = InMemoryChatRepository();
    repository.settings['visible_providers_v1'] = 'not-json';
    final cubit = ProviderVisibilityCubit(repository: repository);
    await cubit.load();
    expect(cubit.state.loaded, isFalse);
    expect(cubit.state.error, isNotNull);
    expect(await cubit.reset(), isTrue);
    final restored = ProviderVisibilityCubit(repository: repository);
    await restored.load();
    expect(restored.state.providers, AiProvider.values);
    await cubit.close();
    await restored.close();
  });

  test('overlapping visibility changes are saved in request order', () async {
    final repository = _SettingsRepository()..delayFirstWrite = true;
    final cubit = ProviderVisibilityCubit(repository: repository);
    await cubit.load();
    final first = cubit.setVisible(
      AiProvider.gemini,
      false,
      currentProvider: AiProvider.openRouter,
    );
    await repository.firstWriteStarted.future;
    final second = cubit.setVisible(
      AiProvider.groq,
      false,
      currentProvider: AiProvider.openRouter,
    );
    repository.releaseFirstWrite.complete();
    await Future.wait([first, second]);
    final restored = ProviderVisibilityCubit(repository: repository);
    await restored.load();
    expect(restored.state.providers, [
      AiProvider.openRouter,
      AiProvider.nvidia,
    ]);
    await cubit.close();
    await restored.close();
  });
}
