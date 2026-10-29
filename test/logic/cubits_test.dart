import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_model.dart';
import 'package:openrouter_free_ai_models/data/models/key_info.dart';
import 'package:openrouter_free_ai_models/data/openrouter/openrouter_exception.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';
import 'package:openrouter_free_ai_models/logic/api_key/api_key_cubit.dart';
import 'package:openrouter_free_ai_models/logic/models/models_cubit.dart';
import 'package:openrouter_free_ai_models/logic/usage/usage_cubit.dart';
import 'package:openrouter_free_ai_models/data/openrouter/rate_limit.dart';

import '../helpers/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ModelsCubit', () {
    late InMemoryChatRepository repo;
    late FakeOpenRouterClient client;
    var now = DateTime(2026, 10, 26, 12);

    ModelsCubit build({int modelCacheVersion = 1}) => ModelsCubit(
      client: client,
      repository: repo,
      modelCacheVersion: modelCacheVersion,
      clock: () => now,
    );

    setUp(() {
      repo = InMemoryChatRepository();
      client = FakeOpenRouterClient(models: testModels);
      now = DateTime(2026, 10, 26, 12);
    });

    test('defaults to the first model and restores a saved choice', () async {
      final cubit = build();
      await cubit.load();
      expect(cubit.state.selectedId, AiModel.autoRouterId);

      await cubit.select('b/beta:free');
      final restored = build();
      await restored.load();
      expect(restored.state.selectedId, 'b/beta:free');
    });

    test('favorites toggle and persist across loads', () async {
      final cubit = build();
      await cubit.load();
      await cubit.toggleFavorite('a/alpha:free');
      expect(cubit.state.isFavorite('a/alpha:free'), isTrue);

      final restored = build();
      await restored.load();
      expect(restored.state.favoriteIds, {'a/alpha:free'});

      await restored.toggleFavorite('a/alpha:free');
      expect(restored.state.favoriteIds, isEmpty);
    });

    test('drops a saved model that is no longer free', () async {
      repo.settings['selected_model'] = 'gone/model:free';
      final cubit = build();
      await cubit.load();
      expect(cubit.state.selectedId, AiModel.autoRouterId);
    });

    test('uses a fresh cache and refetches when stale or forced', () async {
      await build().load();
      client.models = [testModels[1]];

      final cached = build();
      await cached.load();
      expect(cached.state.models, testModels);

      await cached.load(forceRefresh: true);
      expect(cached.state.models, [testModels[1]]);

      client.models = [testModels[2]];
      now = now.add(const Duration(hours: 2));
      await cached.load();
      expect(cached.state.models, [testModels[2]]);
    });

    test('ignores a previous model cache after its version changes', () async {
      await build().load();
      client.models = [testModels[1]];

      final refreshed = build(modelCacheVersion: 2);
      await refreshed.load();

      expect(refreshed.state.models, [testModels[1]]);
    });

    test('falls back to cached models when offline', () async {
      await build().load();
      client.modelsError = const OpenRouterException.network('offline');

      final cubit = build();
      await cubit.load(forceRefresh: true);

      expect(cubit.state.status, ModelsStatus.loaded);
      expect(cubit.state.models, testModels);
      expect(cubit.state.error, contains('offline'));
    });

    test('fails when offline without a cache', () async {
      client.modelsError = const OpenRouterException.network('offline');
      final cubit = build();
      await cubit.load();
      expect(cubit.state.status, ModelsStatus.failure);
    });

    test('does not cache an empty model catalog', () async {
      client.models = [];
      final empty = build();
      await empty.load();
      expect(empty.state.status, ModelsStatus.failure);

      client.models = [testModels.first];
      final retried = build();
      await retried.load();
      expect(retried.state.status, ModelsStatus.loaded);
      expect(retried.state.models, [testModels.first]);
    });

    test('live data is off by default, persists, and needs tools', () async {
      client.models = [
        ...testModels,
        const AiModel(
          id: 'n/notools:free',
          name: 'No tools',
          supportedParameters: ['temperature'],
        ),
      ];
      final cubit = build();
      await cubit.load();
      expect(cubit.state.liveData, isFalse);
      expect(cubit.state.liveDataFor('a/alpha:free'), isFalse);

      await cubit.setLiveData(true);
      expect(repo.settings['live_data'], 'true');
      expect(cubit.state.liveDataFor('a/alpha:free'), isTrue);
      expect(cubit.state.liveDataFor('n/notools:free'), isFalse);
      expect(
        cubit.state.fallbackIdsFor('a/alpha:free', requireTools: true),
        isNot(contains('n/notools:free')),
      );
      expect(
        cubit.state.fallbackIdsFor('a/alpha:free'),
        contains('n/notools:free'),
      );

      final restored = build();
      await restored.load();
      expect(restored.state.liveData, isTrue);
    });

    test('fallback list respects the auto-fallback setting', () async {
      final cubit = build();
      await cubit.load();
      expect(cubit.state.fallbackIdsFor('b/beta:free'), [
        AiModel.autoRouterId,
        'a/alpha:free',
      ]);

      await cubit.toggleFavorite('b/beta:free');
      expect(cubit.state.fallbackIdsFor('a/alpha:free'), [
        AiModel.autoRouterId,
        'b/beta:free',
      ]);

      await cubit.setAutoFallback(false);
      expect(cubit.state.fallbackIdsFor('b/beta:free'), isEmpty);
      expect(repo.settings['auto_fallback'], 'false');
    });
  });

  group('UsageCubit', () {
    test('publishes per-minute usage as the tracker changes', () async {
      final client = FakeOpenRouterClient();
      final cubit = UsageCubit(client: client, apiKey: () => 'k');
      expect(cubit.state.minute!.remaining, 20);

      client.rateLimits.recordRequest();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.minute!.remaining, 19);
      expect(cubit.state.minute!.isRemainingReported, isFalse);

      client.rateLimits.recordLimitHit(
        const RateLimitHeaders(limit: 20, remaining: 0),
      );
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.minute!.isBlocked, isTrue);
      await cubit.close();
    });

    test('keeps the daily quota when per-minute usage changes', () async {
      final client = FakeOpenRouterClient();
      final cubit = UsageCubit(client: client, apiKey: () => 'k');
      await cubit.refresh();
      client.rateLimits.recordRequest();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.info!.freeRequestsRemaining, 47);
      await cubit.close();
    });

    KeyInfo quota(int remaining) => KeyInfo(
      isFreeTier: true,
      freeRequestsLimit: 50,
      freeRequestsUsed: 50 - remaining,
      freeRequestsRemaining: remaining,
    );

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('counts a request immediately, then syncs once OpenRouter catches '
        'up', () async {
      final client = FakeOpenRouterClient()..keyInfo = quota(47);
      final cubit = UsageCubit(
        client: client,
        apiKey: () => 'k',
        autoRefreshInterval: null,
        syncDelays: const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 20),
          Duration(milliseconds: 20),
        ],
      );
      await cubit.refresh();
      expect(cubit.state.remainingToday, 47);

      client.rateLimits.recordRequest();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.remainingToday, 46, reason: 'shown immediately');
      expect(cubit.state.usedToday, 4);
      expect(cubit.state.isSyncing, isTrue);

      // OpenRouter is still stale on the first re-sync...
      await waitFor(() => !cubit.state.loading);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(cubit.state.remainingToday, 46);
      expect(cubit.state.isSyncing, isTrue);

      // ...then records the request; the next re-sync settles.
      client.keyInfo = quota(46);
      await waitFor(() => !cubit.state.isSyncing);
      expect(cubit.state.isSyncing, isFalse);
      expect(cubit.state.remainingToday, 46);
      expect(cubit.state.info!.freeRequestsRemaining, 46);
      await cubit.close();
    });

    test('trusts the server after the last re-sync attempt', () async {
      final client = FakeOpenRouterClient()..keyInfo = quota(47);
      final cubit = UsageCubit(
        client: client,
        apiKey: () => 'k',
        autoRefreshInterval: null,
        syncDelays: const [Duration(milliseconds: 10)],
      );
      await cubit.refresh();
      client.rateLimits.recordRequest();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.remainingToday, 46);

      await waitFor(() => !cubit.state.isSyncing);
      expect(cubit.state.remainingToday, 47);
      await cubit.close();
    });

    test('refreshes periodically and pauses in the background', () async {
      final client = FakeOpenRouterClient()..keyInfo = quota(47);
      final cubit = UsageCubit(
        client: client,
        apiKey: () => 'k',
        autoRefreshInterval: const Duration(milliseconds: 20),
      );
      await cubit.refresh();

      // Usage from another device shows up without any interaction.
      client.keyInfo = quota(40);
      await waitFor(() => cubit.state.remainingToday == 40);
      expect(cubit.state.remainingToday, 40);

      cubit.setForeground(false);
      await waitFor(() => !cubit.state.loading);
      client.keyInfo = quota(30);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(cubit.state.remainingToday, 40, reason: 'paused');

      cubit.setForeground(true);
      await waitFor(() => cubit.state.remainingToday == 30);
      expect(cubit.state.remainingToday, 30, reason: 'refreshed on resume');
      await cubit.close();
    });

    test('a new UTC day trusts the server reset', () async {
      var now = DateTime.utc(2026, 10, 26, 23, 59);
      final client = FakeOpenRouterClient()..keyInfo = quota(5);
      final cubit = UsageCubit(
        client: client,
        apiKey: () => 'k',
        autoRefreshInterval: null,
        syncDelays: const [Duration(seconds: 30)],
        clock: () => now,
      );
      await cubit.refresh();
      client.rateLimits.recordRequest();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.remainingToday, 4);

      now = DateTime.utc(2026, 10, 27, 0, 1);
      client.keyInfo = quota(50);
      await cubit.refresh();
      expect(cubit.state.remainingToday, 50);
      expect(cubit.state.isSyncing, isFalse);
      await cubit.close();
    });

    test('persists a learned limit and restores it next session', () async {
      final repo = InMemoryChatRepository();
      final first = FakeOpenRouterClient();
      final cubit = UsageCubit(
        client: first,
        apiKey: () => 'k',
        settings: repo,
      );
      first.rateLimits.recordLimitHit(
        const RateLimitHeaders(limit: 25, remaining: 0),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(repo.settings['minute_rate_limit'], '25');
      await cubit.close();

      final second = FakeOpenRouterClient();
      final restored = UsageCubit(
        client: second,
        apiKey: () => 'k',
        settings: repo,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(restored.state.minute!.limit, 25);
      expect(restored.state.minute!.isLimitReported, isTrue);
      await restored.close();
    });
  });

  group('ApiKeyCubit', () {
    late FakeOpenRouterClient client;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      client = FakeOpenRouterClient();
    });

    ApiKeyCubit build() =>
        ApiKeyCubit(storage: ApiKeyStorage(), client: client);

    test('is missing when nothing is stored', () async {
      final cubit = build();
      await cubit.load();
      expect(cubit.state.status, ApiKeyStatus.missing);
    });

    test('saves a verified key and restores it', () async {
      await build().save('  sk-or-v1-abc  ');
      final restored = build();
      await restored.load();
      expect(restored.state.status, ApiKeyStatus.ready);
      expect(restored.state.apiKey, 'sk-or-v1-abc');
    });

    test('rejects an invalid key without storing it', () async {
      client.keyError = const OpenRouterException('nope', statusCode: 401);
      final cubit = build();
      await cubit.save('bad');
      expect(cubit.state.status, ApiKeyStatus.missing);
      expect(cubit.state.error, 'Invalid or revoked API key.');
      expect(await ApiKeyStorage().read(), isNull);
    });

    test('replace swaps in a verified key', () async {
      final cubit = build();
      await cubit.save('sk-or-v1-old0000000000');

      expect(await cubit.replace('  sk-or-v1-new1111111111 '), isNull);

      expect(cubit.state.apiKey, 'sk-or-v1-new1111111111');
      expect(await ApiKeyStorage().read(), 'sk-or-v1-new1111111111');
    });

    test('replace keeps the current key when verification fails', () async {
      final cubit = build();
      await cubit.save('sk-or-v1-old0000000000');
      client.keyError = const OpenRouterException('nope', statusCode: 401);

      final error = await cubit.replace('sk-or-v1-bad');

      expect(error, OpenRouterException.unauthorizedMessage);
      expect(cubit.state.status, ApiKeyStatus.ready);
      expect(cubit.state.apiKey, 'sk-or-v1-old0000000000');
      expect(await ApiKeyStorage().read(), 'sk-or-v1-old0000000000');
    });

    test('replace rejects empty and identical keys', () async {
      final cubit = build();
      await cubit.save('sk-1');
      expect(await cubit.replace('  '), isNotNull);
      expect(await cubit.replace('sk-1'), 'This key is already in use.');
    });

    test('masks the key for display and in toString', () {
      const state = ApiKeyState(
        status: ApiKeyStatus.ready,
        apiKey: 'sk-or-v1-0123456789abcdef',
      );
      expect(state.maskedKey, 'sk-or-v1-••••••••cdef');
      expect(state.toString(), isNot(contains('0123456789')));
      expect(maskApiKey('short'), '••••••••');
    });

    test('remove clears the key', () async {
      final cubit = build();
      await cubit.save('sk-1');
      await cubit.remove();
      expect(cubit.state.status, ApiKeyStatus.missing);
      expect(await ApiKeyStorage().read(), isNull);
    });
  });
}
