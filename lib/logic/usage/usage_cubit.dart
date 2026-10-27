import 'dart:async';
import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/key_info.dart';
import '../../data/openrouter/openrouter_client.dart';
import '../../data/openrouter/openrouter_exception.dart';
import '../../data/openrouter/rate_limit.dart';
import '../../data/storage/chat_repository.dart';

class UsageState extends Equatable {
  const UsageState({
    this.info,
    this.minute,
    this.pendingRequests = 0,
    this.loading = false,
    this.error,
  });

  /// Daily free-model quota as last reported by `GET /key`.
  final KeyInfo? info;

  /// Per-minute usage: reported by OpenRouter after a 429, otherwise
  /// estimated from this device's requests.
  final MinuteUsage? minute;

  /// Requests sent from this device that OpenRouter has not counted yet.
  final int pendingRequests;
  final bool loading;
  final String? error;

  /// Remaining free requests today, including not-yet-counted requests.
  int? get remainingToday {
    final remaining = info?.freeRequestsRemaining;
    return remaining == null ? null : math.max(0, remaining - pendingRequests);
  }

  int? get usedToday {
    final used = info?.freeRequestsUsed;
    return used == null ? null : used + pendingRequests;
  }

  bool get isSyncing => pendingRequests > 0;

  bool get isDailyQuotaExhausted =>
      remainingToday != null && remainingToday! <= 0;

  UsageState copyWith({
    KeyInfo? info,
    MinuteUsage? minute,
    int? pendingRequests,
    bool? loading,
    String? error,
  }) => UsageState(
    info: info ?? this.info,
    minute: minute ?? this.minute,
    pendingRequests: pendingRequests ?? this.pendingRequests,
    loading: loading ?? this.loading,
    error: error,
  );

  @override
  List<Object?> get props => [info, minute, pendingRequests, loading, error];
}

/// Keeps the free-model quota current without user interaction:
/// counts each request immediately, re-syncs with OpenRouter (which records
/// usage with a delay) until its count catches up, and refreshes periodically
/// while the app is in the foreground.
class UsageCubit extends Cubit<UsageState> {
  UsageCubit({
    required this._client,
    required this._apiKey,
    this._settings,
    this.autoRefreshInterval = const Duration(minutes: 1),
    this.syncDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 12),
      Duration(seconds: 30),
    ],
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(UsageState(minute: _client.rateLimits.snapshot())) {
    _seenRequests = _tracker.totalRequests;
    _subscription = _tracker.changes.listen((_) => _onTrackerChanged());
    unawaited(_restoreLearnedLimit());
    final interval = autoRefreshInterval;
    if (interval != null) {
      _autoTimer = Timer.periodic(interval, (_) {
        if (_foreground) unawaited(refresh());
      });
    }
  }

  static const _limitKey = 'minute_rate_limit';

  /// Background refresh period while in the foreground; null disables it.
  final Duration? autoRefreshInterval;

  /// Back-off between re-syncs while local requests are not yet counted.
  final List<Duration> syncDelays;

  final OpenRouterClient _client;

  /// Returns the current API key; read per request so key changes apply.
  final String Function() _apiKey;
  final ChatRepository? _settings;
  final DateTime Function() _clock;

  late final StreamSubscription<MinuteUsage> _subscription;
  Timer? _windowTimer;
  Timer? _autoTimer;
  Timer? _syncTimer;
  int _syncAttempt = 0;
  int _seenRequests = 0;
  bool _foreground = true;
  Future<void>? _inFlight;
  bool _refreshQueued = false;
  int? _lastServerRemaining;
  DateTime? _lastServerDay;

  RateLimitTracker get _tracker => _client.rateLimits;

  /// Fetches the quota now. Concurrent calls are coalesced.
  Future<void> refresh() async {
    if (_inFlight != null) {
      _refreshQueued = true;
      return _inFlight;
    }
    _inFlight = _fetch();
    try {
      await _inFlight;
    } finally {
      _inFlight = null;
    }
    if (_refreshQueued && !isClosed) {
      _refreshQueued = false;
      await refresh();
    }
  }

  /// Pauses periodic refreshes in the background; refreshes on return.
  void setForeground(bool foreground) {
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) unawaited(refresh());
  }

  Future<void> _fetch() async {
    if (isClosed) return;
    emit(state.copyWith(loading: true, error: state.error));
    try {
      final info = await _client.getKeyInfo(_apiKey());
      if (isClosed) return;
      final pending = _reconcile(info);
      emit(
        state.copyWith(info: info, pendingRequests: pending, loading: false),
      );
    } on OpenRouterException catch (e) {
      if (isClosed) return;
      emit(state.copyWith(loading: false, error: e.friendlyMessage));
    }
    _scheduleSync();
  }

  /// Works out how many local requests the server still hasn't counted.
  int _reconcile(KeyInfo info) {
    final now = _clock().toUtc();
    final day = DateTime.utc(now.year, now.month, now.day);
    final remaining = info.freeRequestsRemaining;
    var pending = state.pendingRequests;

    if (remaining == null ||
        _lastServerRemaining == null ||
        _lastServerDay != day) {
      // First fetch, a new UTC day, or no counter to compare: trust the server.
      pending = 0;
    } else {
      final counted = math.max(0, _lastServerRemaining! - remaining);
      pending = math.max(0, pending - counted);
    }
    if (_syncAttempt >= syncDelays.length) pending = 0;
    if (pending == 0) _syncAttempt = 0;

    _lastServerRemaining = remaining;
    _lastServerDay = day;
    return pending;
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    if (isClosed || state.pendingRequests == 0) return;
    if (_syncAttempt >= syncDelays.length) return;
    _syncTimer = Timer(syncDelays[_syncAttempt++], () => unawaited(refresh()));
  }

  void _onTrackerChanged() {
    if (isClosed) return;
    final total = _tracker.totalRequests;
    final newRequests = total - _seenRequests;
    _seenRequests = total;
    emit(
      state.copyWith(
        minute: _tracker.snapshot(),
        pendingRequests: newRequests > 0
            ? state.pendingRequests + newRequests
            : null,
        error: state.error,
      ),
    );
    if (newRequests > 0) {
      _syncAttempt = 0;
      _scheduleSync();
    }
    _scheduleWindowUpdate();
    unawaited(_persistLearnedLimit());
  }

  void _publishMinute() {
    if (isClosed) return;
    emit(state.copyWith(minute: _tracker.snapshot(), error: state.error));
    _scheduleWindowUpdate();
  }

  // Re-publish exactly when a request leaves the window or a block lifts.
  void _scheduleWindowUpdate() {
    _windowTimer?.cancel();
    final next = _tracker.nextChangeIn();
    if (next == null) return;
    _windowTimer = Timer(
      next + const Duration(milliseconds: 50),
      _publishMinute,
    );
  }

  Future<void> _restoreLearnedLimit() async {
    final saved = int.tryParse(await _settings?.getSetting(_limitKey) ?? '');
    if (saved != null) _tracker.seedReportedLimit(saved);
  }

  Future<void> _persistLearnedLimit() async {
    final reported = _tracker.reportedLimit;
    final settings = _settings;
    if (reported == null || settings == null) return;
    if (await settings.getSetting(_limitKey) != '$reported') {
      await settings.setSetting(_limitKey, '$reported');
    }
  }

  @override
  Future<void> close() async {
    _windowTimer?.cancel();
    _autoTimer?.cancel();
    _syncTimer?.cancel();
    await _subscription.cancel();
    return super.close();
  }
}
