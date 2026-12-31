import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Drives [builder] with a repeating 0 to 1 value.
class Loop extends StatefulWidget {
  const Loop({super.key, required this.duration, required this.builder, this.child, this.offset = 0});

  final Duration duration;
  final Widget Function(BuildContext context, double t, Widget? child) builder;
  final Widget? child;

  /// Starting point in the cycle, from 0 to 1.
  final double offset;

  @override
  State<Loop> createState() => _LoopState();
}

class _LoopState extends State<Loop> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) => widget.builder(context, (_controller.value + widget.offset) % 1, child),
      );
}

/// Smooth 0 to 1 to 0 over one loop.
double wave(double t) => (1 - math.cos(t * 2 * math.pi)) / 2;

/// Plays once when first built: fade in while rising by [rise] pixels.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.delay = 0, this.duration = 320, this.rise = 10, this.scale = 1});

  final Widget child;

  /// In milliseconds.
  final int delay, duration;
  final double rise;

  /// Starting scale. Below 1, the child also pops in.
  final double scale;

  @override
  Widget build(BuildContext context) {
    final total = delay + duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, rise * (1 - t)),
          child: scale == 1 ? child : Transform.scale(scale: scale + (1 - scale) * t, child: child),
        ),
      ),
    );
  }
}

/// Soft radial light behind hero cards.
class Glow extends StatelessWidget {
  const Glow({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
            ),
          ),
        ),
      );
}

/// Diagonal stripes used where a photo or camera feed belongs.
class Stripes extends StatelessWidget {
  const Stripes({super.key, required this.first, required this.second, this.width = 8, this.child});

  final Color first, second;
  final double width;
  final Widget? child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _StripePainter(first, second, width), child: child ?? const SizedBox.expand());
}

class _StripePainter extends CustomPainter {
  _StripePainter(this.first, this.second, this.width);

  final Color first, second;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = second);
    final step = width * 2 * math.sqrt2;
    final paint = Paint()
      ..color = first
      ..strokeWidth = width;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x - width, size.height + width), Offset(x + size.height + width, -width), paint);
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => old.first != first || old.second != second || old.width != width;
}
