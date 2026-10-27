import 'package:flutter/material.dart';

import '../../data/models/ai_model.dart';
import '../theme.dart';
import 'bat_signal.dart';

/// Circular badge identifying a model by its provider (the id prefix before
/// `/`), with a stable colour per provider.
class ModelAvatar extends StatelessWidget {
  const ModelAvatar({super.key, required this.modelId, this.size = 32});

  final String? modelId;
  final double size;

  // Muted Gotham tones so avatars sit quietly on near-black surfaces.
  static const _palette = [
    Color(0xFF3B4A5E),
    Color(0xFF4A3F5C),
    Color(0xFF2F5A4F),
    Color(0xFF6A4B2B),
    Color(0xFF5C2E38),
    Color(0xFF3F5640),
    Color(0xFF4B4F57),
    Color(0xFF2E4C63),
  ];

  static String providerOf(String? id) => (id ?? '?').split('/').first.trim();

  @override
  Widget build(BuildContext context) {
    final isAuto = modelId == AiModel.autoRouterId;
    final provider = providerOf(modelId);
    final hash = provider.codeUnits.fold(
      0,
      (sum, c) => (sum * 31 + c) & 0x3fffffff,
    );
    final color = _palette[hash % _palette.length];
    if (isAuto) return BatSignal(size: size, beam: false);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: AppTheme.signal.withValues(alpha: 0.25)),
      ),
      child: Text(
        provider.isEmpty ? '?' : provider[0].toUpperCase(),
        style: TextStyle(
          color: const Color(0xFFE8E8E8),
          fontWeight: FontWeight.w700,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

String modelDisplayName(AiModel? model, String? fallbackId) {
  if (model == null) return fallbackId ?? 'Unknown model';
  if (model.isAutoRouter) return 'Auto · any free model';
  final name = model.name.replaceAll(RegExp(r'\s*\(free\)\s*$'), '');
  final colon = name.indexOf(': ');
  return colon == -1 ? name : name.substring(colon + 2);
}
