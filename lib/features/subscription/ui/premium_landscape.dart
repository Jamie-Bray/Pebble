import 'package:flutter/material.dart';

/// A quiet view of the path home, drawn on a 360 by 128 artboard. The sky
/// meets the app bar and the lower edge always keeps the path in view.
class PremiumLandscape extends StatelessWidget {
  const PremiumLandscape({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: 360 / 108,
        child: CustomPaint(
          painter: _LandscapePainter(
            paper: theme.scaffoldBackgroundColor,
            night: theme.brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}

class _LandscapePainter extends CustomPainter {
  const _LandscapePainter({required this.paper, required this.night});

  final Color paper;
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 360;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(0, size.height - 128 * scale);
    canvas.scale(scale);
    final fill = Paint();
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Color ink(int day, int dusk) => Color(night ? dusk : day);
    void shape(Path path, Color colour) =>
        canvas.drawPath(path, fill..color = colour);
    void line(Path path, Color colour, double width) => canvas.drawPath(
      path,
      pen
        ..strokeWidth = width
        ..color = colour,
    );

    const sky = Rect.fromLTWH(0, 0, 360, 128);
    canvas.drawRect(
      sky,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [paper, ink(0xfff4dfbc, 0xff536778)],
        ).createShader(sky),
    );
    canvas.drawCircle(
      const Offset(243, 60),
      37,
      fill..color = ink(0xffedac70, 0xfff1deb0),
    );
    line(
      Path()
        ..moveTo(147, 40)
        ..quadraticBezierTo(152, 36, 157, 41)
        ..quadraticBezierTo(160, 34, 167, 35)
        ..moveTo(133, 23)
        ..quadraticBezierTo(137, 21, 141, 25)
        ..quadraticBezierTo(145, 20, 149, 21)
        ..moveTo(182, 29)
        ..quadraticBezierTo(185, 27, 188, 30)
        ..quadraticBezierTo(190, 26, 194, 26),
      ink(0xff445a4a, 0xffabb8ba),
      1.4,
    );

    void hill(Path ridge, Color colour) => shape(
      ridge
        ..lineTo(360, 128)
        ..lineTo(0, 128)
        ..close(),
      colour,
    );
    hill(
      Path()
        ..moveTo(0, 58)
        ..quadraticBezierTo(42, 31, 112, 58)
        ..quadraticBezierTo(182, 85, 220, 67)
        ..quadraticBezierTo(308, 30, 360, 46),
      ink(0xffc1cbb3, 0xff617b7a),
    );
    hill(
      Path()
        ..moveTo(0, 72)
        ..quadraticBezierTo(65, 43, 167, 72)
        ..quadraticBezierTo(269, 101, 360, 45),
      ink(0xff99af93, 0xff466562),
    );
    hill(
      Path()
        ..moveTo(0, 93)
        ..quadraticBezierTo(29, 66, 87, 72)
        ..quadraticBezierTo(145, 78, 155, 83)
        ..quadraticBezierTo(239, 112, 360, 53),
      ink(0xff698c75, 0xff314e50),
    );
    hill(
      Path()
        ..moveTo(0, 102)
        ..quadraticBezierTo(83, 62, 196, 91)
        ..quadraticBezierTo(265, 110, 360, 84),
      ink(0xffc3c99a, 0xff677f6c),
    );

    void tree(double x, double y, double width, double height) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(width, height);
      shape(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-7, -5, -6, -15)
          ..quadraticBezierTo(-7, -28, -1, -34)
          ..quadraticBezierTo(6, -37, 7, -16)
          ..quadraticBezierTo(7, -3, 0, 0),
        ink(0xff365445, 0xff18363a),
      );
      line(
        Path()
          ..moveTo(0, 5)
          ..lineTo(0, -19)
          ..moveTo(0, -10)
          ..lineTo(3, -15)
          ..moveTo(0, -6)
          ..lineTo(-4, -12),
        ink(0xff273f37, 0xff122628),
        1.4,
      );
      canvas.restore();
    }

    tree(66, 74, 1, 1.38);
    tree(54, 76, .72, .92);
    tree(137, 78, .63, .75);
    // Cottage and gable. In the night palette the windows light up.
    shape(
      Path()
        ..moveTo(78, 76)
        ..lineTo(78, 59)
        ..lineTo(90, 45)
        ..lineTo(103, 59)
        ..lineTo(103, 76),
      ink(0xfffff6db, 0xffe1c593),
    );
    canvas.drawRect(
      const Rect.fromLTRB(103, 59, 127, 76),
      fill..color = ink(0xffe7cca0, 0xff90775f),
    );
    shape(
      Path()
        ..moveTo(87, 46)
        ..lineTo(116, 46)
        ..lineTo(130, 60)
        ..lineTo(102, 60),
      const Color(0xffa55135),
    );
    line(
      Path()
        ..moveTo(76, 60)
        ..lineTo(89, 45)
        ..lineTo(103, 59),
      const Color(0xff86482e),
      2.4,
    );
    canvas.drawRect(
      const Rect.fromLTRB(109, 41, 115, 51),
      fill..color = const Color(0xff93482f),
    );
    shape(
      Path()
        ..moveTo(87, 76)
        ..lineTo(87, 66)
        ..quadraticBezierTo(90, 63, 93, 66)
        ..lineTo(93, 76),
      const Color(0xff3a5043),
    );
    shape(
      Path()
        ..addRect(const Rect.fromLTWH(109, 65, 4, 6))
        ..addRect(const Rect.fromLTWH(118, 65, 4, 6)),
      ink(0xff3a5043, 0xffffdc85),
    );
    shape(
      Path()
        ..moveTo(93, 76)
        ..quadraticBezierTo(145, 77, 130, 86)
        ..cubicTo(121, 94, 217, 90, 232, 128)
        ..lineTo(168, 128)
        ..cubicTo(180, 107, 91, 101, 121, 85)
        ..quadraticBezierTo(137, 79, 89, 76),
      ink(0xffffedcc, 0xffb8ae93),
    );
    shape(
      Path()
        ..moveTo(0, 81)
        ..quadraticBezierTo(52, 77, 108, 99)
        ..quadraticBezierTo(127, 112, 189, 128)
        ..lineTo(0, 128)
        ..moveTo(360, 61)
        ..quadraticBezierTo(317, 87, 286, 93)
        ..quadraticBezierTo(256, 100, 225, 128)
        ..lineTo(360, 128),
      ink(0xff416b55, 0xff294c47),
    );
    shape(
      Path()
        ..moveTo(0, 75)
        ..quadraticBezierTo(22, 76, 27, 94)
        ..quadraticBezierTo(59, 86, 74, 105)
        ..quadraticBezierTo(114, 99, 143, 128)
        ..lineTo(0, 128)
        ..moveTo(360, 76)
        ..quadraticBezierTo(336, 72, 326, 91)
        ..quadraticBezierTo(290, 89, 282, 111)
        ..quadraticBezierTo(254, 113, 245, 128)
        ..lineTo(360, 128),
      ink(0xff294e41, 0xff163334),
    );
    final stems = Path()
      ..moveTo(14, 120)
      ..quadraticBezierTo(17, 107, 14, 94)
      ..moveTo(15, 106)
      ..lineTo(9, 100)
      ..moveTo(14, 114)
      ..lineTo(21, 103)
      ..moveTo(37, 124)
      ..lineTo(41, 110)
      ..moveTo(39, 118)
      ..lineTo(33, 112)
      ..moveTo(67, 119)
      ..lineTo(70, 114)
      ..moveTo(76, 122)
      ..lineTo(78, 117)
      ..moveTo(322, 123)
      ..lineTo(320, 98)
      ..moveTo(321, 115)
      ..lineTo(327, 108)
      ..moveTo(321, 107)
      ..lineTo(316, 102)
      ..moveTo(344, 115)
      ..lineTo(346, 102)
      ..moveTo(345, 111)
      ..lineTo(340, 106)
      ..moveTo(297, 124)
      ..lineTo(300, 116);
    line(stems, const Color(0xff9ba982), 1.2);
    for (final flower in const [
      Offset(14, 93),
      Offset(9, 100),
      Offset(21, 103),
      Offset(320, 97),
      Offset(315, 102),
      Offset(327, 108),
    ]) {
      canvas.drawCircle(flower, 2, fill..color = const Color(0xfff5bf76));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LandscapePainter oldDelegate) =>
      paper != oldDelegate.paper || night != oldDelegate.night;
}
