import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// 2.0-second startup intro animation matching the official VecnaCord
/// shard-slam + shockwave + staggered wordmark sequence.
class VecnaIntroScreen extends StatefulWidget {
  const VecnaIntroScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<VecnaIntroScreen> createState() => _VecnaIntroScreenState();
}

class _VecnaIntroScreenState extends State<VecnaIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _completed = false;

  static const _letters = ['v', 'e', 'c', 'n', 'a', 'c', 'o', 'r', 'd'];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2050),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_completed) {
          _completed = true;
          widget.onFinished();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _interval(double startSec, double endSec) {
    final t = _ctrl.value * 2.05;
    if (t <= startSec) return 0.0;
    if (t >= endSec) return 1.0;
    return (t - startSec) / (endSec - startSec);
  }

  double _slamCurve(double p) => Cubic(0.6, 0.0, 1.0, 0.5).transform(p);
  double _letterCurve(double p) => Cubic(0.2, 0.9, 0.2, 1.0).transform(p);
  double _ringCurve(double p) => Cubic(0.1, 0.7, 0.2, 1.0).transform(p);

  Offset _shakeOffset(double t) {
    if (t < 0.50 || t > 0.85) return Offset.zero;
    final p = (t - 0.50) / 0.35;
    if (p < 0.20) {
      final k = p / 0.20;
      return Offset(-7 * k, 4 * k);
    } else if (p < 0.45) {
      final k = (p - 0.20) / 0.25;
      return Offset(lerpDouble(-7, 6, k)!, lerpDouble(4, -5, k)!);
    } else if (p < 0.70) {
      final k = (p - 0.45) / 0.25;
      return Offset(lerpDouble(6, -3, k)!, lerpDouble(-5, 2, k)!);
    } else {
      final k = (p - 0.70) / 0.30;
      return Offset(lerpDouble(-3, 0, k)!, lerpDouble(2, 0, k)!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value * 2.05;
        final bgColor =
            t >= 0.50 ? const Color(0xFF2347E8) : const Color(0xFF05060D);

        final s1 = _interval(0.05, 0.35);
        final s2 = _interval(0.10, 0.40);
        final s3 = _interval(0.15, 0.45);
        final s4 = _interval(0.20, 0.50);

        final flashP = _interval(0.50, 0.80);
        final flashOpacity = (t >= 0.50) ? (0.95 * (1.0 - flashP)) : 0.0;

        final ringP = _ringCurve(_interval(0.50, 1.20));
        final ringOpacity = (t >= 0.50 && t <= 1.20) ? 0.9 * (1.0 - ringP) : 0.0;
        final ringScale = ringP * 4.0;

        final exitP = Curves.easeIn.transform(_interval(1.70, 2.00));
        final exitOpacity = 1.0 - exitP;
        final exitScale = 1.0 + 0.15 * exitP;

        final shake = _shakeOffset(t);
        final shortest = MediaQuery.sizeOf(context).shortestSide;
        final markW = (shortest * 0.32).clamp(130.0, 260.0);
        final markH = markW * (200.0 / 150.0);
        final fontSize = (shortest * 0.085).clamp(32.0, 74.0);

        return Scaffold(
          backgroundColor: bgColor,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Opacity(
                  opacity: exitOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: exitScale,
                    child: Transform.translate(
                      offset: shake,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: markW,
                            height: markH,
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                if (ringOpacity > 0.005)
                                  Transform.scale(
                                    scale: ringScale,
                                    child: Container(
                                      width: markW,
                                      height: markW,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: ringOpacity),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                CustomPaint(
                                  size: Size(markW, markH),
                                  painter: _IntroShardsPainter(
                                    s1: s1,
                                    s2: s2,
                                    s3: s3,
                                    s4: s4,
                                    slamCurve: _slamCurve,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: (shortest * 0.04).clamp(16.0, 34.0)),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(_letters.length, (i) {
                              final start = 0.62 + i * 0.035;
                              final lp =
                                  _letterCurve(_interval(start, start + 0.35));
                              return Opacity(
                                opacity: lp.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, 24.0 * (1.0 - lp)),
                                  child: Transform.scale(
                                    scaleY: lerpDouble(1.4, 1.0, lp)!,
                                    child: Text(
                                      _letters[i],
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: fontSize,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: -fontSize * 0.045,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (flashOpacity > 0.005)
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: flashOpacity),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _IntroShardsPainter extends CustomPainter {
  _IntroShardsPainter({
    required this.s1,
    required this.s2,
    required this.s3,
    required this.s4,
    required this.slamCurve,
  });

  final double s1;
  final double s2;
  final double s3;
  final double s4;
  final double Function(double) slamCurve;

  @override
  void paint(Canvas canvas, Size size) {
    const viewX = 26.0;
    const viewW = 150.0;
    const viewH = 200.0;
    final scale = math.min(size.width / viewW, size.height / viewH);
    final dx = (size.width - viewW * scale) / 2.0 - viewX * scale;
    final dy = (size.height - viewH * scale) / 2.0;

    Offset p(double x, double y) => Offset(dx + x * scale, dy + y * scale);

    void drawShard({
      required double rawP,
      required List<Offset> pts,
      required Color color,
      required double fromX,
      required double fromY,
      required double fromDeg,
    }) {
      if (rawP <= 0) return;
      final opacity = (rawP / 0.25).clamp(0.0, 1.0);
      final c = slamCurve(rawP);

      final path = Path()..addPolygon(pts, true);
      final bounds = path.getBounds();
      final center = bounds.center;

      final tx = lerpDouble(fromX, 0, c)!;
      final ty = lerpDouble(fromY, 0, c)!;
      final rad = lerpDouble(fromDeg * math.pi / 180.0, 0, c)!;
      final sc = lerpDouble(1.5, 1.0, c)!;

      canvas.save();
      canvas.translate(tx + center.dx, ty + center.dy);
      canvas.rotate(rad);
      canvas.scale(sc);
      canvas.translate(-center.dx, -center.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: opacity)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.restore();
    }

    drawShard(
      rawP: s1,
      pts: [p(96, 8), p(126, 8), p(99, 94), p(90, 112), p(36, 112)],
      color: const Color(0xFFFFFFFF),
      fromX: -110,
      fromY: -80,
      fromDeg: -30,
    );
    drawShard(
      rawP: s2,
      pts: [
        p(126, 8),
        p(156, 8),
        p(108, 76),
        p(166, 76),
        p(120, 131.6),
        p(99, 94),
      ],
      color: const Color(0xFFC9D8FF),
      fromX: 120,
      fromY: -70,
      fromDeg: 25,
    );
    drawShard(
      rawP: s3,
      pts: [p(99, 94), p(120, 131.6), p(70, 192), p(90, 112)],
      color: const Color(0xFF8FA8F5),
      fromX: 60,
      fromY: 130,
      fromDeg: 20,
    );
    drawShard(
      rawP: s4,
      pts: [p(126, 8), p(99, 94), p(108, 76)],
      color: const Color(0xFFE6EEFF),
      fromX: 0,
      fromY: -150,
      fromDeg: 0,
    );
  }

  @override
  bool shouldRepaint(covariant _IntroShardsPainter oldDelegate) {
    return s1 != oldDelegate.s1 ||
        s2 != oldDelegate.s2 ||
        s3 != oldDelegate.s3 ||
        s4 != oldDelegate.s4;
  }
}
