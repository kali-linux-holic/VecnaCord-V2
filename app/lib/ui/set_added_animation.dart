import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Displays an intense full-screen overlay animation whenever a custom set is
/// saved, imported, or activated. If [isSpecial] is true (for the 10 special
/// Vecna sets), plays the unique multi-ring "VECNA SPECIAL SET ADDED" sequence.
Future<void> showSetAddedAnimation(
  BuildContext context, {
  required String setName,
  required bool isSpecial,
}) async {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _SetAddedOverlay(
      setName: setName,
      isSpecial: isSpecial,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _SetAddedOverlay extends StatefulWidget {
  const _SetAddedOverlay({
    required this.setName,
    required this.isSpecial,
    required this.onDone,
  });

  final String setName;
  final bool isSpecial;
  final VoidCallback onDone;

  @override
  State<_SetAddedOverlay> createState() => _SetAddedOverlayState();
}

class _SetAddedOverlayState extends State<_SetAddedOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isSpecial ? 2200 : 1550),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onDone();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final v = _ctrl.value;
          final fade = v < 0.12
              ? (v / 0.12)
              : (v > 0.78 ? (1.0 - (v - 0.78) / 0.22) : 1.0);
          final impact = v < 0.35
              ? math.sin(v * math.pi * 16) * (1.0 - v / 0.35) *
                  (widget.isSpecial ? 10.0 : 6.0)
              : 0.0;
          final ring1 = Curves.easeOutCubic.transform((v / 0.65).clamp(0.0, 1.0));
          final ring2 = Curves.easeOutCubic
              .transform(((v - 0.12) / 0.7).clamp(0.0, 1.0));
          final flashOpacity =
              v < 0.22 ? (1.0 - v / 0.22) * (widget.isSpecial ? 0.45 : 0.25) : 0.0;
          final scale = v < 0.18
              ? (0.7 + 0.35 * Curves.easeOutBack.transform(v / 0.18))
              : (v > 0.80 ? (1.0 + 0.1 * ((v - 0.80) / 0.20)) : 1.0);

          final primary = widget.isSpecial
              ? const Color(0xFFFF1E42)
              : const Color(0xFFE11D38);
          final secondary = widget.isSpecial
              ? const Color(0xFF2347E8)
              : const Color(0xFF8F0C20);

          return Material(
            color: Colors.transparent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (fade > 0.01)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.55 * fade),
                  ),
                if (flashOpacity > 0.01)
                  ColoredBox(
                    color: primary.withValues(alpha: flashOpacity),
                  ),
                // Shockwave rings
                Center(
                  child: Transform.scale(
                    scale: ring1 * (widget.isSpecial ? 3.8 : 2.6),
                    child: Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: primary.withValues(alpha: (1.0 - ring1) * 0.85),
                          width: widget.isSpecial ? 3.5 : 2.5,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.isSpecial && ring2 > 0)
                  Center(
                    child: Transform.scale(
                      scale: ring2 * 4.5,
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                secondary.withValues(alpha: (1.0 - ring2) * 0.9),
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
                // Center badge
                Center(
                  child: Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(impact, -impact * 0.5),
                      child: Transform.scale(
                        scale: scale,
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 28),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 18,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: widget.isSpecial
                                  ? [
                                      const Color(0xFF1A050B),
                                      const Color(0xFF0A0E2E),
                                    ]
                                  : [
                                      const Color(0xFF18070B),
                                      const Color(0xFF0C0507),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: primary,
                              width: widget.isSpecial ? 2.2 : 1.6,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: primary.withValues(alpha: 0.65),
                                blurRadius: widget.isSpecial ? 38 : 24,
                              ),
                              if (widget.isSpecial)
                                BoxShadow(
                                  color: secondary.withValues(alpha: 0.55),
                                  blurRadius: 48,
                                ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.isSpecial
                                    ? Icons.bolt_rounded
                                    : Icons.warning_amber_rounded,
                                color: widget.isSpecial
                                    ? const Color(0xFFFF4D6D)
                                    : primary,
                                size: widget.isSpecial ? 42 : 34,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                widget.isSpecial
                                    ? '⚡ VECNA SPECIAL SET ADDED ⚡'
                                    : 'SET ADDED',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: widget.isSpecial ? 18 : 17,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: widget.isSpecial ? 2.2 : 2.8,
                                  shadows: [
                                    Shadow(color: primary, blurRadius: 16),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                widget.setName.toUpperCase(),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: widget.isSpecial
                                      ? const Color(0xFFC9D8FF)
                                      : const Color(0xFFFF9EB0),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
