import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Smooth curve through [points] (Catmull-Rom converted to Bézier).
Path smoothPath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 0; i < points.length - 1; i++) {
    final before = points[math.max(0, i - 1)];
    final from = points[i];
    final to = points[i + 1];
    final after = points[math.min(points.length - 1, i + 2)];
    final control1 = from + (to - before) / 6;
    final control2 = to - (after - from) / 6;
    path.cubicTo(control1.dx, control1.dy, control2.dx, control2.dy, to.dx, to.dy);
  }
  return path;
}

/// The first [progress] of a path, for draw-in animations.
Path partialPath(Path path, double progress) {
  if (progress >= 1) return path;
  final result = Path();
  for (final metric in path.computeMetrics()) {
    result.addPath(metric.extractPath(0, metric.length * progress), Offset.zero);
  }
  return result;
}

Path dashedPath(Path path, {double dash = 3, double gap = 4}) {
  final result = Path();
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += dash + gap) {
      result.addPath(metric.extractPath(at, math.min(at + dash, metric.length)), Offset.zero);
    }
  }
  return result;
}

class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.color, this.height = 30});

  final List<double> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) =>
            CustomPaint(size: Size(double.infinity, height), painter: _SparkPainter(values, color, t)),
      );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, this.progress);

  final List<double> values;
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce(math.min);
    final range = math.max(values.reduce(math.max) - low, 0.001);
    final path = smoothPath([
      for (final (i, value) in values.indexed)
        Offset(i / (values.length - 1) * size.width, size.height - 3 - (value - low) / range * (size.height - 6)),
    ]);
    canvas.drawPath(
      partialPath(path, progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.progress != progress || old.color != color || !identical(old.values, values);
}
