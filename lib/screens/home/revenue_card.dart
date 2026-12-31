import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../state/app_state.dart';
import '../../theme/app_icons.dart';
import '../../theme/atlas_theme.dart';
import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../widgets/charts.dart';
import '../../widgets/effects.dart';

const _muted = Color(0xFFA9B4C9);

class RevenueCard extends StatelessWidget {
  const RevenueCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final company = app.company;
    final currency = company.currency;
    final change = app.revenueChange;
    final isUp = change >= 0;
    final changeColor = isUp ? const Color(0xFF5EE0B0) : const Color(0xFFFF9A9A);
    final chartKey = ValueKey('${company.id}|${app.branch?.id}|${app.period.key}');

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(color: Color(0xB3101B32), blurRadius: 44, spreadRadius: -22, offset: Offset(0, 22)),
        ],
      ),
      child: Material(
        color: context.colors.hero,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Stack(
            children: [
              const Positioned(right: -70, top: -90, child: Glow(size: 240, color: Color(0x6B5669F5))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Txt.eyebrow('Total revenue', weight: semi, color: _muted),
                              const SizedBox(height: 2),
                              Txt('${app.period.label} · $currency', size: 12, color: _muted, maxLines: 1),
                            ],
                          ),
                        ),
                        SlidingTabs(
                          onDark: true,
                          segmentWidth: 46,
                          labels: [for (final period in periods) period.key],
                          index: periods.indexOf(app.period),
                          onChanged: (i) => app.selectPeriod(periods[i]),
                        ),
                      ],
                    ),
                    if (app.isLoading)
                      const _Loading()
                    else ...[
                      const SizedBox(height: 12),
                      _CountUp(value: app.revenue, currency: currency),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
                            decoration: BoxDecoration(
                              color: changeColor.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              children: [
                                Icon(isUp ? AppIcons.trendingUp : AppIcons.trendingDown, size: 16, color: changeColor),
                                const SizedBox(width: 3),
                                Txt(formatPercentChange(change), size: 13, weight: semi, color: changeColor),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Txt(
                              '${app.period.comparison} · ${formatCompactMoney(app.previousRevenue, currency: currency)}',
                              size: 13,
                              color: _muted,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _RevenueChart(key: chartKey),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final label in app.period.axis) Txt(label, size: 11, color: const Color(0xFF8792A8)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(height: 1, color: const Color(0x17FFFFFF)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Metric('Gross margin', '${company.grossMargin.toStringAsFixed(1)}%',
                                labelColor: _muted),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Metric('Sales', '${formatNumber(app.orderCount)} ${company.orderLabel}',
                                labelColor: _muted),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Metric(
                              'Net profit',
                              formatCompactMoney(app.netProfit, currency: currency),
                              labelColor: _muted,
                              suffix: const _EstimateTag(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstimateTag extends StatelessWidget {
  const _EstimateTag();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFF5B65A)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Txt('EST', size: 9, weight: bold, tracking: 0.05, color: Color(0xFFF7C377)),
      );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Loop(
        duration: const Duration(milliseconds: 1200),
        builder: (_, t, child) => Opacity(opacity: 0.4 + 0.6 * wave(t), child: child),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (width, height, gap) in const [(0.7, 36.0, 14.0), (0.45, 14.0, 10.0), (1.0, 120.0, 10.0)])
              FractionallySizedBox(
                widthFactor: width,
                child: Container(
                  height: height,
                  margin: EdgeInsets.only(top: gap),
                  decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(10)),
                ),
              ),
          ],
        ),
      );
}

class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.currency});

  final double value;
  final String currency;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 990),
        curve: Curves.easeOutQuart,
        builder: (_, amount, __) => Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Txt(formatMoney(amount, currency: currency), size: 36, height: 1.11, weight: semi, tracking: -0.035),
          ),
        ),
      );
}

/// Drag or press on the chart to read a day.
class _RevenueChart extends StatefulWidget {
  const _RevenueChart({super.key});

  @override
  State<_RevenueChart> createState() => _RevenueChartState();
}

class _RevenueChartState extends State<_RevenueChart> with SingleTickerProviderStateMixin {
  static const _height = 132.0;

