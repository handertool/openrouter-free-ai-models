import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/chat_context_budget.dart';
import '../../data/models/ai_provider.dart';
import '../../data/storage/chat_repository.dart';

class ContextState extends Equatable {
  const ContextState({
    this.inputTokens = 0,
    this.loaded = false,
    this.busy = false,
    this.error,
  });

  final int inputTokens;
  final bool loaded;
  final bool busy;
  final String? error;

  @override
  List<Object?> get props => [inputTokens, loaded, busy, error];
}

class ContextCubit extends Cubit<ContextState> {
  ContextCubit({required this._repository, required this.provider})
    : super(const ContextState());

  static const options = [0, 4096, 8192, 16384, 32768, 65536, 131072];
  static const _setting = 'context_input_tokens_v1';
  final ChatRepository _repository;
  final AiProvider provider;
  Future<void>? _loading;
  Future<void> _writes = Future.value();

  int get defaultInputTokens => provider == AiProvider.groq ? 4800 : 12000;

  ChatContextBudget get budget => ChatContextBudget(
    maxInputTokens: state.inputTokens == 0
        ? defaultInputTokens
        : state.inputTokens,
  );

  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    await _writes;
    if (isClosed) return;
    final prior = state;
    emit(
      ContextState(
        inputTokens: prior.inputTokens,
        loaded: prior.loaded,
        busy: true,
      ),
    );
    try {
      final raw = await _repository.getSetting(_setting);
      final tokens = raw == null ? 0 : int.tryParse(raw);
      if (tokens == null || !options.contains(tokens)) {
        throw const FormatException('Invalid saved context budget');
      }
      if (!isClosed) emit(ContextState(inputTokens: tokens, loaded: true));
    } catch (_) {
      if (!isClosed) {
        emit(
          ContextState(
            inputTokens: prior.inputTokens,
            error: 'Could not load context settings. Retry before sending a message.',
          ),
        );
      }
    }
  }

  Future<ChatContextBudget> requestBudget() async {
    if (_loading != null) await _loading;
    if (!state.loaded) await load();
    await _writes;
    if (!state.loaded) throw StateError('Context settings are unavailable.');
    return budget;
  }

  Future<bool> setInputTokens(int tokens) async {
    if (!options.contains(tokens)) {
      throw ArgumentError.value(tokens, 'tokens', 'Unsupported context budget');
    }
    if (_loading != null) await _loading;
    if (!state.loaded) await load();
    if (!state.loaded || isClosed) return false;
    var saved = false;
    final operation = _writes.then((_) async {
      if (isClosed) return;
      final prior = state.inputTokens;
      emit(ContextState(inputTokens: prior, loaded: true, busy: true));
      try {
        await _repository.setSetting(_setting, '$tokens');
        saved = true;
        if (!isClosed) emit(ContextState(inputTokens: tokens, loaded: true));
      } catch (_) {
        if (!isClosed) {
          emit(
            ContextState(
              inputTokens: prior,
              loaded: true,
              error: 'Could not save context settings. Your previous budget is unchanged.',
            ),
          );
        }
      }
    });
    _writes = operation;
    await operation;
    return saved;
  }
}
