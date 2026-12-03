import 'package:flutter/material.dart';

import '../theme.dart';

/// Geometric VecnaCord mark rendered from the official SVG polygons on `#2347E8`.
class VecnaLogoMark extends StatelessWidget {
  const VecnaLogoMark({
    super.key,
    this.size = 82,
    this.borderRadius = 22,
    this.showShadow = true,
  });

  final double size;
  final double borderRadius;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: vecnaBrandBlue,
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: vecnaBrandBlue.withValues(alpha: 0.38),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(size * 0.14),
        child: CustomPaint(
          painter: _VecnaMarkPainter(),
        ),
      ),
    );
  }
}

class _VecnaMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Source viewBox="26 0 150 200"
    const viewX = 26.0;
    const viewW = 150.0;
    const viewH = 200.0;

    final scale = (size.width / viewW) < (size.height / viewH)
        ? (size.width / viewW)
        : (size.height / viewH);
    final dx = (size.width - viewW * scale) / 2.0 - viewX * scale;
    final dy = (size.height - viewH * scale) / 2.0;

    Offset p(double x, double y) => Offset(dx + x * scale, dy + y * scale);

    void drawPoly(List<Offset> points, Color color) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }

    drawPoly(
      [p(96, 8), p(126, 8), p(99, 94), p(90, 112), p(36, 112)],
      const Color(0xFFFFFFFF),
    );
    drawPoly(
      [
        p(126, 8),
        p(156, 8),
        p(108, 76),
        p(166, 76),
        p(120, 131.6),
        p(99, 94),
      ],
      const Color(0xFFC9D8FF),
    );
    drawPoly(
      [p(99, 94), p(120, 131.6), p(70, 192), p(90, 112)],
      const Color(0xFF8FA8F5),
    );
    drawPoly(
      [p(126, 8), p(99, 94), p(108, 76)],
      const Color(0xFFE6EEFF),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
