import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/storage/chat_repository.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/projects/projects_cubit.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late SqfliteChatRepository raw;
  late ProviderChatRepository openRouter;
  late ProviderChatRepository gemini;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    raw = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    openRouter = ProviderChatRepository(
      repository: raw,
      provider: AiProvider.openRouter,
    );
    gemini = ProviderChatRepository(
      repository: raw,
      provider: AiProvider.gemini,
    );
  });
  tearDown(() => raw.close());

  final time = DateTime.utc(2026, 11, 13);

  test(
    'project membership round-trips and deleting a project preserves chats',
    () async {
      final project = Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: time,
        updatedAt: time,
      );
      await openRouter.saveProject(project);
      final memory = UserMemory(
        id: 'physics-fact',
        text: 'Use SI units',
        createdAt: time,
        updatedAt: time,
      );
      await openRouter.saveProjectMemory(project.id, memory);
      await openRouter.saveConversation(
        Conversation(
          id: 'chat-1',
          title: 'Relativity',
          createdAt: time,
          updatedAt: time,
          projectId: project.id,
        ),
      );
      await openRouter.saveMessage(
        ChatMessage(
          id: 'message-1',
          conversationId: 'chat-1',
          role: ChatRole.user,
          content: 'Explain time dilation',
          createdAt: time,
        ),
      );

      final storedProject = (await openRouter.projects()).single;
      expect(storedProject.id, project.id);
      expect(storedProject.name, project.name);
      expect(
        storedProject.createdAt.isAtSameMomentAs(project.createdAt),
        isTrue,
      );
      expect((await openRouter.conversation('chat-1'))!.projectId, project.id);

      await openRouter.deleteProject(project.id);

      expect(await openRouter.projects(), isEmpty);
      expect(await raw.projectMemories(project.id), isEmpty);
      expect((await openRouter.conversation('chat-1'))!.projectId, isNull);
      expect(
        (await openRouter.messages('chat-1')).single.content,
        'Explain time dilation',
      );
    },
  );

  test('provider-scoped repositories cannot view or mutate another provider projects', () async {
    final project = Project(
      id: 'gemini-project',
      name: 'Gemini project',
      provider: AiProvider.gemini,
      createdAt: time,
      updatedAt: time,
    );
    await gemini.saveProject(project);

    expect(await openRouter.projects(), isEmpty);
    expect(await openRouter.project(project.id), isNull);
    await expectLater(
      openRouter.moveConversationToProject('openrouter-chat', project.id),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      openRouter.saveProject(
        Project(
          id: project.id,
          name: 'Attempted overwrite',
          provider: AiProvider.openRouter,
          createdAt: time,
          updatedAt: time,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    await openRouter.deleteProject(project.id);
    final preserved = (await gemini.projects()).single;
    expect(preserved.id, project.id);
    expect(preserved.name, project.name);
    expect(preserved.provider, AiProvider.gemini);
  });

  test('project memories are isolated by project and provider', () async {
    final first = Project(
      id: 'physics',
      name: 'Physics',
      provider: AiProvider.openRouter,
      createdAt: time,
      updatedAt: time,
    );
    final second = Project(
      id: 'biology',
      name: 'Biology',
      provider: AiProvider.openRouter,
      createdAt: time,
      updatedAt: time,
    );
    final otherProvider = Project(
      id: 'gemini-project',
      name: 'Gemini project',
      provider: AiProvider.gemini,
      createdAt: time,
      updatedAt: time,
    );
    await openRouter.saveProject(first);
    await openRouter.saveProject(second);
    await gemini.saveProject(otherProvider);
    final memory = UserMemory(
      id: 'fact',
      text: 'Keep this project separate',
      createdAt: time,
      updatedAt: time,
    );
    await openRouter.saveProjectMemory(first.id, memory);

    expect(await openRouter.projectMemories(first.id), [memory]);
    expect(await openRouter.projectMemories(second.id), isEmpty);
    expect(await openRouter.projectMemories(otherProvider.id), isEmpty);
    expect(await gemini.projectMemories(otherProvider.id), isEmpty);
    await expectLater(
      openRouter.saveProjectMemory(otherProvider.id, memory),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'project selection and membership stay isolated for all providers',
    () async {
      final repositories = {
        for (final provider in AiProvider.values)
          provider: ProviderChatRepository(repository: raw, provider: provider),
      };
      String chatId(AiProvider provider) => switch (provider) {
        AiProvider.openRouter => 'chat',
        AiProvider.gemini => 'gemini:chat',
        AiProvider.groq => 'groq:chat',
        AiProvider.nvidia => 'nvidia:chat',
      };
      String projectId(AiProvider provider) => 'project-${provider.name}';

      for (final provider in AiProvider.values) {
        final repository = repositories[provider]!;
        await repository.saveProject(
          Project(
            id: projectId(provider),
            name: '${provider.label} project',
            provider: provider,
            createdAt: time,
            updatedAt: time,
          ),
        );
        await repository.saveConversation(
          Conversation(
            id: chatId(provider),
            title: '${provider.label} chat',
            createdAt: time,
            updatedAt: time,
            projectId: projectId(provider),
          ),
        );
        await repository.setSetting('active_project_id', projectId(provider));
      }

      for (final provider in AiProvider.values) {
        final repository = repositories[provider]!;
        final restored = ProjectsCubit(
          repository: repository,
          provider: provider,
          removeProjectFiles: (_) async {},
        );
        await restored.load();
        expect(restored.state.activeProjectId, projectId(provider));
        expect(restored.state.projects.single.provider, provider);
        expect((await repository.conversations()).single.id, chatId(provider));
        for (final other in AiProvider.values.where(
          (item) => item != provider,
        )) {
          expect(await repository.project(projectId(other)), isNull);
          expect(await repository.conversation(chatId(other)), isNull);
          await expectLater(
            repository.moveConversationToProject(
              chatId(provider),
              projectId(other),
            ),
            throwsStateError,
          );
        }
        await restored.close();
      }

      await repositories[AiProvider.nvidia]!.deleteProject(
        projectId(AiProvider.nvidia),
      );
      expect(
        (await repositories[AiProvider.nvidia]!.conversation(
          chatId(AiProvider.nvidia),
        ))?.projectId,
        isNull,
      );
      expect(
        (await repositories[AiProvider.openRouter]!.conversation(
          chatId(AiProvider.openRouter),
        ))?.projectId,
        projectId(AiProvider.openRouter),
      );
    },
  );

  test(
    'conversations can be moved between projects or back to General',
    () async {
      final first = Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: time,
        updatedAt: time,
      );
      final second = Project(
        id: 'biology',
        name: 'Biology',
        provider: AiProvider.openRouter,
        createdAt: time,
        updatedAt: time,
      );
      await openRouter.saveProject(first);
      await openRouter.saveProject(second);
      await openRouter.saveConversation(
        Conversation(
          id: 'chat',
          title: 'Question',
          createdAt: time,
          updatedAt: time,
          projectId: first.id,
        ),
      );

      await openRouter.moveConversationToProject('chat', second.id);
      expect((await openRouter.conversation('chat'))!.projectId, second.id);
      await openRouter.moveConversationToProject('chat', null);
      expect((await openRouter.conversation('chat'))!.projectId, isNull);
    },
  );

  test('a move into a deleted project is rejected atomically', () async {
    final project = Project(
      id: 'physics',
      name: 'Physics',
      provider: AiProvider.openRouter,
      createdAt: time,
      updatedAt: time,
    );
    await raw.saveProject(project);
    await raw.saveConversation(
      Conversation(
        id: 'chat',
        title: 'Question',
        createdAt: time,
        updatedAt: time,
      ),
    );
    await raw.deleteProject(project.id);

    await expectLater(
      raw.moveConversationToProject('chat', project.id),
      throwsStateError,
    );
    expect((await raw.conversation('chat'))?.projectId, isNull);
  });

  test(
    'saving a stale chat cannot undo a move or resurrect a project',
    () async {
      final project = Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: time,
        updatedAt: time,
      );
      await openRouter.saveProject(project);
      final original = Conversation(
        id: 'chat',
        title: 'Question',
        createdAt: time,
        updatedAt: time,
        projectId: project.id,
      );
      await openRouter.saveConversation(original);
      await openRouter.moveConversationToProject(original.id, null);
      await openRouter.saveConversation(original.copyWith(title: 'Follow-up'));
      expect((await openRouter.conversation('chat'))?.projectId, isNull);

      await openRouter.deleteProject(project.id);
      await openRouter.saveConversation(original.copyWith(title: 'Finished'));
      final saved = await openRouter.conversation('chat');
      expect(saved?.projectId, isNull);
      expect(saved?.title, 'Finished');
    },
  );

  test('version 2 databases migrate existing chats to general', () async {
    final dir = await Directory.systemTemp.createTemp('project_migration');
    final path = '${dir.path}/chat.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE conversations (
              id TEXT PRIMARY KEY, title TEXT NOT NULL,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
            )''');
          await db.execute('''CREATE TABLE messages (
              id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
              role TEXT NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL,
              model_id TEXT, status TEXT NOT NULL, error_text TEXT, note TEXT,
              live_data INTEGER NOT NULL DEFAULT 0, sources TEXT
            )''');
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.insert('conversations', {
            'id': 'existing',
            'title': 'Existing chat',
            'created_at': time.millisecondsSinceEpoch,
            'updated_at': time.millisecondsSinceEpoch,
          });
          await db.insert('messages', {
            'id': 'existing-message',
            'conversation_id': 'existing',
            'role': 'user',
            'content': 'Keep this',
            'created_at': time.millisecondsSinceEpoch,
            'status': 'complete',
          });
        },
      ),
    );
    await old.close();

    final migrated = await SqfliteChatRepository.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(migrated.close);
    final conversation = await migrated.conversation('existing');
    expect(conversation!.projectId, isNull);
    expect((await migrated.messages('existing')).single.content, 'Keep this');
    await Directory(dir.path).delete(recursive: true);
  });
}
