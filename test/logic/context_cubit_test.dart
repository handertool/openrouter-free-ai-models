import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/context/context_cubit.dart';

import '../helpers/fakes.dart';

class _FailingRepository extends InMemoryChatRepository {
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<String?> getSetting(String key) {
    if (failRead) throw StateError('Read failed');
    return super.getSetting(key);
  }

  @override
  Future<void> setSetting(String key, String value) {
    if (failWrite) throw StateError('Write failed');
    return super.setSetting(key, value);
  }
}

void main() {
  test('defaults preserve Groq and other provider input budgets', () async {
    for (final provider in AiProvider.values) {
      final cubit = ContextCubit(
        repository: InMemoryChatRepository(),
        provider: provider,
      );
      expect(
        (await cubit.requestBudget()).maxInputTokens,
        provider == AiProvider.groq ? 4800 : 12000,
      );
      await cubit.close();
    }
  });

  test(
    'saved budget survives reload and does not leak between providers',
    () async {
      final repository = InMemoryChatRepository();
      final nvidiaRepository = ProviderChatRepository(
        repository: repository,
        provider: AiProvider.nvidia,
      );
      final nvidia = ContextCubit(
        repository: nvidiaRepository,
        provider: AiProvider.nvidia,
      );
      await nvidia.load();
      expect(await nvidia.setInputTokens(32768), isTrue);
      final restored = ContextCubit(
        repository: nvidiaRepository,
        provider: AiProvider.nvidia,
      );
      expect((await restored.requestBudget()).maxInputTokens, 32768);
      final openRouter = ContextCubit(
        repository: ProviderChatRepository(
          repository: repository,
          provider: AiProvider.openRouter,
        ),
        provider: AiProvider.openRouter,
      );
      expect((await openRouter.requestBudget()).maxInputTokens, 12000);
      await restored.setInputTokens(0);
      expect((await restored.requestBudget()).maxInputTokens, 12000);
      await nvidia.close();
      await restored.close();
      await openRouter.close();
    },
  );

  test(
    'load and save errors are explicit and preserve the last saved budget',
    () async {
      final repository = _FailingRepository()..failRead = true;
      final cubit = ContextCubit(
        repository: repository,
        provider: AiProvider.groq,
      );
      await expectLater(cubit.requestBudget(), throwsStateError);
      expect(cubit.state.error, isNotNull);
      repository.failRead = false;
      await cubit.load();
      await cubit.setInputTokens(8192);
      repository.failWrite = true;
      expect(await cubit.setInputTokens(32768), isFalse);
      expect(cubit.state.inputTokens, 8192);
      expect(cubit.state.error, isNotNull);
      repository.failWrite = false;
      await expectLater(cubit.setInputTokens(5000), throwsArgumentError);
      await cubit.close();
    },
  );

  test('corrupt saved values cannot silently revert to defaults', () async {
    final repository = InMemoryChatRepository();
    repository.settings['context_input_tokens_v1'] = 'wrong';
    final cubit = ContextCubit(
      repository: repository,
      provider: AiProvider.openRouter,
    );
    await expectLater(cubit.requestBudget(), throwsStateError);
    expect(cubit.state.loaded, isFalse);
    await cubit.close();
  });
}
