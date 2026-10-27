import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/key_info.dart';
import '../../data/openrouter/rate_limit.dart';
import '../../logic/usage/usage_cubit.dart';

/// Ring showing today's remaining free requests. While the per-minute cap is
/// hit it switches to a countdown until requests are allowed again.
class QuotaRing extends StatelessWidget {
  const QuotaRing({super.key, this.compact = false});

  /// Shows only the ring with the remaining count inside it.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<UsageCubit>().state;
    final info = state.info;
    final minute = state.minute;
    final scheme = Theme.of(context).colorScheme;

    if (info == null) {
      return IconButton(
        tooltip: state.error ?? 'Free quota',
        onPressed: state.loading
            ? null
            : () => context.read<UsageCubit>().refresh(),
        icon: const Icon(Icons.bolt_outlined),
      );
    }

    final blocked = minute != null && minute.isBlocked;
    final remaining = state.remainingToday;
    final fraction = blocked
        ? 0.0
        : remaining == null
        ? 1.0
        : (remaining / info.freeRequestsLimit).clamp(0.0, 1.0);
    final color = blocked || fraction <= 0.1
        ? scheme.error
        : (fraction > 0.3 ? scheme.primary : Colors.orange);

    return Tooltip(
      message: blocked
          ? 'Per-minute limit reached'
          : remaining == null
          ? 'Free requests per day: ${info.freeRequestsLimit}'
          : 'Free requests left today: $remaining of '
                '${info.freeRequestsLimit}',
      child: InkWell(
        key: const Key('quotaRing'),
        customBorder: const StadiumBorder(),
        onTap: () => showQuotaSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: compact ? 32 : 26,
                child: blocked
                    ? Icon(Icons.hourglass_top_rounded, color: color, size: 22)
                    : Stack(
                        alignment: Alignment.center,
                        children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: fraction),
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, _) =>
                                CircularProgressIndicator(
                                  value: value,
                                  strokeWidth: compact ? 3 : 3.5,
                                  strokeCap: StrokeCap.round,
                                  color: color,
                                  backgroundColor:
                                      scheme.surfaceContainerHighest,
                                ),
                          ),
                          if (compact && remaining != null)
                            Text(
                              '$remaining',
                              key: const Key('quotaRingCount'),
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
              ),
              if (!compact || blocked) const SizedBox(width: 6),
              if (blocked)
                LiveCountdown(
                  key: const Key('minuteCountdown'),
                  until: minute.resetsAt!,
                  builder: (left) => Text(
                    formatSeconds(left),
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: color),
                  ),
                )
              else if (!compact)
                Text(
                  remaining == null
                      ? '${info.freeRequestsLimit}/day'
                      : '$remaining/${info.freeRequestsLimit}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showQuotaSheet(BuildContext context) {
  final cubit = context.read<UsageCubit>()..refresh();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) =>
        BlocProvider.value(value: cubit, child: const _QuotaSheet()),
  );
}

class _QuotaSheet extends StatelessWidget {
  const _QuotaSheet();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<UsageCubit>().state;
    final info = state.info;
    final minute = state.minute;
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: info == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Free model limits', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 16),
                  _SectionLabel(
                    'Today',
                    state.isSyncing
                        ? 'Syncing with OpenRouter…'
                        : 'Reported by OpenRouter',
                  ),
                  _Stat(
                    'Remaining',
                    state.remainingToday?.toString() ?? '—',
                    key: const Key('dailyRemaining'),
                  ),
                  _Stat('Used', state.usedToday?.toString() ?? '—'),
                  _Stat('Daily limit', '${info.freeRequestsLimit}'),
                  LiveCountdown(
                    until: _nextUtcMidnight(),
                    builder: (left) =>
                        _Stat('Resets in', formatHoursMinutes(left)),
                  ),
                  if (minute != null) ...[
                    const SizedBox(height: 16),
                    _MinuteSection(minute: minute),
                  ],
                  const SizedBox(height: 12),
                  Text(_tierHint(info), style: theme.textTheme.bodySmall),
                ],
              ),
      ),
    );
  }

  static DateTime _nextUtcMidnight() {
    final now = DateTime.now().toUtc();
    return DateTime.utc(now.year, now.month, now.day + 1);
  }

  static String _tierHint(KeyInfo info) => info.isFreeTier
      ? 'Purchasing at least \$10 of OpenRouter credits raises the daily '
            'free limit.'
      : 'Your account has the higher daily free-model limit.';
}

class _MinuteSection extends StatelessWidget {
  const _MinuteSection({required this.minute});
  final MinuteUsage minute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = minute.isRemainingReported
        ? 'Reported by OpenRouter'
        : 'Estimated on this device';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel('This minute', source),
        _Stat(
          'Remaining',
          '${minute.remaining}',
          key: const Key('minuteRemaining'),
        ),
        _Stat(
          'Per-minute limit',
          '${minute.limit}${minute.isLimitReported ? '' : ' (documented)'}',
          key: const Key('minuteLimit'),
        ),
        if (minute.resetsAt != null)
          LiveCountdown(
            until: minute.resetsAt!,
            builder: (left) => _Stat(
              minute.isBlocked ? 'Unblocks in' : 'Next slot frees in',
              formatSeconds(left),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          minute.isLimitReported
              ? 'Limit learned from OpenRouter\'s rate-limit headers. Requests '
                    'from other devices using this key are not counted here.'
              : 'OpenRouter only reports the per-minute limit when it is hit; '
                    'until then the documented limit is shown and updated '
                    'automatically.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title, this.source);
  final String title;
  final String source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.2,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              source,
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rebuilds every second with the time left until [until].
class LiveCountdown extends StatefulWidget {
  const LiveCountdown({super.key, required this.until, required this.builder});

  final DateTime until;
  final Widget Function(Duration left) builder;

  @override
  State<LiveCountdown> createState() => _LiveCountdownState();
}

class _LiveCountdownState extends State<LiveCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left() == Duration.zero) _timer?.cancel();
      setState(() {});
    });
  }

  Duration _left() {
    final left = widget.until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_left());
}

String formatSeconds(Duration d) {
  final s = (d.inMilliseconds / 1000).ceil();
  return s >= 60 ? '${s ~/ 60}m ${s % 60}s' : '${s}s';
}

String formatHoursMinutes(Duration d) =>
    '${d.inHours}h ${d.inMinutes.remainder(60)}m';
