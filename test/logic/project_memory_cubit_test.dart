import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/logic/memory/project_memory_cubit.dart';

import '../helpers/fakes.dart';

class _FailingProjectMemoryRepository extends InMemoryChatRepository {
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<List<UserMemory>> projectMemories(String projectId) async {
    if (failRead) throw StateError('read failed');
    return super.projectMemories(projectId);
  }

  @override
  Future<void> saveProjectMemory(String projectId, UserMemory memory) async {
    if (failWrite) throw StateError('write failed');
    await super.saveProjectMemory(projectId, memory);
  }
}

void main() {
  final now = DateTime.utc(2026, 11, 13);

  test('project memory CRUD persists only within its project', () async {
    final repository = InMemoryChatRepository();
    for (final id in ['physics', 'biology']) {
      await repository.saveProject(
        Project(
          id: id,
          name: id,
          provider: AiProvider.openRouter,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final cubit = ProjectMemoryCubit(
      repository: repository,
      projectId: 'physics',
    );
    await cubit.load();
    final memory = UserMemory(
      id: 'one',
      text: 'Use SI units',
      createdAt: now,
      updatedAt: now,
    );

    expect(await cubit.saveMemory(memory), isTrue);
    expect(cubit.state.memories, [memory]);
    expect(await repository.projectMemories('biology'), isEmpty);
    expect(await cubit.setMemoryEnabled('one', false), isTrue);
    expect(cubit.state.memories.single.enabled, isFalse);
    expect(await repository.projectMemories('physics'), cubit.state.memories);
    expect(await cubit.deleteMemory('one'), isTrue);
    expect(cubit.state.memories, isEmpty);
    await cubit.close();
  });

  test('load and save errors remain visible and retryable', () async {
    final repository = _FailingProjectMemoryRepository();
    await repository.saveProject(
      Project(
        id: 'physics',
        name: 'Physics',
        provider: AiProvider.openRouter,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final cubit = ProjectMemoryCubit(
      repository: repository,
      projectId: 'physics',
    );
    repository.failRead = true;
    await cubit.load();
    expect(cubit.state.loaded, isFalse);
    expect(cubit.state.error, isNotNull);
    repository.failRead = false;
    await cubit.load();
    expect(cubit.state.loaded, isTrue);

    repository.failWrite = true;
    final memory = UserMemory(
      id: 'one',
      text: 'Keep prior data',
      createdAt: now,
      updatedAt: now,
    );
    expect(await cubit.saveMemory(memory), isFalse);
    expect(cubit.state.memories, isEmpty);
    expect(cubit.state.error, isNotNull);
    await cubit.close();
  });
}
