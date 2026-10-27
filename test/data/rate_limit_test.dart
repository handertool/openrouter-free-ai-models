import 'package:flutter_test/flutter_test.dart';
import 'package:openrouter_free_ai_models/data/openrouter/rate_limit.dart';

void main() {
  final now = DateTime.utc(2026, 10, 26, 10, 0, 0);

  group('RateLimitHeaders.parse', () {
    test('returns null without rate-limit headers', () {
      expect(RateLimitHeaders.parse({'content-type': 'x'}, now), isNull);
    });

    test('reads limit/remaining and epoch-millisecond reset', () {
      final reset = now.add(const Duration(seconds: 42));
      final h = RateLimitHeaders.parse({
        'x-ratelimit-limit': '20',
        'x-ratelimit-remaining': '0',
        'x-ratelimit-reset': '${reset.millisecondsSinceEpoch}',
      }, now)!;
      expect(h.limit, 20);
      expect(h.remaining, 0);
      expect(h.resetAt, reset);
    });

    test('accepts epoch seconds and relative seconds', () {
      final epochSeconds = RateLimitHeaders.parse({
        'x-ratelimit-reset': '${now.millisecondsSinceEpoch ~/ 1000 + 30}',
      }, now)!;
      expect(epochSeconds.resetAt, now.add(const Duration(seconds: 30)));

      final relative = RateLimitHeaders.parse({
        'x-ratelimit-reset': '12',
      }, now)!;
      expect(relative.resetAt, now.add(const Duration(seconds: 12)));
    });
  });

  group('RateLimitTracker', () {
    late DateTime clock;
    late RateLimitTracker tracker;

    setUp(() {
      clock = now;
      tracker = RateLimitTracker(clock: () => clock, documentedLimit: 20);
    });

    test('estimates remaining from requests in the sliding window', () {
      expect(tracker.snapshot().remaining, 20);
      expect(tracker.nextChangeIn(), isNull);

      tracker.recordRequest();
      clock = clock.add(const Duration(seconds: 20));
      tracker.recordRequest();

      final s = tracker.snapshot();
      expect(s.remaining, 18);
      expect(s.isLimitReported, isFalse);
      expect(s.isRemainingReported, isFalse);
      expect(s.resetsAt, now.add(const Duration(minutes: 1)));
      expect(tracker.nextChangeIn(), const Duration(seconds: 40));

      clock = now.add(const Duration(seconds: 61));
      expect(tracker.snapshot().remaining, 19);
      clock = now.add(const Duration(seconds: 81));
      expect(tracker.snapshot().remaining, 20);
      expect(tracker.nextChangeIn(), isNull);
    });

    test('a reported limit hit overrides the estimate until reset', () {
      tracker.recordRequest();
      tracker.recordLimitHit(
        RateLimitHeaders(
          limit: 16,
          remaining: 0,
          resetAt: now.add(const Duration(seconds: 30)),
        ),
      );

      var s = tracker.snapshot();
      expect(s.limit, 16);
      expect(s.remaining, 0);
      expect(s.isBlocked, isTrue);
      expect(s.isLimitReported, isTrue);
      expect(s.isRemainingReported, isTrue);
      expect(tracker.nextChangeIn(), const Duration(seconds: 30));

      clock = now.add(const Duration(seconds: 31));
      s = tracker.snapshot();
      expect(s.isBlocked, isFalse);
      expect(s.isRemainingReported, isFalse);
      expect(s.limit, 16, reason: 'learned limit is kept');
      expect(s.remaining, 15);
    });

    test('a hit without headers blocks for one window', () {
      tracker.recordLimitHit(const RateLimitHeaders());
      final s = tracker.snapshot();
      expect(s.isBlocked, isTrue);
      expect(s.resetsAt, now.add(const Duration(minutes: 1)));
      expect(s.limit, 20);
      expect(s.isLimitReported, isFalse);
    });

    test('seeding restores a previously reported limit once', () {
      tracker.seedReportedLimit(25);
      tracker.seedReportedLimit(30);
      expect(tracker.snapshot().limit, 25);
      expect(tracker.snapshot().isLimitReported, isTrue);
    });

    test('notifies listeners on every change', () async {
      final events = <MinuteUsage>[];
      final sub = tracker.changes.listen(events.add);
      tracker.recordRequest();
      tracker.recordLimitHit(const RateLimitHeaders(limit: 20, remaining: 0));
      await Future<void>.delayed(Duration.zero);
      expect(events.map((e) => e.remaining), [19, 0]);
      await sub.cancel();
    });
  });
}
