import 'package:equatable/equatable.dart';

class KeyInfo extends Equatable {
  const KeyInfo({
    required this.isFreeTier,
    required this.freeRequestsLimit,
    this.label,
    this.freeRequestsUsed,
    this.freeRequestsRemaining,
  });

  final String? label;
  final bool isFreeTier;
  final int freeRequestsLimit;
  final int? freeRequestsUsed;
  final int? freeRequestsRemaining;

  bool get isQuotaExhausted =>
      freeRequestsRemaining != null && freeRequestsRemaining! <= 0;

  factory KeyInfo.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>? ?? json;
    final isFreeTier = data['is_free_tier'] as bool? ?? true;
    final daily = data['free_model_daily_requests'] as Map<String, dynamic>?;
    return KeyInfo(
      label: data['label'] as String?,
      isFreeTier: isFreeTier,
      // Documented defaults: 50/day without purchased credits, 1000/day with.
      freeRequestsLimit:
          (daily?['limit'] as num?)?.toInt() ?? (isFreeTier ? 50 : 1000),
      freeRequestsUsed: (daily?['used'] as num?)?.toInt(),
      freeRequestsRemaining: (daily?['remaining'] as num?)?.toInt(),
    );
  }

  @override
  List<Object?> get props => [
    label,
    isFreeTier,
    freeRequestsLimit,
    freeRequestsUsed,
    freeRequestsRemaining,
  ];
}
