import 'package:flutter/material.dart';

/// A single stone resting in water. The adjacent text carries the status,
/// including any skipped steps, for both sighted and screen reader users.
class HomeRippleStone extends StatelessWidget {
  const HomeRippleStone({
    super.key,
    required this.color,
    this.checked = false,
    this.width = 144,
  });

  final Color color;
  final bool checked;
  final double width;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width / 2),
        painter: _RipplePainter(color, checked),
      ),
    );
  }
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
