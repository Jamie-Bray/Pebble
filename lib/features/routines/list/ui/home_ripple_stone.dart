import 'package:flutter/material.dart';
import 'package:pebble_routines/core/theme/colors.dart';

/// A single stone resting in water. The adjacent text carries the status,
/// including any skipped steps, for both sighted and screen reader users.
class HomeRippleStone extends StatelessWidget {
  const HomeRippleStone({
    super.key,
    required this.color,
    this.checked = false,
    this.stoneWidth = 144,
  });

  final Color color;
  final bool checked;
  final double stoneWidth;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: CustomPaint(
            painter: _ShorePainter(
              paper: context.darkFoundation.bgBase,
              night: Theme.of(context).brightness == Brightness.dark,
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: 28),
              child: Center(
                heightFactor: 1,
                child: CustomPaint(
                  size: Size(stoneWidth, stoneWidth / 2),
                  painter: _RipplePainter(color, checked),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A view across the water in the same light as the Premium hills.
/// The shoreline follows the available width while the stone keeps its shape.
class _ShorePainter extends CustomPainter {
  const _ShorePainter({required this.paper, required this.night});

  final Color paper;
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 360;
    final sy = size.height / 108;
    canvas.save();
    canvas.scale(sx, sy);
    Color wash(int day, int dusk, double amount) =>
        Color.lerp(paper, Color(night ? dusk : day), amount)!;
    final sky = wash(0xfff4dfbc, 0xff536778, 0.55);
    final sunshine = wash(0xffedac70, 0xfff1deb0, 0.78);
    final far = wash(0xffb5c5a5, 0xff617b7a, 0.65);
    final near = wash(0xff7e9e81, 0xff466562, 0.72);
    final grove = wash(0xff315548, 0xff83a19a, 0.78);
    final water = wash(0xff83aa98, 0xff456969, 0.28);
    final fill = Paint();
    const bounds = Rect.fromLTWH(0, 0, 360, 108);
    // Fade to transparency so a personal cover can show through at the edges.
    // Draw the two halves of an oval, with the shore masking the join.
    canvas.save();
    canvas.translate(180, 56);
    canvas.scale(180, 52);
    for (final (top, colour) in [(-1.0, sky), (0.0, water)]) {
      canvas.drawRect(
        Rect.fromLTWH(-1, top, 2, 1),
        Paint()
          ..shader = RadialGradient(
            colors: [colour, colour, colour.withValues(alpha: 0)],
            stops: const [0, 0.38, 1],
          ).createShader(const Rect.fromLTWH(-1, -1, 2, 2)),
      );
    }
    canvas.restore();
    Paint hillside(Color colour) {
      final clear = colour.withValues(alpha: 0);
      return Paint()
        ..shader = LinearGradient(
          colors: [clear, colour, colour, clear],
          stops: const [0, 0.22, 0.78, 1],
        ).createShader(bounds);
    }

    // Keep a round sun even on wide screens.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(260, 36),
        width: 42 * sy / sx,
        height: 42,
      ),
      fill..color = sunshine,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 40)
        ..cubicTo(70, 5, 120, 57, 180, 49)
        ..cubicTo(252, 42, 277, 19, 360, 30)
        ..lineTo(360, 57)
        ..lineTo(0, 57)
        ..close(),
      hillside(far),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 32)
        ..cubicTo(70, 33, 105, 53, 173, 54)
        ..cubicTo(245, 54, 278, 48, 360, 23)
        ..lineTo(360, 60)
        ..quadraticBezierTo(200, 55, 0, 62)
        ..close(),
      hillside(near),
    );
    // Two cypresses anchor the bank opposite the sun.
    for (final (x, y, h) in [(65.0, 53.0, 28.0), (78.0, 55.0, 39.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..cubicTo(x - 10, y, x - 4, y - h, x, y - h)
          ..cubicTo(x + 5, y - h, x + 10, y - 2, x, y)
          ..close(),
        fill..color = grove,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(0, 48)
        ..quadraticBezierTo(65, 42, 127, 58)
        ..quadraticBezierTo(39, 61, 0, 72)
        ..close()
        ..moveTo(360, 42)
        ..quadraticBezierTo(299, 46, 274, 59)
        ..quadraticBezierTo(328, 60, 360, 73)
        ..close(),
      hillside(wash(0xff426d59, 0xff25494c, 0.82)),
    );
    final glint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5
      ..color = sunshine.withValues(alpha: 0.66);
    canvas.drawLine(const Offset(243, 64), const Offset(274, 64), glint);
    canvas.drawLine(const Offset(253, 70), const Offset(268, 70), glint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShorePainter oldDelegate) =>
      oldDelegate.paper != paper || oldDelegate.night != night;
}

class _RipplePainter extends CustomPainter {
  const _RipplePainter(this.color, this.checked);

  final Color color;
  final bool checked;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 144, size.height / 72);
    final ink = Color.lerp(color, Colors.black, 0.36)!;
    final light = Color.lerp(color, const Color(0xfffff2cb), 0.44)!;
    const centre = Offset(72, 52);
    for (final (radius, alpha) in [(70.0, 0.24), (54.0, 0.44)]) {
      canvas.drawOval(
        Rect.fromCenter(center: centre, width: radius * 2, height: radius / 2),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: centre, width: 86, height: 16),
      Paint()..color = ink.withValues(alpha: 0.20),
    );
    final stone = Path()
      ..moveTo(34, 43)
      ..cubicTo(33, 24, 54, 6, 81, 4)
      ..cubicTo(101, 2, 112, 17, 111, 36)
      ..cubicTo(110, 52, 100, 57, 73, 57)
      ..cubicTo(47, 57, 35, 54, 34, 43)
      ..close();
    canvas.drawPath(
      stone,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, color, ink],
          stops: const [0, 0.45, 1],
        ).createShader(stone.getBounds()),
    );
    canvas.save();
    canvas.clipPath(stone);
    canvas.drawPath(
      Path()
        ..moveTo(30, 45)
        ..cubicTo(52, 58, 97, 31, 110, 10)
        ..lineTo(120, 65)
        ..lineTo(30, 65)
        ..close(),
      Paint()..color = ink.withValues(alpha: 0.30),
    );
    canvas.restore();
    if (checked) {
      canvas.drawPath(
        Path()
          ..moveTo(60, 31)
          ..lineTo(69, 39)
          ..lineTo(86, 21),
        Paint()
          ..color =
              ThemeData.estimateBrightnessForColor(color) == Brightness.dark
              ? Colors.white
              : const Color(0xff15231e)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_RipplePainter oldDelegate) =>
      color != oldDelegate.color || checked != oldDelegate.checked;
}