  late final _drawIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..forward();
  int? _hovered;

  @override
  void dispose() {
    _drawIn.dispose();
    super.dispose();
  }

  void _hover(double x, double width, int count) {
    final index = (x / width * (count - 1)).round().clamp(0, count - 1);
    if (index != _hovered) setState(() => _hovered = index);
  }

  void _clear() => setState(() => _hovered = null);

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final current = app.chartCurrent;
    final previous = app.chartPrevious;
    final all = [...current, ...previous];
    final low = all.reduce(math.min) * 0.82;
    final high = all.reduce(math.max) * 1.06;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        List<Offset> points(List<double> series) => [
              for (final (i, value) in series.indexed)
                Offset(i / (series.length - 1) * width, _height - 12 - (value - low) / (high - low) * (_height - 30)),
            ];
        final line = points(current);
        final index = _hovered ?? current.length - 1;
        final dot = line[index];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => _hover(details.localPosition.dx, width, current.length),
          onTapUp: (_) => _clear(),
          onTapCancel: _clear,
          onHorizontalDragStart: (details) => _hover(details.localPosition.dx, width, current.length),
          onHorizontalDragUpdate: (details) => _hover(details.localPosition.dx, width, current.length),
          onHorizontalDragEnd: (_) => _clear(),
          onHorizontalDragCancel: _clear,
          child: SizedBox(
            height: _height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _drawIn,
                    builder: (_, __) => CustomPaint(
                      painter: _RevenuePainter(
                        current: line,
                        previous: points(previous),
                        progress: _drawIn.value,
                        hovered: _hovered == null ? null : dot.dx,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: dot.dx - 5,
                  top: dot.dy - 5,
                  child: FadeTransition(
                    opacity: CurvedAnimation(parent: _drawIn, curve: const Interval(0.7, 1)),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x4D8F9BFF), spreadRadius: 5)],
                      ),
                    ),
                  ),
                ),
                if (_hovered != null)
                  Positioned(
                    left: dot.dx,
                    top: -10,
                    child: FractionalTranslation(
                      translation: Offset(-0.08 - 0.84 * index / (current.length - 1), 0),
                      child: _Tooltip(
                        title: app.period.pointLabels[index],
                        value: formatCompactMoney(current[index], currency: app.company.currency),
                        previous:
                            '${app.period.previousLabel} ${formatCompactMoney(previous[index], currency: app.company.currency)}',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Tooltip extends StatelessWidget {
  const _Tooltip({required this.title, required this.value, required this.previous});

  final String title, value, previous;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 20, spreadRadius: -6, offset: Offset(0, 8)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt(title, size: 11, color: const Color(0xFF5F6B80)),
            Txt(value, weight: semi, color: const Color(0xFF172033)),
            Txt(previous, size: 11, color: const Color(0xFF5F6B80)),
          ],
        ),
      );
}

class _RevenuePainter extends CustomPainter {
  _RevenuePainter({required this.current, required this.previous, required this.progress, required this.hovered});

  final List<Offset> current, previous;
  final double progress;
  final double? hovered;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()..style = PaintingStyle.stroke;
    for (final y in const [34.0, 72.0, 110.0]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), stroke..color = const Color(0x12FFFFFF));
    }
    final fade = Curves.easeOut.transform(((progress - 0.2) / 0.8).clamp(0.0, 1.0));
    final path = smoothPath(current);
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(area, Paint()..color = const Color(0xFF8F9BFF).withValues(alpha: 0.16 * fade))
      ..drawPath(
        dashedPath(smoothPath(previous)),
        stroke
          ..color = Colors.white.withValues(alpha: 0.4 * fade)
          ..strokeWidth = 1.5,
      )
      ..drawPath(
        partialPath(path, Curves.easeOutCubic.transform(progress)),
        stroke
          ..color = const Color(0xFF8F9BFF)
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    if (hovered != null) {
      canvas.drawPath(
        dashedPath(
            Path()
              ..moveTo(hovered!, 0)
              ..lineTo(hovered!, size.height),
            dash: 2,
            gap: 3),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x59FFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(_RevenuePainter old) => true;
}
