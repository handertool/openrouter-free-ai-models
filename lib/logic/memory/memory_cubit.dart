import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/ai_profile.dart';
import '../../data/storage/chat_repository.dart';

class MemoryState extends Equatable {
  const MemoryState({
    this.profile = const AiProfile(),
    this.loaded = false,
    this.busy = false,
    this.error,
  });
  final AiProfile profile;
  final bool loaded;
  final bool busy;
  final String? error;

  @override
  List<Object?> get props => [profile, loaded, busy, error];
}

class MemoryCubit extends Cubit<MemoryState> {
  MemoryCubit({required this._repository}) : super(const MemoryState());
  final ChatRepository _repository;
  Future<void>? _loading;
  Future<void>? _writes;

  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    emit(MemoryState(profile: state.profile, loaded: state.loaded, busy: true));
    try {
      final raw = await _repository.getSetting('ai_profile_v1');
      final profile = raw == null
          ? const AiProfile()
          : AiProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (!isClosed) emit(MemoryState(profile: profile, loaded: true));
    } catch (_) {
      if (!isClosed) {
        emit(
          MemoryState(
            profile: state.profile,
            error:
                'Could not load your AI profile. Retry before making changes.',
          ),
        );
      }
    }
  }

  Future<String?> requestContext(DateTime now, {String? projectId}) async {
    if (_writes != null) await _writes;
    if (!state.loaded || state.busy) await (_loading ?? load());
    if (!state.loaded) {
      throw StateError(
        'AI profile is unavailable. Retry loading it or turn off memory.',
      );
    }
    final projectMemories = projectId == null
        ? const <UserMemory>[]
        : await _repository.projectMemories(projectId);
    return state.profile.requestContext(now, projectMemories: projectMemories);
  }

  Future<bool> _mutate(AiProfile Function(AiProfile) update) async {
    var saved = false;
    final previousWrite = _writes;
    final completion = Completer<void>();
    final operation = completion.future;
    _writes = operation;
    try {
      if (previousWrite != null) await previousWrite;
      if (isClosed || !state.loaded) return false;
      final prior = state.profile;
      final next = update(prior);
      emit(MemoryState(profile: prior, loaded: true, busy: true));
      try {
        await _repository.setSetting(
          'ai_profile_v1',
          jsonEncode(next.toJson()),
        );
        saved = true;
        if (!isClosed) emit(MemoryState(profile: next, loaded: true));
      } catch (_) {
        if (!isClosed) {
          emit(
            MemoryState(
              profile: prior,
              loaded: true,
              error: 'Could not save your AI profile. Your previous settings are unchanged.',
            ),
          );
        }
      }
      return saved;
    } finally {
      completion.complete();
      if (identical(_writes, operation)) _writes = null;
    }
  }

  Future<bool> saveProfile(AiProfile profile) => _mutate((_) => profile);

  Future<bool> saveMemory(UserMemory memory) {
    if (memory.text.isEmpty) return Future.value(false);
    return _mutate(
      (profile) => profile.copyWith(
        memories: [
          for (final existing in profile.memories)
            if (existing.id != memory.id) existing,
          memory,
        ],
      ),
    );
  }

  Future<bool> deleteMemory(String id) => _mutate(
    (profile) => profile.copyWith(
      memories: profile.memories.where((memory) => memory.id != id).toList(),
    ),
  );

  Future<bool> setMemoryEnabled(String id, bool enabled) => _mutate(
    (profile) => profile.copyWith(
      memories: [
        for (final memory in profile.memories)
          memory.id == id
              ? memory.copyWith(enabled: enabled, updatedAt: DateTime.now())
              : memory,
      ],
    ),
  );
}
