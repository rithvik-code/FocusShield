import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';

class BigTimerRing extends StatelessWidget {
  const BigTimerRing({
    super.key,
    required this.progress, // 0..1
    required this.label,
    required this.sublabel,
    this.size = 260,
  });

  final double progress;
  final String label;
  final String sublabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(progress: progress),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: theme.textTheme.displayLarge?.copyWith(fontFamily: 'JetBrainsMono')),
              const SizedBox(height: 4),
              Text(sublabel, style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.neutral400)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 12;
    final bg = Paint()
      ..color = AppTheme.neutral600.withOpacity(0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    final fg = Paint()
      ..color = AppTheme.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, bg);
    final sweep = 2 * pi * progress.clamp(0.0, 1.0);
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -pi / 2, sweep, false, fg);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}
