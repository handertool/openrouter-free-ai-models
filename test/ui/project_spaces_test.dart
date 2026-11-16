import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/app.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/chat_message.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/models/project_document.dart';
import 'package:openrouter_free_ai_models/data/storage/api_key_storage.dart';

import '../helpers/fakes.dart';

class _FailingProjectRepository extends InMemoryChatRepository {
  bool failSave = false;
  bool failSelection = false;
  bool failLoad = false;

  @override
  Future<List<Project>> projects({AiProvider? provider}) async {
    if (failLoad) throw Exception('Project storage unavailable');
    return super.projects(provider: provider);
  }

  @override
  Future<void> saveProject(Project project) async {
    if (failSave) throw Exception('Project storage failed');
    await super.saveProject(project);
  }

  @override
  Future<void> setSetting(String key, String value) async {
    if (failSelection && key == 'active_project_id') {
      throw Exception('Project selection storage failed');
    }
    await super.setSetting(key, value);
  }
}

class _DelayedConversationRepository extends InMemoryChatRepository {
  _DelayedConversationRepository(this.delayedKey);

  final String delayedKey;
  final readStarted = Completer<void>();
  final releaseRead = Completer<void>();

  @override
  Future<String?> getSetting(String key) async {
    if (key == delayedKey && !readStarted.isCompleted) {
      readStarted.complete();
      await releaseRead.future;
    }
    return super.getSetting(key);
  }
}

class _DelayedProjectSelectionRepository extends InMemoryChatRepository {
  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();

  @override
  Future<void> setSetting(String key, String value) async {
    if (key == 'active_project_id' &&
        value == 'physics' &&
        !writeStarted.isCompleted) {
      writeStarted.complete();
      await releaseWrite.future;
    }
    await super.setSetting(key, value);
  }
}

class _DelayedMoveRepository extends InMemoryChatRepository {
  final moveStarted = Completer<void>();
  final releaseMove = Completer<void>();

  @override
  Future<void> moveConversationToProject(
    String conversationId,
    String? projectId,
  ) async {
    moveStarted.complete();
    await releaseMove.future;
    await super.moveConversationToProject(conversationId, projectId);
  }
}

class _DelayedSaveRepository extends InMemoryChatRepository {
  bool delaySave = false;
  final saveStarted = Completer<void>();
  final releaseSave = Completer<void>();

  @override
  Future<void> saveConversation(Conversation conversation) async {
    if (delaySave && !saveStarted.isCompleted) {
      saveStarted.complete();
      await releaseSave.future;
    }
    await super.saveConversation(conversation);
  }
}

class _FailingConversationRepository extends InMemoryChatRepository {
  bool failRestore = true;

