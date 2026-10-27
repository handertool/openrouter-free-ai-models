import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Runs a looping [controller] unless the platform requests reduced motion.
void syncMotion(
  BuildContext context,
  AnimationController controller, {
  bool reverse = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    controller.value = reverse ? 1 : 0;
    controller.stop();
  } else if (!controller.isAnimating) {
    controller.repeat(reverse: reverse);
  }
}

/// Three dots that bounce in sequence while a model is thinking.
class TypingIndicator extends StatefulWidget {
  const TypingIndicator({super.key, this.label});

  final String? label;

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncMotion(context, _controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [for (var i = 0; i < 3; i++) _dot(color, i)],
          ),
        ),
        if (widget.label != null) ...[
          const SizedBox(width: 10),
          Text(
            widget.label!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _dot(Color color, int index) {
    final phase = (_controller.value - index * 0.18) % 1.0;
    final lift = math.max(0.0, math.sin(phase * math.pi * 2));
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2.5),
      width: 7,
      height: 7,
      transform: Matrix4.translationValues(0, -5 * lift, 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.45 + 0.55 * lift),
      ),
    );
  }
}

/// Blinking caret appended to text that is still streaming.
class StreamingCaret extends StatefulWidget {
  const StreamingCaret({super.key});

  @override
  State<StreamingCaret> createState() => _StreamingCaretState();
}

class _StreamingCaretState extends State<StreamingCaret>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncMotion(context, _controller, reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller,
      child: Container(
        width: 8,
        height: 16,
        margin: const EdgeInsets.only(left: 2, top: 2),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
