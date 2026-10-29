import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/ai_model.dart';
import '../../data/openrouter/openrouter_client.dart';
import '../../data/openrouter/openrouter_exception.dart';
import '../../data/storage/chat_repository.dart';

enum ModelsStatus { initial, loading, loaded, failure }

class ModelsState extends Equatable {
  const ModelsState({
    this.status = ModelsStatus.initial,
    this.models = const [],
    this.selectedId,
    this.autoFallback = true,
    this.liveData = false,
    this.favoriteIds = const {},
    this.error,
  });

  final ModelsStatus status;
  final bool autoFallback;

  /// Give models free live-data tools (date/time, reading web pages).
  final bool liveData;
  final Set<String> favoriteIds;
  final List<AiModel> models;
  final String? selectedId;
  final String? error;

  AiModel? get selected {
    for (final m in models) {
      if (m.id == selectedId) return m;
    }
    return null;
  }

  AiModel? byId(String? id) {
    for (final m in models) {
      if (m.id == id) return m;
    }
    return null;
  }

  bool isFavorite(String id) => favoriteIds.contains(id);

  /// Models to try, in order, if [modelId] fails: the auto router first,
  /// then favorites, then the remaining free models.
  /// Whether live data applies to [modelId] (on, and the model has tools).
  bool liveDataFor(String? modelId) =>
      liveData && (byId(modelId)?.supportsTools ?? false);

  List<String> fallbackIdsFor(String modelId, {bool requireTools = false}) {
    if (!autoFallback) return const [];
    final others = models
        .where((m) => m.id != modelId && (!requireTools || m.supportsTools))
        .toList();
    int rank(AiModel m) => m.isAutoRouter ? 0 : (isFavorite(m.id) ? 1 : 2);
    final ordered = [
      for (final r in [0, 1, 2]) ...others.where((m) => rank(m) == r),
    ];
    return [for (final m in ordered) m.id];
  }

  ModelsState copyWith({
    ModelsStatus? status,
    List<AiModel>? models,
    String? selectedId,
    bool? autoFallback,
    bool? liveData,
    Set<String>? favoriteIds,
    String? error,
  }) => ModelsState(
    status: status ?? this.status,
    models: models ?? this.models,
    selectedId: selectedId ?? this.selectedId,
    autoFallback: autoFallback ?? this.autoFallback,
    liveData: liveData ?? this.liveData,
    favoriteIds: favoriteIds ?? this.favoriteIds,
    error: error,
  );

  @override
  List<Object?> get props => [
    status,
    models,
    selectedId,
    autoFallback,
    liveData,
    favoriteIds,
    error,
  ];
}

class ModelsCubit extends Cubit<ModelsState> {
  ModelsCubit({
    required this._client,
    required this._repository,
    this.apiKey,
    this.keyPrefix = '',
    this.modelCacheVersion = 1,
    DateTime Function()? clock,
    this.cacheTtl = const Duration(hours: 1),
  }) : assert(modelCacheVersion > 0),
       _clock = clock ?? DateTime.now,
       super(const ModelsState());

  static const _selectedKey = 'selected_model';
  static const _autoFallbackKey = 'auto_fallback';
  static const _favoritesKey = 'favorite_models';
  static const _liveDataKey = 'live_data';
  static const _cacheKey = 'free_models_cache';
  static const _cacheAtKey = 'free_models_cache_at';

  final String keyPrefix;
  final int modelCacheVersion;
  final String Function()? apiKey;
  final ChatClient _client;
  final ChatRepository _repository;
  final DateTime Function() _clock;
  final Duration cacheTtl;

  String _key(String key) => '$keyPrefix$key';

  String _cacheStorageKey(String key) => _key(
    modelCacheVersion == 1 ? key : '${key}_v$modelCacheVersion',
  );

  /// Loads free models, using a cached list when fresh or when offline.
  Future<void> load({bool forceRefresh = false}) async {
    emit(state.copyWith(status: ModelsStatus.loading));
    final cached = await _readCache();

    List<AiModel>? models;
    String? error;
    if (!forceRefresh &&
        cached != null &&
        cached.$2 &&
        cached.$1.isNotEmpty) {
      models = cached.$1;
    } else {
      try {
        models = await _client.listFreeModels(apiKey: apiKey?.call());
        if (models.isNotEmpty) await _writeCache(models);
      } on OpenRouterException catch (e) {
        error = e.friendlyMessage;
        models = cached?.$1;
      }
    }

    if (models == null || models.isEmpty) {
      emit(
        state.copyWith(
          status: ModelsStatus.failure,
          error: error ?? 'No free models are available right now.',
        ),
      );
      return;
    }

    final saved = await _repository.getSetting(_key(_selectedKey));
    final current = state.selectedId ?? saved;
    final selectedId = models.any((m) => m.id == current)
        ? current!
        : models.first.id;
    final autoFallback =
        await _repository.getSetting(_key(_autoFallbackKey)) != 'false';
    emit(
      ModelsState(
        status: ModelsStatus.loaded,
        models: models,
        selectedId: selectedId,
        autoFallback: autoFallback,
        liveData: await _repository.getSetting(_key(_liveDataKey)) == 'true',
        favoriteIds: await _readFavorites(),
        error: error,
      ),
    );
  }

  Future<void> setLiveData(bool enabled) async {
    emit(state.copyWith(liveData: enabled, error: state.error));
    await _repository.setSetting(_key(_liveDataKey), '$enabled');
  }

  Future<void> toggleFavorite(String modelId) async {
    final favorites = {...state.favoriteIds};
    if (!favorites.remove(modelId)) favorites.add(modelId);
    emit(state.copyWith(favoriteIds: favorites, error: state.error));
    await _repository.setSetting(
      _key(_favoritesKey),
      jsonEncode(favorites.toList()),
    );
  }

  Future<Set<String>> _readFavorites() async {
    final raw = await _repository.getSetting(_key(_favoritesKey));
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as List<dynamic>).cast<String>().toSet();
    } on Object {
      return const {};
    }
  }

  Future<void> setAutoFallback(bool enabled) async {
    emit(state.copyWith(autoFallback: enabled, error: state.error));
    await _repository.setSetting(_key(_autoFallbackKey), '$enabled');
  }

  Future<void> select(String modelId) async {
    if (!state.models.any((m) => m.id == modelId)) return;
    emit(state.copyWith(selectedId: modelId, error: state.error));
    await _repository.setSetting(_key(_selectedKey), modelId);
  }

  Future<(List<AiModel>, bool)?> _readCache() async {
    final raw = await _repository.getSetting(_cacheStorageKey(_cacheKey));
    final at = int.tryParse(
      await _repository.getSetting(_cacheStorageKey(_cacheAtKey)) ?? '',
    );
    if (raw == null || at == null) return null;
    try {
      final models = (jsonDecode(raw) as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(AiModel.fromJson)
          .toList();
      final age = _clock().difference(DateTime.fromMillisecondsSinceEpoch(at));
      return (models, age < cacheTtl);
    } on Object {
      return null;
    }
  }

  Future<void> _writeCache(List<AiModel> models) async {
    await _repository.setSetting(
      _cacheStorageKey(_cacheKey),
      jsonEncode(models.map((m) => m.toJson()).toList()),
    );
    await _repository.setSetting(
      _cacheStorageKey(_cacheAtKey),
      '${_clock().millisecondsSinceEpoch}',
    );
  }
}
