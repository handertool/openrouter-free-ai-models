import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/ai_provider.dart';
import '../../data/storage/chat_repository.dart';

class ProviderVisibilityState extends Equatable {
  const ProviderVisibilityState({
    this.providers = const [],
    this.loaded = false,
    this.busy = false,
    this.error,
  });

  final List<AiProvider> providers;
  final bool loaded;
  final bool busy;
  final String? error;

  @override
  List<Object?> get props => [providers, loaded, busy, error];
}

class ProviderVisibilityCubit extends Cubit<ProviderVisibilityState> {
  ProviderVisibilityCubit({required this.repository})
    : super(const ProviderVisibilityState());

  static const _setting = 'visible_providers_v1';
  final ChatRepository repository;
  Future<void>? _loading;
  Future<void> _writes = Future.value();

  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    await _writes;
    if (isClosed) return;
    final previous = state;
    emit(
      ProviderVisibilityState(
        providers: previous.providers,
        loaded: previous.loaded,
        busy: true,
      ),
    );
    try {
      final raw = await repository.getSetting(_setting);
      final providers = raw == null ? AiProvider.values : _decode(raw);
      if (!isClosed) {
        emit(
          ProviderVisibilityState(
            providers: List.unmodifiable(providers),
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

  List<AiProvider> _decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List || decoded.isEmpty) {
      throw const FormatException('Invalid provider selection');
    }
    final names = <String>{};
    for (final value in decoded) {
      if (value is! String || !AiProvider.values.any((p) => p.name == value)) {
        throw const FormatException('Invalid provider selection');
      }
      names.add(value);
    }
    return [
      for (final provider in AiProvider.values)
        if (names.contains(provider.name)) provider,
    ];
  }

  void _loadFailed(ProviderVisibilityState previous) {
    if (!isClosed) {
      emit(
        ProviderVisibilityState(
          providers: previous.providers,
          loaded: previous.loaded,
          error: 'Could not load provider selection. Retry or reset it.',
        ),
      );
    }
  }

  Future<bool> setVisible(
    AiProvider provider,
    bool visible, {
    required AiProvider currentProvider,
  }) async {
    if (_loading != null) await _loading;
    if (!state.loaded) await load();
    if (!state.loaded || isClosed) return false;
    return _enqueue(() async {
      if (!visible && provider == currentProvider) {
        throw StateError('Switch providers before hiding the current one.');
      }
      final next = [
        for (final item in AiProvider.values)
          if (item == currentProvider ||
              (item == provider ? visible : state.providers.contains(item)))
            item,
      ];
      if (next.isEmpty) throw StateError('Keep at least one provider visible.');
      if (next.length == state.providers.length &&
          next.every(state.providers.contains)) {
        return true;
      }
      return _save(next);
    });
  }

  Future<bool> reset() async {
    if (_loading != null) await _loading;
    if (isClosed) return false;
    return _enqueue(() => _save(AiProvider.values));
  }

  Future<bool> _enqueue(Future<bool> Function() action) {
    final operation = _writes.then((_) => action());
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<bool> _save(List<AiProvider> providers) async {
    if (isClosed) return false;
    final previous = state;
    emit(
      ProviderVisibilityState(
        providers: previous.providers,
        loaded: previous.loaded,
        busy: true,
      ),
    );
    try {
      await repository.setSetting(
        _setting,
        jsonEncode(providers.map((provider) => provider.name).toList()),
      );
      if (!isClosed) {
        emit(
          ProviderVisibilityState(
            providers: List.unmodifiable(providers),
            loaded: true,
          ),
        );
      }
      return true;
    } on Exception {
      _saveFailed(previous);
    } on StateError {
      _saveFailed(previous);
    }
    return false;
  }

  void _saveFailed(ProviderVisibilityState previous) {
    if (!isClosed) {
      emit(
        ProviderVisibilityState(
          providers: previous.providers,
          loaded: previous.loaded,
          error: 'Could not save provider selection. Your previous choices are unchanged.',
        ),
      );
    }
  }
}
