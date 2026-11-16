import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/models/ai_profile.dart';

class AssistantIdentity extends StatelessWidget {
  const AssistantIdentity({
    super.key,
    required this.profile,
    required this.modelId,
    this.size = 36,
    this.avatarAction,
  });

  final AiProfile profile;
  final String modelId;
  final double size;
  final Widget? avatarAction;

  @override
  Widget build(BuildContext context) {
    Uint8List? bytes;
    try {
      final photo = profile.photoBase64;
      if (photo != null && photo.length <= 3000000) bytes = base64Decode(photo);
    } on FormatException {
      bytes = null;
    }
    final fallback = Icon(Icons.smart_toy_outlined, size: size * 0.6);
    final avatar = Stack(
      key: avatarAction == null ? null : const Key('assistantAvatar'),
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: ClipOval(
            child: bytes == null
                ? fallback
                : Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
        ),
        if (avatarAction != null)
          Positioned(right: -4, bottom: -4, child: avatarAction!),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(dimension: size, child: avatar),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            profile.name ?? modelId,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
