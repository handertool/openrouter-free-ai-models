import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/models/ai_profile.dart';
import 'package:openrouter_free_ai_models/data/models/ai_provider.dart';
import 'package:openrouter_free_ai_models/data/models/project.dart';
import 'package:openrouter_free_ai_models/logic/memory/memory_cubit.dart';
import 'package:openrouter_free_ai_models/logic/memory/project_memory_cubit.dart';
import 'package:openrouter_free_ai_models/ui/ai_profile_screen.dart';
import 'package:openrouter_free_ai_models/ui/theme.dart';

import '../helpers/fakes.dart';

void main() {
  late InMemoryChatRepository repository;
  late MemoryCubit profileCubit;
  late ProjectMemoryCubit projectMemoryCubit;
  late Project project;
  final now = DateTime.utc(2026, 11, 13);

  setUp(() async {
    repository = InMemoryChatRepository();
    project = Project(
      id: 'physics',
      name: 'Physics',
      provider: AiProvider.openRouter,
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveProject(project);
    profileCubit = MemoryCubit(repository: repository);
    await profileCubit.load();
    await profileCubit.saveMemory(
      UserMemory(
        id: 'provider-memory',
        text: 'Provider-wide fact',
        createdAt: now,
        updatedAt: now,
      ),
    );
    projectMemoryCubit = ProjectMemoryCubit(
      repository: repository,
      projectId: project.id,
    );
    await projectMemoryCubit.load();
    await projectMemoryCubit.saveMemory(
      UserMemory(
        id: 'project-memory',
        text: 'Project-only fact',
        createdAt: now,
        updatedAt: now,
      ),
    );
  });

  tearDown(() async {
    await projectMemoryCubit.close();
    await profileCubit.close();
  });

  Future<void> pumpProfile(
    WidgetTester tester, {
    required Project? selectedProject,
  }) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: profileCubit),
          BlocProvider.value(value: projectMemoryCubit),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: AiProfileScreen(
            provider: AiProvider.openRouter,
            project: selectedProject,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndWaitForMutation(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    var started = false;
    final complete = projectMemoryCubit.stream.firstWhere((state) {
      if (state.busy) started = true;
      return started && !state.busy;
    });
    await tester.tap(finder);
    await tester.pumpAndSettle();
    await tester.runAsync(() => complete.timeout(const Duration(seconds: 5)));
    await tester.pumpAndSettle();
  }

  testWidgets('shows project memories separately from provider memories', (
    tester,
  ) async {
    await pumpProfile(tester, selectedProject: project);

    expect(find.text('Project memories'), findsOneWidget);
    expect(find.text('Physics'), findsWidgets);
    expect(find.text('Project-only fact'), findsOneWidget);
    expect(find.text('Provider-wide fact'), findsOneWidget);
  });

  testWidgets('General profile does not show project memories', (tester) async {
    await pumpProfile(tester, selectedProject: null);

    expect(find.text('Project memories'), findsNothing);
    expect(find.text('Project-only fact'), findsNothing);
    expect(find.text('Provider-wide fact'), findsOneWidget);
  });

  testWidgets('adds, edits, disables, and deletes project memories', (
    tester,
  ) async {
    await pumpProfile(tester, selectedProject: project);

    await tester.ensureVisible(find.byKey(const Key('addProjectMemory')));
    await tester.tap(find.byKey(const Key('addProjectMemory')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('projectMemoryTextField')),
      'New project fact',
    );
    await tapAndWaitForMutation(
      tester,
      find.byKey(const Key('saveProjectMemory')),
    );
    expect(
      projectMemoryCubit.state.memories.map((memory) => memory.text),
      contains('New project fact'),
    );

    await tapAndWaitForMutation(
      tester,
      find.byKey(const Key('projectMemoryEnabled_project-memory')),
    );
    expect(projectMemoryCubit.state.memories.first.enabled, isFalse);

    await tester.ensureVisible(
      find.byKey(const Key('editProjectMemory_project-memory')),
    );
    await tester.tap(find.byKey(const Key('editProjectMemory_project-memory')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('projectMemoryTextField')),
      'Edited project fact',
    );
    await tapAndWaitForMutation(
      tester,
      find.byKey(const Key('saveProjectMemory')),
    );
    expect(
      projectMemoryCubit.state.memories
          .singleWhere((memory) => memory.id == 'project-memory')
          .text,
      'Edited project fact',
    );

    await tapAndWaitForMutation(
      tester,
      find.byKey(const Key('deleteProjectMemory_project-memory')),
    );
    expect(
      projectMemoryCubit.state.memories.any(
        (memory) => memory.id == 'project-memory',
      ),
      isFalse,
    );
    expect(projectMemoryCubit.state.memories, hasLength(1));
  });
}
