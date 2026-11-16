import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/ai_profile.dart';
import '../../data/storage/chat_repository.dart';

class ProjectMemoryState extends Equatable {
  const ProjectMemoryState({
    this.memories = const [],
    this.loaded = false,
    this.busy = false,
    this.error,
  });

  final List<UserMemory> memories;
  final bool loaded;
  final bool busy;
  final String? error;

  @override
  List<Object?> get props => [memories, loaded, busy, error];
}

class ProjectMemoryCubit extends Cubit<ProjectMemoryState> {
  ProjectMemoryCubit({required this.repository, required this.projectId})
    : super(const ProjectMemoryState());

  final ChatRepository repository;
  final String projectId;
  Future<void>? _loading;
  Future<void>? _writes;

  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    if (_writes != null) await _writes;
    if (isClosed) return;
    final previous = state;
    emit(
      ProjectMemoryState(
        memories: previous.memories,
        loaded: previous.loaded,
        busy: true,
      ),
    );
    try {
      final memories = await repository.projectMemories(projectId);
      if (!isClosed) {
        emit(
          ProjectMemoryState(
            memories: List.unmodifiable(memories),
            loaded: true,
          ),
        );
      }
    } on Exception {
      _loadFailed(previous);
    } on StateError {
      _loadFailed(previous);
    }
  }

  void _loadFailed(ProjectMemoryState previous) {
    if (!isClosed) {
      emit(
        ProjectMemoryState(
          memories: previous.memories,
          loaded: previous.loaded,
          error:
              'Could not load this project’s memories. Retry before editing.',
        ),
      );
    }
  }

  Future<bool> saveMemory(UserMemory memory) {
    if (memory.text.isEmpty) return Future.value(false);
    return _mutate(
      (memories) => [
        for (final existing in memories)
          if (existing.id != memory.id) existing,
        memory,
      ],
      (_) => repository.saveProjectMemory(projectId, memory),
    );
  }

  Future<bool> deleteMemory(String id) => _mutate(
    (memories) => memories.where((memory) => memory.id != id).toList(),
    (_) => repository.deleteProjectMemory(projectId, id),
  );

  Future<bool> setMemoryEnabled(String id, bool enabled) => _mutate(
    (memories) => [
      for (final memory in memories)
        memory.id == id
            ? memory.copyWith(enabled: enabled, updatedAt: DateTime.now())
            : memory,
    ],
    (memories) async {
      for (final memory in memories) {
        if (memory.id == id) {
          await repository.saveProjectMemory(projectId, memory);
          return;
        }
      }
    },
  );

  Future<bool> _mutate(
    List<UserMemory> Function(List<UserMemory>) update,
    Future<void> Function(List<UserMemory>) persist,
  ) async {
    if (_loading != null) await _loading;
    if (!state.loaded) await load();
    if (!state.loaded || isClosed) return false;

    final previousWrite = _writes;
    final completion = Completer<void>();
    final operation = completion.future;
    _writes = operation;
    try {
      if (previousWrite != null) await previousWrite;
      if (isClosed) return false;
      final previous = state;
      final next = update(previous.memories);
      emit(
        ProjectMemoryState(
          memories: previous.memories,
          loaded: true,
          busy: true,
        ),
      );
      try {
        await persist(next);
        if (!isClosed) {
          emit(
            ProjectMemoryState(memories: List.unmodifiable(next), loaded: true),
          );
        }
        return true;
      } on Exception {
        _saveFailed(previous);
      } on StateError {
        _saveFailed(previous);
      }
      return false;
    } finally {
      completion.complete();
      if (identical(_writes, operation)) _writes = null;
    }
  }

  void _saveFailed(ProjectMemoryState previous) {
    if (!isClosed) {
      emit(
        ProjectMemoryState(
          memories: previous.memories,
          loaded: previous.loaded,
          error: 'Could not save this project’s memories. Your previous data is unchanged.',
        ),
      );
    }
  }
}