  @override
  Future<String?> getSetting(String key) async {
    if (failRestore && key == 'active_conversation_id_general') {
      throw Exception('Conversation settings unavailable');
    }
    return super.getSetting(key);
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
    FlutterSecureStorage.setMockInitialValues({'openrouter_api_key': 'key'});
    await tester.pumpWidget(
      FreeChatApp(
        client: FakeOpenRouterClient(models: testModels),
        keyStorage: ApiKeyStorage(),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openNewProject(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('createProjectButton')));
    await tester.pumpAndSettle();
  }

  Future<void> selectProjectRow(WidgetTester tester, String projectId) async {
    await tester.tap(find.byKey(Key('projectRow_$projectId')));
    await tester.pumpAndSettle();
  }

  ProjectDocument _projectDocument(String projectId, String name) {
    final now = DateTime(2026);
    return ProjectDocument(
      id: 'doc-$name',
      projectId: projectId,
      name: name,
      contentHash: 'hash-$name',
      storageReference: 'ref-$name',
      pageCount: 2,
      status: ProjectDocumentStatus.ready,
      createdAt: now,
      updatedAt: now,
    );
  }

  testWidgets('projects are listed with separate create and active actions', (
    tester,
  ) async {
    final repository = InMemoryChatRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    repository.settings['active_project_id'] = 'physics';
    await pumpApp(tester, repository);

    expect(find.byKey(const Key('projectRow_general')), findsOneWidget);
    expect(find.byKey(const Key('projectRow_physics')), findsOneWidget);
    expect(find.byKey(const Key('createProjectButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('activeProjectMenu')));
    await tester.pumpAndSettle();
    expect(find.text('Rename project'), findsOneWidget);
    expect(find.text('Delete project'), findsOneWidget);
    expect(find.text('Project files'), findsNothing);
  });

  testWidgets('project creation action fits at large text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repository = InMemoryChatRepository();
    await pumpApp(tester, repository, size: const Size(320, 640));

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('createProjectButton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide Sources pane follows the active project', (tester) async {
    final repository = InMemoryChatRepository();
    final now = DateTime(2026);
    for (final (id, name) in [('physics', 'Physics'), ('biology', 'Biology')]) {
      await repository.saveProject(
        Project(
          id: id,
          name: name,
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await repository.saveProjectDocument(
      _projectDocument('physics', 'physics-notes.pdf'),
    );
    await repository.saveProjectDocument(
      _projectDocument('biology', 'biology-notes.pdf'),
    );
    repository.settings['active_project_id'] = 'physics';
    await pumpApp(tester, repository);

    expect(find.byKey(const Key('projectSourcesPanel')), findsOneWidget);
    expect(find.text('physics-notes.pdf'), findsOneWidget);
    expect(find.text('biology-notes.pdf'), findsNothing);
    await selectProjectRow(tester, 'biology');
    expect(find.text('biology-notes.pdf'), findsOneWidget);
    expect(find.text('physics-notes.pdf'), findsNothing);
    await selectProjectRow(tester, 'general');
    expect(find.byKey(const Key('projectSourcesPanel')), findsNothing);
    expect(find.text('biology-notes.pdf'), findsNothing);
    expect(find.byKey(const Key('openProjectSources')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(839, 900),
    const Size(840, 900),
    const Size(1239, 900),
    const Size(1240, 900),
  ]) {
    testWidgets('Sources access is responsive at $size', (tester) async {
      final repository = InMemoryChatRepository();
      final now = DateTime(2026);
      await repository.saveProject(
        Project(
          id: 'physics',
          name: 'Physics',
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repository.saveProjectDocument(
        _projectDocument('physics', 'physics-notes.pdf'),
      );
      repository.settings['active_project_id'] = 'physics';
      await pumpApp(tester, repository, size: size);

      if (size.width >= 1240) {
        expect(find.text('physics-notes.pdf'), findsOneWidget);
        expect(find.byKey(const Key('openProjectSources')), findsNothing);
      } else {
        final sourcesAction = find.byKey(const Key('openProjectSources'));
        expect(sourcesAction, findsOneWidget);
        if (size.width < 360) {
          expect(find.byTooltip('Sources'), findsOneWidget);
        } else {
          expect(find.text('Sources'), findsOneWidget);
        }
        await tester.tap(sourcesAction);
        await tester.pumpAndSettle();
        expect(find.text('Sources'), findsOneWidget);
        expect(find.text('physics-notes.pdf'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(1240, 900)]) {
    testWidgets('General has no Sources surface at $size', (tester) async {
      final repository = InMemoryChatRepository();
      final now = DateTime(2026);
      await repository.saveProject(
        Project(
          id: 'physics',
          name: 'Physics',
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
      repository.settings.remove('active_project_id');
      await pumpApp(tester, repository, size: size);

      expect(find.byKey(const Key('openProjectSources')), findsNothing);
      expect(find.text('Sources'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('blank project names show a validation message', (tester) async {
    final repository = InMemoryChatRepository();
    await pumpApp(tester, repository);
    await openNewProject(tester);
    await tester.enterText(find.byKey(const Key('projectNameField')), '  ');
    await tester.tap(find.byKey(const Key('saveProjectButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('Project names must be 1 to 60 characters.'),
      findsOneWidget,
    );
    expect(repository.projectsById, isEmpty);
  });

  testWidgets('project load errors block new chats and allow retry', (
    tester,
  ) async {
    final repository = _FailingProjectRepository()..failLoad = true;
    await pumpApp(tester, repository);
    expect(find.text('Could not load project spaces.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('composerField')),
      'Keep draft',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.conversationsById, isEmpty);
    expect(find.text('Keep draft'), findsOneWidget);
    repository.failLoad = false;
    await tester.tap(find.byKey(const Key('retryProjectsButton')));
    await tester.pumpAndSettle();
    expect(find.text('General'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.conversationsById.values.single.projectId, isNull);
    expect(
      repository.allMessages.any((message) => message.content == 'Keep draft'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'project creation storage errors are visible and do not change selection',
    (tester) async {
      final repository = _FailingProjectRepository()..failSave = true;
      await pumpApp(tester, repository);
      await openNewProject(tester);
      await tester.enterText(
        find.byKey(const Key('projectNameField')),
        'Physics',
      );
      await tester.tap(find.byKey(const Key('saveProjectButton')));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not create the project. Please try again.'),
        findsOneWidget,
      );
      expect(repository.projectsById, isEmpty);
      expect(find.text('General'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a draft waits for startup chat restoration', (tester) async {
    final repository = _DelayedConversationRepository(
      'active_conversation_id_general',
    );
    final now = DateTime(2026);
    await repository.saveConversation(
      Conversation(
        id: 'existing',
        title: 'Existing chat',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveMessage(
      ChatMessage(
        id: 'existing-message',
        conversationId: 'existing',
        role: ChatRole.user,
        content: 'Earlier question',
        createdAt: now,
      ),
    );
    repository.settings['active_conversation_id_general'] = 'existing';
    await pumpApp(tester, repository);
    await repository.readStarted.future;

    await tester.enterText(
      find.byKey(const Key('composerField')),
      'New question',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.allMessages, hasLength(1));
    expect(find.text('New question'), findsOneWidget);

    repository.releaseRead.complete();
    await tester.pumpAndSettle();
    expect(find.text('Earlier question'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(
      repository.allMessages
          .singleWhere((message) => message.content == 'New question')
          .conversationId,
      'existing',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('conversation restore errors are visible and retryable', (
    tester,
  ) async {
    final repository = _FailingConversationRepository();
    final now = DateTime(2026);
    await repository.saveConversation(
      Conversation(
        id: 'existing',
        title: 'Existing chat',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveMessage(
      ChatMessage(
        id: 'message',
        conversationId: 'existing',
        role: ChatRole.user,
        content: 'Earlier question',
        createdAt: now,
      ),
    );
    repository.settings['active_conversation_id_general'] = 'existing';
    await pumpApp(tester, repository);
    expect(
      find.textContaining('Could not load this project chat'),
      findsWidgets,
    );
    await tester.enterText(
      find.byKey(const Key('composerField')),
      'Keep draft',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(find.text('Keep draft'), findsOneWidget);
    expect(repository.allMessages, hasLength(1));

    repository.failRestore = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Earlier question'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(
      repository.allMessages
          .singleWhere((message) => message.content == 'Keep draft')
          .conversationId,
      'existing',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a draft waits for the selected project chat', (tester) async {
    final repository = _DelayedConversationRepository(
      'active_conversation_id_physics',
    );
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    for (final (id, projectId) in [
      ('general-chat', null),
      ('physics-chat', 'physics'),
    ]) {
      await repository.saveConversation(
        Conversation(
          id: id,
          title: id,
          createdAt: now,
          updatedAt: now,
          projectId: projectId,
        ),
      );
      await repository.saveMessage(
        ChatMessage(
          id: '$id-message',
          conversationId: id,
          role: ChatRole.user,
          content: '$id question',
          createdAt: now,
        ),
      );
    }

    repository.settings['active_conversation_id_general'] = 'general-chat';
    repository.settings['active_conversation_id_physics'] = 'physics-chat';
    await pumpApp(tester, repository);
    await selectProjectRow(tester, 'physics');
    await repository.readStarted.future;

    await tester.enterText(
      find.byKey(const Key('composerField')),
      'Physics question',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.allMessages, hasLength(2));
    expect(find.text('Physics question'), findsOneWidget);

    repository.releaseRead.complete();
    await tester.pumpAndSettle();
    expect(find.text('physics-chat question'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(
      repository.allMessages
          .singleWhere((message) => message.content == 'Physics question')
          .conversationId,
      'physics-chat',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a draft waits while a project selection is being saved', (
    tester,
  ) async {
    final repository = _DelayedProjectSelectionRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveConversation(
      Conversation(
        id: 'general-chat',
        title: 'General chat',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveMessage(
      ChatMessage(
        id: 'general-message',
        conversationId: 'general-chat',
        role: ChatRole.user,
        content: 'General question',
        createdAt: now,
      ),
    );
    repository.settings['active_conversation_id_general'] = 'general-chat';
    await pumpApp(tester, repository);
    await selectProjectRow(tester, 'physics');
    await repository.writeStarted.future;

    await tester.enterText(
      find.byKey(const Key('composerField')),
      'Physics draft',
    );
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.allMessages, hasLength(1));
    expect(find.text('Physics draft'), findsOneWidget);

    repository.releaseWrite.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    final sent = repository.allMessages.singleWhere(
      (message) => message.content == 'Physics draft',
    );
    expect(
      repository.conversationsById[sent.conversationId]?.projectId,
      'physics',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a delayed move does not override a newer project switch', (
    tester,
  ) async {
    final repository = _DelayedMoveRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    for (final (id, projectId) in [
      ('general-chat', null),
      ('physics-chat', 'physics'),
    ]) {
      await repository.saveConversation(
        Conversation(
          id: id,
          title: id,
          createdAt: now,
          updatedAt: now,
          projectId: projectId,
        ),
      );
      await repository.saveMessage(
        ChatMessage(
          id: '$id-message',
          conversationId: id,
          role: ChatRole.user,
          content: '$id question',
          createdAt: now,
        ),
      );
    }
    repository.settings['active_conversation_id_general'] = 'general-chat';
    repository.settings['active_conversation_id_physics'] = 'physics-chat';
    await pumpApp(tester, repository);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Physics'));
    await tester.pumpAndSettle();
    await repository.moveStarted.future;

    await selectProjectRow(tester, 'physics');
    expect(find.text('physics-chat question'), findsOneWidget);
    repository.releaseMove.complete();
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composerField')), 'Follow-up');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(
      repository.allMessages
          .singleWhere((message) => message.content == 'Follow-up')
          .conversationId,
      'physics-chat',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a project cannot be switched while a message is being saved', (
    tester,
  ) async {
    final repository = _DelayedSaveRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await pumpApp(tester, repository);
    repository.delaySave = true;
    addTearDown(() {
      if (!repository.releaseSave.isCompleted) {
        repository.releaseSave.complete();
      }
    });
    await tester.enterText(find.byKey(const Key('composerField')), 'Question');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    await repository.saveStarted.future;

    await selectProjectRow(tester, 'physics');
    expect(repository.settings['active_project_id'], isNot('physics'));
    repository.releaseSave.complete();
    await tester.pumpAndSettle();
    expect(repository.conversationsById.values.single.projectId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a provider cannot be switched while a message is being saved', (
    tester,
  ) async {
    final repository = _DelayedSaveRepository();
    await pumpApp(tester, repository);
    repository.delaySave = true;
    addTearDown(() {
      if (!repository.releaseSave.isCompleted) {
        repository.releaseSave.complete();
      }
    });
    await tester.enterText(find.byKey(const Key('composerField')), 'Question');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    await repository.saveStarted.future;

    final selector = find.byKey(const Key('providerToggle'));
    if (tester.widget(selector) is PopupMenuButton<AiProvider>) {
      await tester.tap(selector);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Gemini').last);
    await tester.pumpAndSettle();
    expect(repository.settings['ai_provider'], isNot('gemini'));
    expect(find.byKey(const Key('composerField')), findsOneWidget);
    repository.releaseSave.complete();
    await tester.pumpAndSettle();
    expect(repository.conversationsById.values.single.projectId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a draft waits while its conversation is being moved', (
    tester,
  ) async {
    final repository = _DelayedMoveRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveConversation(
      Conversation(
        id: 'chat',
        title: 'Saved chat',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveMessage(
      ChatMessage(
        id: 'message',
        conversationId: 'chat',
        role: ChatRole.user,
        content: 'Original question',
        createdAt: now,
      ),
    );
    repository.settings['active_conversation_id_general'] = 'chat';
    await pumpApp(tester, repository);
    addTearDown(() {
      if (!repository.releaseMove.isCompleted) {
        repository.releaseMove.complete();
      }
    });
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Physics'));
    await tester.pumpAndSettle();
    await repository.moveStarted.future;

    await tester.enterText(find.byKey(const Key('composerField')), 'New draft');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(repository.allMessages, hasLength(1));
    expect(find.text('New draft'), findsOneWidget);
    repository.releaseMove.complete();
    await tester.pumpAndSettle();
    expect(repository.conversationsById['chat']?.projectId, 'physics');
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    final sent = repository.allMessages.singleWhere(
      (message) => message.content == 'New draft',
    );
    expect(sent.conversationId, isNot('chat'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved project remains available if selecting it fails', (
    tester,
  ) async {
    final repository = _FailingProjectRepository()..failSelection = true;
    await pumpApp(tester, repository);
    await openNewProject(tester);
    await tester.enterText(
      find.byKey(const Key('projectNameField')),
      'Physics',
    );
    await tester.tap(find.byKey(const Key('saveProjectButton')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Project created, but could not be selected. Please choose it again.',
      ),
      findsOneWidget,
    );
    expect(repository.projectsById.values.single.name, 'Physics');
    expect(find.text('General'), findsOneWidget);
    final projectId = repository.projectsById.values.single.id;
    expect(find.byKey(Key('projectRow_$projectId')), findsOneWidget);
    repository.failSelection = false;
    await tester.tap(find.byKey(Key('projectRow_$projectId')));
    await tester.pumpAndSettle();
    expect(find.text('Physics'), findsOneWidget);
    expect(
      repository.settings['active_project_id'],
      repository.projectsById.values.single.id,
    );
  });

  testWidgets('deletion still shows General when saving the selection fails', (
    tester,
  ) async {
    final repository = _FailingProjectRepository();
    final now = DateTime(2026);
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveConversation(
      Conversation(
        id: 'chat',
        title: 'Gravity',
        createdAt: now,
        updatedAt: now,
        projectId: 'physics',
      ),
    );
    repository.settings['active_project_id'] = 'physics';
    await pumpApp(tester, repository);
    repository.failSelection = true;
    await tester.tap(find.byKey(const Key('activeProjectMenu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();
    expect(repository.projectsById, isEmpty);
    expect(repository.conversationsById['chat']?.projectId, isNull);
    expect(find.text('General'), findsOneWidget);
    expect(
      find.text('Project deleted, but the selection could not be saved.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(1280, 900)]) {
    testWidgets('moves a chat between General and a project at $size', (
      tester,
    ) async {
      final repository = InMemoryChatRepository();
      final now = DateTime(2026);
      await repository.saveProject(
        Project(
          id: 'physics',
          name: 'Physics',
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repository.saveConversation(
        Conversation(
          id: 'chat',
          title: 'Gravity',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repository.saveMessage(
        ChatMessage(
          id: 'message',
          conversationId: 'chat',
          role: ChatRole.user,
          content: 'Original question',
          createdAt: now,
        ),
      );
      repository.settings['active_conversation_id_general'] = 'chat';
      await pumpApp(tester, repository, size: size);

      Future<void> openPanel() async {
        if (size.width < 840) {
          await tester.tap(find.byTooltip('Open navigation menu'));
          await tester.pumpAndSettle();
        }
      }

      await openPanel();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Physics'));
      await tester.pumpAndSettle();
      expect(repository.conversationsById['chat']?.projectId, 'physics');
      expect(find.text('Gravity'), findsNothing);

      await selectProjectRow(tester, 'physics');
      await openPanel();
      await tester.tap(find.text('Gravity').last);
      await tester.pumpAndSettle();
      expect(find.text('Original question'), findsOneWidget);

      await openPanel();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to General'));
      await tester.pumpAndSettle();
      expect(repository.conversationsById['chat']?.projectId, isNull);
      expect(repository.allMessages.single.content, 'Original question');

      await selectProjectRow(tester, 'general');
      await openPanel();
      expect(find.text('Gravity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
