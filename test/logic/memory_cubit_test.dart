import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/memory/memory_cubit.dart';

import '../helpers/fakes.dart';

class FailingSettingsRepository extends InMemoryChatRepository {
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<String?> getSetting(String key) async {
    if (failRead) throw StateError('read failed');
    return super.getSetting(key);
  }

  @override
  Future<void> setSetting(String key, String value) async {
    if (failWrite) throw StateError('write failed');
    await super.setSetting(key, value);
  }
}

void main() {
  final now = DateTime.utc(2026, 11, 13);

  test('empty profile round trips and sends no context', () {
    final profile = AiProfile.fromJson(
      jsonDecode(jsonEncode(const AiProfile().toJson()))
          as Map<String, dynamic>,
    );
    expect(profile.name, isNull);
    expect(profile.tone, isNull);
    expect(profile.interests, isEmpty);
    expect(profile.memories, isEmpty);
    expect(profile.requestContext(now), isNull);
  });

  test('blank values normalize and copyWith can explicitly clear fields', () {
    final profile = AiProfile(
      name: ' Ada ',
      tone: AiTone.warm,
      language: 'English',
      photoBase64: 'local-photo',
      interests: const ['Physics', ' Physics ', ' ', 'Custom topic'],
    ).copyWith(name: null, tone: null, language: null, photoBase64: null);
    final restored = AiProfile.fromJson(profile.toJson());
    expect(restored.name, isNull);
    expect(restored.tone, isNull);
    expect(restored.language, isNull);
    expect(restored.photoBase64, isNull);
    expect(restored.interests, ['Physics', 'Custom topic']);
    expect(AiProfile(name: '  ').name, isNull);
  });

  test(
    'profile options generate specific bounded instructions without photos',
    () {
      final profile = AiProfile(
        name: 'Ada',
        photoBase64: 'SECRET_IMAGE_BYTES',
        tone: AiTone.direct,
        explanation: ExplanationStyle.workedExamples,
        depth: TechnicalDepth.advanced,
        length: AnswerLength.brief,
        feedback: FeedbackStyle.challenge,
        language: 'English',
        interests: const ['Physics', 'Biology'],
      );
      final context = profile.requestContext(now)!;
      expect(context, contains('Ada'));
      expect(context, contains('Physics'));
      expect(context, contains('unrelated'));
      expect(context, contains('current explicit request'));
      expect(context, contains('worked examples'));
      expect(context, isNot(contains('SECRET_IMAGE_BYTES')));
      expect(context.length, lessThanOrEqualTo(6000));
    },
  );

  test('disabled expired and blank memories are omitted', () {
    final profile = AiProfile(
      memories: [
        UserMemory(
          id: 'kept',
          text: 'Uses Bloc',
          createdAt: now,
          updatedAt: now,
        ),
        UserMemory(
          id: 'off',
          text: 'Disabled',
          enabled: false,
          createdAt: now,
          updatedAt: now,
        ),
        UserMemory(
          id: 'old',
          text: 'Expired',
          expiresAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        UserMemory(id: 'blank', text: ' ', createdAt: now, updatedAt: now),
      ],
    );
    expect(profile.requestContext(now), contains('Uses Bloc'));
    expect(profile.requestContext(now), isNot(contains('Disabled')));
    expect(profile.requestContext(now), isNot(contains('Expired')));
    expect(profile.memories, hasLength(3));
    expect(AiProfile(photoBase64: 'photo').requestContext(now), isNull);
  });

  test(
    'project memories are filtered and bounded with global personalization',
    () {
      final profile = AiProfile(
        memories: [
          UserMemory(
            id: 'global',
            text: 'Global preference',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );
      final context = profile.requestContext(
        now,
        projectMemories: [
          UserMemory(
            id: 'project',
            text: 'Physics uses SI units',
            createdAt: now,
            updatedAt: now,
          ),
          UserMemory(
            id: 'disabled',
            text: 'Disabled project fact',
            enabled: false,
            createdAt: now,
            updatedAt: now,
          ),
          UserMemory(
            id: 'expired',
            text: 'Expired project fact',
            expiresAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      )!;

      expect(context, contains('Global preference'));
      expect(context, contains('Project-specific remembered fact'));
      expect(context, contains('Physics uses SI units'));
      expect(context, isNot(contains('Disabled project fact')));
      expect(context, isNot(contains('Expired project fact')));
      expect(context.length, lessThanOrEqualTo(6000));
    },
  );

  test('memory nullable metadata round trips and clears', () {
    final memory =
        UserMemory(
          id: 'one',
          text: 'Fact',
          createdAt: now,
          updatedAt: now,
          category: MemoryCategory.project,
          sourceReference: 'message-one',
          project: 'Chat app',
          expiresAt: now.add(const Duration(days: 1)),
        ).copyWith(
          category: null,
          sourceReference: null,
          project: null,
          expiresAt: null,
        );
    final restored = UserMemory.fromJson(memory.toJson());
    expect(restored.category, isNull);
    expect(restored.sourceReference, isNull);
    expect(restored.project, isNull);
    expect(restored.expiresAt, isNull);
  });

  test('provider-local storage reloads and remains isolated', () async {
    final repository = InMemoryChatRepository();
    for (final provider in AiProvider.values) {
      final cubit = MemoryCubit(
        repository: ProviderChatRepository(
          repository: repository,
          provider: provider,
        ),
      );
      await cubit.load();
      expect(cubit.state.profile.name, isNull);
      expect(await cubit.saveProfile(AiProfile(name: provider.label)), isTrue);
      await cubit.close();
    }
    for (final provider in AiProvider.values) {
      final cubit = MemoryCubit(
        repository: ProviderChatRepository(
          repository: repository,
          provider: provider,
        ),
      );
      await cubit.load();
      expect(cubit.state.profile.name, provider.label);
      await cubit.saveProfile(cubit.state.profile.copyWith(name: null));
      await cubit.load();
      expect(cubit.state.profile.name, isNull);
      await cubit.close();
    }
  });

  test(
    'manual CRUD ignores blank drafts and persists enabling and deletion',
    () async {
      final cubit = MemoryCubit(repository: InMemoryChatRepository());
      await cubit.load();
      final memory = UserMemory(
        id: 'one',
        text: 'Uses Dart',
        createdAt: now,
        updatedAt: now,
      );
      await cubit.saveMemory(memory);
      await cubit.saveMemory(memory.copyWith(text: 'Uses Bloc'));
      expect(cubit.state.profile.memories.single.text, 'Uses Bloc');
      await cubit.setMemoryEnabled('one', false);
      expect(cubit.state.profile.requestContext(now), isNull);
      await cubit.saveMemory(
        UserMemory(id: 'blank', text: ' ', createdAt: now, updatedAt: now),
      );
      expect(cubit.state.profile.memories, hasLength(1));
      await cubit.deleteMemory('one');
      await cubit.load();
      expect(cubit.state.profile.memories, isEmpty);
      await cubit.close();
    },
  );

  test('request context loads only the requested project memories', () async {
    final repository = InMemoryChatRepository();
    for (final (id, provider) in [
      ('physics', AiProvider.openRouter),
      ('biology', AiProvider.openRouter),
      ('gemini-project', AiProvider.gemini),
    ]) {
      await repository.saveProject(
        Project(
          id: id,
          name: id,
          provider: provider,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await repository.saveProjectMemory(
      'physics',
      UserMemory(
        id: 'physics-fact',
        text: 'Physics only',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveProjectMemory(
      'gemini-project',
      UserMemory(
        id: 'gemini-fact',
        text: 'Gemini only',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final cubit = MemoryCubit(
      repository: ProviderChatRepository(
        repository: repository,
        provider: AiProvider.openRouter,
      ),
    );
    await cubit.load();
    await cubit.saveProfile(
      AiProfile(
        memories: [
          UserMemory(
            id: 'global-fact',
            text: 'Global fact',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
    );

    final physics = await cubit.requestContext(now, projectId: 'physics');
    final biology = await cubit.requestContext(now, projectId: 'biology');
    final general = await cubit.requestContext(now);

    expect(physics, contains('Physics only'));
    expect(physics, contains('Global fact'));
    expect(biology, isNot(contains('Physics only')));
    expect(biology, contains('Global fact'));
    expect(general, isNot(contains('Physics only')));
    expect(general, contains('Global fact'));
    expect(physics, isNot(contains('Gemini only')));
    await cubit.close();
  });

  test(
    'saving starts immediately before the returned future completes',
    () async {
      final cubit = MemoryCubit(repository: InMemoryChatRepository());
      await cubit.load();
      final save = cubit.saveProfile(const AiProfile(name: 'Ada'));
      expect(cubit.state.busy, isTrue);
      expect(await save, isTrue);
      expect(cubit.state.profile.name, 'Ada');
      await cubit.close();
    },
  );

  test('load and save failures preserve data and expose errors', () async {
    final repository = FailingSettingsRepository();
    final cubit = MemoryCubit(repository: repository);
    await cubit.load();
    await cubit.saveProfile(AiProfile(name: 'Ada'));
    repository.failWrite = true;
    expect(await cubit.saveProfile(AiProfile(name: 'Lost')), isFalse);
    expect(cubit.state.profile.name, 'Ada');
    expect(cubit.state.error, isNotNull);
    repository.failRead = true;
    await cubit.load();
    expect(cubit.state.profile.name, 'Ada');
    expect(cubit.state.error, isNotNull);
    repository.failRead = false;
    repository.settings['ai_profile_v1'] = '{broken';
    await cubit.load();
    expect(cubit.state.error, isNotNull);
    expect(cubit.state.profile.name, 'Ada');
    await cubit.close();
  });
}
