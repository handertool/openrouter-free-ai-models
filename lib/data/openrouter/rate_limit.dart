import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// `X-RateLimit-*` headers. OpenRouter sends these only on 429 responses for
/// its own platform limits; successful responses never include them.
class RateLimitHeaders extends Equatable {
  const RateLimitHeaders({this.limit, this.remaining, this.resetAt});

  final int? limit;
  final int? remaining;
  final DateTime? resetAt;

  /// Parses lower-cased header names (as provided by `package:http`).
  /// Returns null when no rate-limit headers are present.
  static RateLimitHeaders? parse(Map<String, String> headers, DateTime now) {
    final limit = int.tryParse(headers['x-ratelimit-limit'] ?? '');
    final remaining = int.tryParse(headers['x-ratelimit-remaining'] ?? '');
    final reset = num.tryParse(headers['x-ratelimit-reset'] ?? '');
    if (limit == null && remaining == null && reset == null) return null;
    return RateLimitHeaders(
      limit: limit,
      remaining: remaining,
      resetAt: reset == null ? null : _resetTime(reset, now),
    );
  }

  // Accepts epoch milliseconds, epoch seconds, or seconds from now.
  static DateTime _resetTime(num value, DateTime now) {
    if (value > 1e12) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
    }
    if (value > 1e9) {
      return DateTime.fromMillisecondsSinceEpoch(
        (value * 1000).toInt(),
        isUtc: true,
      );
    }
    return now.add(Duration(milliseconds: (value * 1000).round()));
  }

  @override
  List<Object?> get props => [limit, remaining, resetAt];
}

/// Per-minute free-model usage as currently known.
class MinuteUsage extends Equatable {
  const MinuteUsage({
    required this.limit,
    required this.remaining,
    required this.isLimitReported,
    required this.isRemainingReported,
    this.resetsAt,
  });

  final int limit;
  final int remaining;

  /// When the window frees up (next slot, or the end of a reported block).
  final DateTime? resetsAt;

  /// True once OpenRouter has reported the limit via `X-RateLimit-Limit`.
  final bool isLimitReported;

  /// True while showing OpenRouter's `X-RateLimit-Remaining` from a 429;
  /// otherwise [remaining] is estimated from this device's requests.
  final bool isRemainingReported;

  bool get isBlocked => remaining <= 0 && resetsAt != null;

  @override
  List<Object?> get props => [
    limit,
    remaining,
    resetsAt,
    isLimitReported,
    isRemainingReported,
  ];
}

/// Tracks free-model requests in a sliding window and learns the real
/// per-minute limit from OpenRouter's 429 headers.
class RateLimitTracker {
  RateLimitTracker({
    DateTime Function()? clock,
    this.window = const Duration(minutes: 1),
    this.documentedLimit = 20,
  }) : _clock = clock ?? DateTime.now;

  final Duration window;

  /// OpenRouter's documented free-model limit, used only until the real one
  /// has been reported.
  final int documentedLimit;

  final DateTime Function() _clock;
  final Queue<DateTime> _sent = Queue();
  final _changes = StreamController<MinuteUsage>.broadcast();

  int? _reportedLimit;
  int? _reportedRemaining;
  DateTime? _reportedResetAt;
  int _totalRequests = 0;

  /// Free-model requests sent since launch; lets listeners detect new ones.
  int get totalRequests => _totalRequests;

  Stream<MinuteUsage> get changes => _changes.stream;

  int get limit => _reportedLimit ?? documentedLimit;
  int? get reportedLimit => _reportedLimit;

  /// Restores a limit reported in an earlier session.
  void seedReportedLimit(int limit) {
    if (_reportedLimit != null || limit <= 0) return;
    _reportedLimit = limit;
    _notify();
  }

  void recordRequest() {
    _totalRequests++;
    _sent.add(_clock());
    _notify();
  }

  /// Records a platform 429. Missing headers fall back to "blocked for one
  /// window".
  void recordLimitHit(RateLimitHeaders headers) {
    final now = _clock();
    if (headers.limit != null && headers.limit! > 0) {
      _reportedLimit = headers.limit;
    }
    _reportedRemaining = headers.remaining ?? 0;
    final reset = headers.resetAt;
    _reportedResetAt = reset != null && reset.isAfter(now)
        ? reset
        : now.add(window);
    _notify();
  }

  MinuteUsage snapshot() {
    final now = _clock();
    _prune(now);
    final resetAt = _reportedResetAt;
    if (resetAt != null && now.isBefore(resetAt)) {
      return MinuteUsage(
        limit: limit,
        remaining: math.min(_reportedRemaining ?? 0, limit),
        resetsAt: resetAt,
        isLimitReported: _reportedLimit != null,
        isRemainingReported: true,
      );
    }
    _reportedResetAt = null;
    _reportedRemaining = null;
    return MinuteUsage(
      limit: limit,
      remaining: math.max(0, limit - _sent.length),
      resetsAt: _sent.isEmpty ? null : _sent.first.add(window),
      isLimitReported: _reportedLimit != null,
      isRemainingReported: false,
    );
  }

  /// Time until [snapshot] next changes on its own, or null when idle.
  Duration? nextChangeIn() {
    final now = _clock();
    _prune(now);
    final candidates = [
      if (_reportedResetAt != null && now.isBefore(_reportedResetAt!))
        _reportedResetAt!,
      if (_sent.isNotEmpty) _sent.first.add(window),
    ];
    if (candidates.isEmpty) return null;
    final next = candidates.reduce((a, b) => a.isBefore(b) ? a : b);
    return next.difference(now);
  }

  void _prune(DateTime now) {
    while (_sent.isNotEmpty && !now.isBefore(_sent.first.add(window))) {
      _sent.removeFirst();
    }
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(snapshot());
  }

  void dispose() => _changes.close();
}
