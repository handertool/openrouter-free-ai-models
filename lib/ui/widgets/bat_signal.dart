import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'typing_indicator.dart' show syncMotion;

/// Generic bat silhouette drawn as a symmetric path in a 2:1 box.
class BatPainter extends CustomPainter {
  const BatPainter({this.color = AppTheme.onSignal});

  final Color color;

  // Right half from the notch between the ears to the tail, in a 200x100 box:
  // (control point or null for a straight line, end point).
  static const List<(Offset?, Offset)> _rightHalf = [
    (null, Offset(104, 14)),
    (null, Offset(109, 30)),
    (Offset(117, 25), Offset(126, 28)),
    (Offset(165, 36), Offset(198, 8)),
    (Offset(172, 28), Offset(180, 58)),
    (Offset(162, 40), Offset(150, 64)),
    (Offset(134, 48), Offset(118, 66)),
    (Offset(105, 72), Offset(100, 96)),
  ];
  static const _start = Offset(100, 34);

  static Path pathFor(Size size) {
    final sx = size.width / 200;
    final sy = size.height / 100;
    Offset s(Offset o) => Offset(o.dx * sx, o.dy * sy);
    Offset mirror(Offset o) => Offset(200 - o.dx, o.dy);

    final path = Path()..moveTo(s(_start).dx, s(_start).dy);
    void segment(Offset? control, Offset end) {
      final e = s(end);
      if (control == null) {
        path.lineTo(e.dx, e.dy);
      } else {
        final c = s(control);
        path.quadraticBezierTo(c.dx, c.dy, e.dx, e.dy);
      }
    }

    for (final (control, end) in _rightHalf) {
      segment(control, end);
    }
    // Walk the right half backwards, mirrored, to draw the left wing.
    for (var i = _rightHalf.length - 1; i >= 0; i--) {
      final control = _rightHalf[i].$1;
      final end = i == 0 ? _start : _rightHalf[i - 1].$2;
      segment(control == null ? null : mirror(control), mirror(end));
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(pathFor(size), Paint()..color = color);
  }

  @override
  bool shouldRepaint(BatPainter oldDelegate) => oldDelegate.color != color;
}

class BatIcon extends StatelessWidget {
  const BatIcon({super.key, this.width = 24, this.color = AppTheme.onSignal});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width / 2),
    painter: BatPainter(color: color),
  );
}

/// Glowing bat-signal: a lit disc with a bat silhouette, a softly pulsing
/// halo, and an optional searchlight beam rising from below.
class BatSignal extends StatefulWidget {
  const BatSignal({super.key, this.size = 110, this.beam = true});

  final double size;
  final bool beam;

  @override
  State<BatSignal> createState() => _BatSignalState();
}

class _BatSignalState extends State<BatSignal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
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
    final size = widget.size;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final glow = 0.35 + 0.25 * _controller.value;
        final disc = Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: [Color(0xFFFFF4BF), AppTheme.signal, Color(0xFFC79600)],
              stops: [0.0, 0.7, 1.0],
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.signal.withValues(alpha: glow),
                blurRadius: size * 0.45,
                spreadRadius: size * 0.04,
              ),
            ],
          ),
          child: BatIcon(width: size * 0.74),
        );
        if (!widget.beam) return disc;
        return SizedBox(
          width: size * 1.6,
          height: size * 1.55,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned.fill(
                top: size * 0.5,
                child: CustomPaint(painter: _BeamPainter(opacity: glow * 0.5)),
              ),
              disc,
            ],
          ),
        );
      },
    );
  }
}

class _BeamPainter extends CustomPainter {
  const _BeamPainter({required this.opacity});
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, 0)
      ..lineTo(size.width * 0.82, 0)
      ..lineTo(size.width * 0.54, size.height)
      ..lineTo(size.width * 0.46, size.height)
      ..close();
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          AppTheme.signal.withValues(alpha: opacity),
          AppTheme.signal.withValues(alpha: 0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BeamPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

/// Gotham-style city skyline silhouette with a few lit windows.
class GothamSkyline extends StatelessWidget {
  const GothamSkyline({super.key, this.height = 90});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: const CustomPaint(painter: _SkylinePainter()),
  );
}

class _SkylinePainter extends CustomPainter {
  const _SkylinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(1939);
    final building = Paint()..color = const Color(0xFF050608);
    final window = Paint()..color = AppTheme.signal.withValues(alpha: 0.35);
    var x = 0.0;
    while (x < size.width) {
      final w = 18 + random.nextDouble() * 34;
      final h = size.height * (0.35 + random.nextDouble() * 0.65);
      final top = size.height - h;
      canvas.drawRect(Rect.fromLTWH(x, top, w, h), building);
      if (random.nextDouble() > 0.6) {
        // Spire on some towers.
        canvas.drawRect(
          Rect.fromLTWH(x + w / 2 - 1.5, top - h * 0.18, 3, h * 0.18),
          building,
        );
      }
      for (var wy = top + 6; wy < size.height - 6; wy += 9) {
        for (var wx = x + 4; wx < x + w - 5; wx += 7) {
          if (random.nextDouble() > 0.86) {
            canvas.drawRect(Rect.fromLTWH(wx, wy, 2.5, 3.5), window);
          }
        }
      }
      x += w + 1;
    }
  }

  @override
  bool shouldRepaint(_SkylinePainter oldDelegate) => false;
}

/// Night-sky banner: skyline along the bottom and a bat-signal in the sky
/// with a searchlight beam rising from the rooftops. Everything is laid out
/// inside its own box so it never overlaps neighbouring content.
class GothamHero extends StatelessWidget {
  const GothamHero({
    super.key,
    this.height = 168,
    this.signalSize = 72,
    this.borderRadius = 24,
  });

  final double height;
  final double signalSize;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final top = height * 0.12;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: AppTheme.nightGradient),
              ),
            ),
            Positioned(
              top: top + signalSize * 0.6,
              bottom: 0,
              width: signalSize * 1.2,
              child: const CustomPaint(painter: _UpBeamPainter()),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GothamSkyline(height: height * 0.42),
            ),
            Positioned(
              top: top,
              child: BatSignal(size: signalSize, beam: false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Searchlight beam: narrow at the rooftop, widening up to the signal.
class _UpBeamPainter extends CustomPainter {
  const _UpBeamPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width * 0.54, size.height)
      ..lineTo(size.width * 0.46, size.height)
      ..close();
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppTheme.signal.withValues(alpha: 0.28),
          AppTheme.signal.withValues(alpha: 0.04),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_UpBeamPainter oldDelegate) => false;
}
