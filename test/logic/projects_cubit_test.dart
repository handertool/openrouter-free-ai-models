import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/conversation.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/data/storage/provider_chat_repository.dart';
import 'package:openrouter_free_ai_models/logic/projects/projects_cubit.dart';

import '../helpers/fakes.dart';

class _DelayedProjectsRepository extends InMemoryChatRepository {
  final readStarted = Completer<void>();
  final releaseRead = Completer<void>();

  @override
  Future<List<Project>> projects({AiProvider? provider}) async {
    final snapshot = await super.projects(provider: provider);
    readStarted.complete();
    await releaseRead.future;
    return snapshot;
  }
}

class _DelayedSelectionRepository extends InMemoryChatRepository {
  final firstWriteStarted = Completer<void>();
  final releaseFirstWrite = Completer<void>();

  @override
  Future<void> setSetting(String key, String value) async {
    if (key == 'active_project_id' && value == 'first') {
      firstWriteStarted.complete();
      await releaseFirstWrite.future;
    }
    await super.setSetting(key, value);
  }
}

void main() {
  late InMemoryChatRepository raw;
  late ProviderChatRepository repository;
  late ProjectsCubit cubit;

  setUp(() async {
    raw = InMemoryChatRepository();
    repository = ProviderChatRepository(
      repository: raw,
      provider: AiProvider.openRouter,
    );
    cubit = ProjectsCubit(
      repository: repository,
      provider: AiProvider.openRouter,
      removeProjectFiles: (_) async {},
    );
    await cubit.load();
  });
  tearDown(() => cubit.close());

  test('create, rename and select project persists active selection', () async {
    final project = await cubit.create('Physics');
    expect(project.name, 'Physics');
    expect(cubit.state.activeProjectId, project.id);
    await cubit.rename(project.id, 'Physics notes');
    expect(cubit.state.projects.single.name, 'Physics notes');
    await cubit.select(null);
    final restored = ProjectsCubit(
      repository: repository,
      provider: AiProvider.openRouter,
      removeProjectFiles: (_) async {},
    );
    await restored.load();
    expect(restored.state.activeProjectId, isNull);
    await restored.close();
  });

  test(
    'deleting selected project switches to General and preserves chats',
    () async {
      final project = await cubit.create('Biology');
      await repository.saveConversation(
        Conversation(
          id: 'chat',
          title: 'Cell',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          projectId: project.id,
        ),
      );
      await cubit.delete(project.id);
      expect(cubit.state.activeProjectId, isNull);
      expect(cubit.state.projects, isEmpty);
      expect((await repository.conversation('chat'))!.projectId, isNull);
    },
  );

  test('blank names are rejected and General is the default', () async {
    expect(cubit.state.activeProjectId, isNull);
    await expectLater(cubit.create('  '), throwsArgumentError);
    expect(cubit.state.projects, isEmpty);
  });

  test(
    'creating a project while the initial list loads preserves both',
    () async {
      final delayed = _DelayedProjectsRepository();
      final now = DateTime(2026);
      await delayed.saveProject(
        Project(
          id: 'existing',
          name: 'Existing',
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final projects = ProjectsCubit(
        repository: delayed,
        provider: AiProvider.openRouter,
        removeProjectFiles: (_) async {},
        idGenerator: () => 'new',
      );
      final loading = projects.load();
      await delayed.readStarted.future;
      final creating = projects.create('New');
      await Future<void>.delayed(Duration.zero);
      delayed.releaseRead.complete();
      await loading;
      await creating;
      expect(
        projects.state.projects.map((project) => project.id),
        containsAll(['existing', 'new']),
      );
      expect(projects.state.activeProjectId, 'new');
      await projects.close();
    },
  );

  for (final action in ['select', 'rename', 'delete']) {
    test('$action waits until the initial project list has loaded', () async {
      final delayed = _DelayedProjectsRepository();
      final now = DateTime(2026);
      await delayed.saveProject(
        Project(
          id: 'existing',
          name: 'Existing',
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final projects = ProjectsCubit(
        repository: delayed,
        provider: AiProvider.openRouter,
        removeProjectFiles: (_) async {},
      );
      final loading = projects.load();
      await delayed.readStarted.future;
      final operation = switch (action) {
        'select' => projects.select('existing'),
        'rename' => projects.rename('existing', 'Renamed'),
        _ => projects.delete('existing'),
      };
      delayed.releaseRead.complete();
      await loading;
      await operation;
      switch (action) {
        case 'select':
          expect(projects.state.activeProjectId, 'existing');
        case 'rename':
          expect(projects.state.projects.single.name, 'Renamed');
        case 'delete':
          expect(projects.state.projects, isEmpty);
          expect(await delayed.project('existing'), isNull);
      }
      await projects.close();
    });
  }

  test(
    'rapid selections persist the most recently requested project',
    () async {
      final delayed = _DelayedSelectionRepository();
      final now = DateTime(2026);
      for (final id in ['first', 'second']) {
        await delayed.saveProject(
          Project(
            id: id,
            name: id,
            provider: AiProvider.openRouter,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      final projects = ProjectsCubit(
        repository: delayed,
        provider: AiProvider.openRouter,
        removeProjectFiles: (_) async {},
      );
      await projects.load();
      final first = projects.select('first');
      await delayed.firstWriteStarted.future;
      final second = projects.select('second');
      await Future<void>.delayed(Duration.zero);
      delayed.releaseFirstWrite.complete();
      await Future.wait([first, second]);
      expect(projects.state.activeProjectId, 'second');
      expect(delayed.settings['active_project_id'], 'second');
      await projects.close();
    },
  );

  test('deleting a project waits for an in-flight selection of it', () async {
    final delayed = _DelayedSelectionRepository();
    final now = DateTime(2026);
    await delayed.saveProject(
      Project(
        id: 'first',
        name: 'First',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final projects = ProjectsCubit(
      repository: delayed,
      provider: AiProvider.openRouter,
      removeProjectFiles: (_) async {},
    );
    await projects.load();
    final selecting = projects.select('first');
    await delayed.firstWriteStarted.future;
    final deleting = projects.delete('first');
    await Future<void>.delayed(Duration.zero);
    delayed.releaseFirstWrite.complete();
    await Future.wait([selecting, deleting]);
    expect(projects.state.projects, isEmpty);
    expect(projects.state.activeProjectId, isNull);
    expect(delayed.settings['active_project_id'], isEmpty);
    await projects.close();
  });

  test('file cleanup failure keeps the project available', () async {
    final project = await cubit.create('Research');
    final cleanupChecked = Completer<void>();
    final failing = ProjectsCubit(
      repository: repository,
      provider: AiProvider.openRouter,
      removeProjectFiles: (projectId) async {
        expect(await repository.project(projectId), isNotNull);
        cleanupChecked.complete();
        throw StateError('Local PDF storage is unavailable.');
      },
    );
    await failing.load();

    await expectLater(failing.delete(project.id), throwsA(isA<StateError>()));

    await cleanupChecked.future;
    expect(await repository.project(project.id), isNotNull);
    expect(failing.state.projects.single.id, project.id);
    expect(failing.state.activeProjectId, project.id);
    await failing.close();
  });
}
