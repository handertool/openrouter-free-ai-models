import 'dart:convert';

import 'rate_limit.dart';

class OpenRouterException implements Exception {
  const OpenRouterException(
    this.message, {
    this.statusCode,
    this.retryAfter,
    this.rateLimit,
    this.receivedAt,
  });

  /// Used when the request never reached OpenRouter (offline, DNS, timeout).
  const OpenRouterException.network(String detail)
    : message = 'Network error: $detail',
      statusCode = null,
      retryAfter = null,
      rateLimit = null,
      receivedAt = null;

  static const unauthorizedMessage = 'Invalid or revoked API key.';

  final String message;
  final int? statusCode;
  final Duration? retryAfter;

  /// `X-RateLimit-*` headers, present only on OpenRouter platform-limit 429s.
  final RateLimitHeaders? rateLimit;
  final DateTime? receivedAt;

  bool get isNetwork => statusCode == null;
  bool get isUnauthorized => statusCode == 401;
  bool get isRateLimited => statusCode == 429;

  /// OpenRouter's account-wide daily cap for `:free` models. Switching to
  /// another free model will not help once this is hit.
  bool get isDailyQuotaExhausted =>
      isRateLimited && message.toLowerCase().contains('per-day');

  /// A limit enforced by OpenRouter itself (not an upstream provider). These
  /// apply across all free models.
  bool get isPlatformRateLimit =>
      isRateLimited &&
      (rateLimit != null || message.toLowerCase().contains('free-models-per'));

  /// OpenRouter's per-minute free-model cap.
  bool get isMinuteRateLimit {
    if (!isPlatformRateLimit || isDailyQuotaExhausted) return false;
    if (message.toLowerCase().contains('per-min')) return true;
    final reset = rateLimit?.resetAt;
    final at = receivedAt;
    return reset != null &&
        at != null &&
        reset.difference(at) <= const Duration(minutes: 5);
  }

  /// When the limit that was hit lifts, if known.
  DateTime? get limitResetsAt =>
      rateLimit?.resetAt ??
      (retryAfter != null && receivedAt != null
          ? receivedAt!.add(retryAfter!)
          : null);

  /// Whether trying a different free model is likely to succeed. Platform
  /// limits cover every free model, so switching cannot help.
  bool get allowsModelFallback {
    if (isDailyQuotaExhausted || isUnauthorized || isNetwork) return false;
    if (isPlatformRateLimit) return false;
    final code = statusCode!;
    return code == 404 || code == 408 || code == 429 || code >= 500;
  }

  factory OpenRouterException.fromErrorJson(
    Object? error, {
    int? fallbackStatus,
    Duration? retryAfter,
  }) {
    if (error is Map<String, dynamic>) {
      final rawCode = error['code'];
      final code = rawCode is int ? rawCode : int.tryParse('$rawCode');
      var message = (error['message'] as String?) ?? 'Unknown error';
      final metadata = error['metadata'];
      if (metadata is Map<String, dynamic> && metadata['raw'] is String) {
        final raw = metadata['raw'] as String;
        if (raw.isNotEmpty && !message.contains(raw)) {
          message = '$message: $raw';
        }
      }
      // Mid-stream errors use string codes; map them to an HTTP-like status so
      // fallback decisions treat them as server-side failures.
      return OpenRouterException(
        message,
        statusCode: code ?? fallbackStatus ?? 502,
        retryAfter: retryAfter,
      );
    }
    return OpenRouterException(
      'Unknown error',
      statusCode: fallbackStatus ?? 502,
      retryAfter: retryAfter,
    );
  }

  factory OpenRouterException.fromResponse(
    int statusCode,
    String body, {
    Map<String, String> headers = const {},
    DateTime? now,
  }) {
    final receivedAt = now ?? DateTime.now();
    final retrySeconds = int.tryParse(headers['retry-after'] ?? '');
    final retryAfter = retrySeconds == null
        ? null
        : Duration(seconds: retrySeconds);
    final rateLimit = statusCode == 429
        ? RateLimitHeaders.parse(headers, receivedAt)
        : null;
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic> && json['error'] != null) {
        final parsed = OpenRouterException.fromErrorJson(
          json['error'],
          fallbackStatus: statusCode,
          retryAfter: retryAfter,
        );
        return OpenRouterException(
          parsed.message,
          statusCode: statusCode,
          retryAfter: retryAfter,
          rateLimit: rateLimit,
          receivedAt: receivedAt,
        );
      }
    } on FormatException {
      // Fall through to a generic message for non-JSON bodies.
    }
    return OpenRouterException(
      'HTTP $statusCode',
      statusCode: statusCode,
      retryAfter: retryAfter,
      rateLimit: rateLimit,
      receivedAt: receivedAt,
    );
  }

  /// Short, user-facing explanation.
  String get friendlyMessage {
    if (isUnauthorized) return unauthorizedMessage;
    if (isDailyQuotaExhausted) {
      return 'Daily free-model quota reached. It resets at 00:00 UTC.';
    }
    if (isMinuteRateLimit) {
      final limit = rateLimit?.limit;
      final reset = limitResetsAt;
      final wait = reset == null || receivedAt == null
          ? null
          : reset.difference(receivedAt!).inSeconds.clamp(1, 3600);
      return [
        'Per-minute free-model limit reached'
            '${limit == null ? '' : ' ($limit/min)'}.',
        if (wait != null) 'Try again in ${wait}s.',
      ].join(' ');
    }
    if (isRateLimited) return 'Rate limited by the provider. $message';
    return message;
  }

  @override
  String toString() => 'OpenRouterException($statusCode): $message';
}
