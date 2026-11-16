import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/ai_provider.dart';
import '../../data/models/project.dart';
import '../../data/storage/chat_repository.dart';

class ProjectCreatedButNotSelected implements Exception {
  const ProjectCreatedButNotSelected(this.project, this.cause);

  final Project project;
  final Object cause;
}

class ProjectDeletedButSelectionNotSaved implements Exception {
  const ProjectDeletedButSelectionNotSaved(this.cause);

  final Object cause;
}

class ProjectsState extends Equatable {
  const ProjectsState({
    this.projects = const [],
    this.activeProjectId,
    this.loaded = false,
    this.loading = false,
    this.error,
  });

  final List<Project> projects;
  final String? activeProjectId;
  final bool loaded;
  final bool loading;
  final String? error;

  Project? get activeProject {
    for (final project in projects) {
      if (project.id == activeProjectId) return project;
    }
    return null;
  }

  @override
  List<Object?> get props => [
    projects,
    activeProjectId,
    loaded,
    loading,
    error,
  ];
}

class ProjectsCubit extends Cubit<ProjectsState> {
  ProjectsCubit({
    required this.repository,
    required this.provider,
    required this.removeProjectFiles,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _newId = idGenerator ?? const Uuid().v4,
       super(const ProjectsState());

  static const _activeProjectKey = 'active_project_id';

  final ChatRepository repository;
  final AiProvider provider;
  final Future<void> Function(String projectId) removeProjectFiles;
  final DateTime Function() _clock;
  final String Function() _newId;
  Future<void>? _loading;
  Future<void> _mutations = Future.value();
  int _pendingMutations = 0;

  bool get isMutating => _pendingMutations > 0;

  Future<T> _runMutation<T>(Future<T> Function() action) {
    _pendingMutations++;
    final operation = _mutations.then((_) => action()).whenComplete(() {
      _pendingMutations--;
    });
    // Keep later operations runnable while returning the original error to the caller.
    _mutations = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> moveConversation(
    String conversationId,
    String? projectId,
  ) async {
    _pendingMutations++;
    try {
      await repository.moveConversationToProject(conversationId, projectId);
    } finally {
      _pendingMutations--;
    }
  }

  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    if (state.loaded) return;
    if (!isClosed) emit(const ProjectsState(loading: true));
    try {
      final projects = await repository.projects();
      final savedId = await repository.getSetting(_activeProjectKey);
      final activeId = projects.any((project) => project.id == savedId)
          ? savedId
          : null;
      if (!isClosed) {
        emit(
          ProjectsState(
            projects: projects,
            activeProjectId: activeId,
            loaded: true,
          ),
        );
      }
    } on Exception {
      _loadFailed();
    } on StateError {
      _loadFailed();
    }
  }

  void _loadFailed() {
    if (!isClosed) {
      emit(const ProjectsState(error: 'Could not load project spaces.'));
    }
  }

  Future<void> _ensureLoaded() async {
    await load();
    if (!state.loaded) throw StateError('Project spaces are unavailable.');
  }

  Future<Project> create(String name) => _runMutation(() async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name');
    if (normalized.length > 60) throw ArgumentError.value(name, 'name');
    await _ensureLoaded();
    final now = _clock();
    final project = Project(
      id: _newId(),
      name: normalized,
      provider: provider,
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveProject(project);
    if (!isClosed) {
      emit(
        ProjectsState(
          projects: [...state.projects, project],
          activeProjectId: state.activeProjectId,
          loaded: true,
        ),
      );
    }
    try {
      await _select(project.id);
    } on Exception catch (error) {
      throw ProjectCreatedButNotSelected(project, error);
    } on StateError catch (error) {
      throw ProjectCreatedButNotSelected(project, error);
    }
    return project;
  });

  Future<void> rename(String id, String name) => _runMutation(() async {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name');
    if (normalized.length > 60) throw ArgumentError.value(name, 'name');
    await _ensureLoaded();
    final current = await repository.project(id);
    if (current == null) throw StateError('Project not found.');
    final updated = current.copyWith(name: normalized, updatedAt: _clock());
    await repository.saveProject(updated);
    if (!isClosed) {
      emit(
        ProjectsState(
          projects: [
            for (final project in state.projects)
              project.id == id ? updated : project,
          ],
          activeProjectId: state.activeProjectId,
          loaded: true,
        ),
      );
    }
  });

  Future<void> select(String? id) => _runMutation(() => _select(id));

  Future<void> _select(String? id) async {
    await _ensureLoaded();
    if (id != null && !state.projects.any((project) => project.id == id)) {
      throw StateError('Project not found.');
    }
    await repository.setSetting(_activeProjectKey, id ?? '');
    if (!isClosed) {
      emit(
        ProjectsState(
          projects: state.projects,
          activeProjectId: id,
          loaded: true,
        ),
      );
    }
  }

  Future<void> delete(String id) => _runMutation(() async {
    await _ensureLoaded();
    if (!state.projects.any((project) => project.id == id)) return;
    await removeProjectFiles(id);
    await repository.deleteProject(id);
    final activeId = state.activeProjectId == id ? null : state.activeProjectId;
    final clearSelection = state.activeProjectId == id;
    if (!isClosed) {
      emit(
        ProjectsState(
          projects: state.projects
              .where((project) => project.id != id)
              .toList(),
          activeProjectId: activeId,
          loaded: true,
        ),
      );
    }
    if (clearSelection) {
      try {
        await repository.setSetting(_activeProjectKey, '');
      } on Exception catch (error) {
        throw ProjectDeletedButSelectionNotSaved(error);
      } on StateError catch (error) {
        throw ProjectDeletedButSelectionNotSaved(error);
      }
    }
  });
}
