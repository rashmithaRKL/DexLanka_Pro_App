import 'package:flutter/material.dart';

import '../erp/core/language.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// Text with the design's defaults. [tracking] is letter spacing in em.
class Txt extends StatelessWidget {
  const Txt(
    this.text, {
    super.key,
    this.size = 14,
    this.weight = FontWeight.w400,
    this.color,
    this.tracking = 0,
    this.height,
    this.mono = false,
    this.maxLines,
    this.align,
  }) : upper = false;

  /// Small upper-case label.
  const Txt.eyebrow(this.text, {super.key, this.color, this.size = 11, this.weight = FontWeight.w700})
      : upper = true,
        tracking = 0.07,
        height = null,
        mono = false,
        maxLines = 1,
        align = null;

  final String text;
  final double size, tracking;
  final FontWeight weight;
  final Color? color;
  final double? height;
  final bool mono, upper;
  final int? maxLines;
  final TextAlign? align;

  static TextStyle style(
    BuildContext context, {
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double tracking = 0,
    double? height,
    bool mono = false,
  }) =>
      TextStyle(
        fontFamily: mono ? 'JetBrainsMono' : 'Inter',
        fontSize: size,
        fontWeight: weight,
        color: color ?? DefaultTextStyle.of(context).style.color,
        letterSpacing: size * tracking,
        height: height ?? 1.25,
        fontFeatures: const [FontFeature.tabularFigures()],
        decoration: TextDecoration.none,
      );

  @override
  Widget build(BuildContext context) => Text(
        upper ? tr(text).toUpperCase() : tr(text),
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        textAlign: align,
        style: style(context, size: size, weight: weight, color: color, tracking: tracking, height: height, mono: mono),
      );
}

const semi = FontWeight.w600;
const medium = FontWeight.w500;
const bold = FontWeight.w700;

/// Tap target with a light press effect and a button role for screen readers.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.onTap, required this.child, this.label, this.selected});

  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final bool? selected;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _isDown = false;

  void _set(bool value) {
    if (_isDown != value) setState(() => _isDown = value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        selected: widget.selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          child: AnimatedOpacity(
            opacity: _isDown ? 0.6 : 1,
            duration: Duration(milliseconds: _isDown ? 40 : 180),
            // A label replaces the text inside, so screen readers say it once.
            child: widget.label == null ? widget.child : ExcludeSemantics(child: widget.child),
          ),
        ),
      );
}

class DexCard extends StatelessWidget {
  const DexCard({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius = 18, this.outline});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: c.cardShadow,
      ),
      foregroundDecoration: outline == null
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: outline!, width: 1.5),
            ),
      clipBehavior: Clip.antiAlias,
      padding: padding,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Rounded square with an icon.
class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.size = 36,
    this.iconSize = 19,
    this.radius = 11,
    this.tone = Tone.accent,
    this.background,
    this.color,
    this.filled = false,
  });

  final IconData icon;
  final double size, iconSize, radius;
  final Tone tone;
  final Color? background, color;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background ?? context.colors.tint(tone),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(icon, size: iconSize, fill: filled ? 1 : 0, color: color ?? context.colors.inkOf(tone)),
      );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.text, {super.key, this.tone = Tone.neutral, this.size = 10.5});

  final String text;
  final Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: context.colors.tint(tone), borderRadius: BorderRadius.circular(6)),
        child: Txt(text, size: size, weight: bold, color: context.colors.inkOf(tone), maxLines: 1),
      );
}

/// Rounded status line such as "Synced · confirmed by server".
class StatusPill extends StatelessWidget {
  const StatusPill(this.text, {super.key, required this.icon, required this.tone, this.isSpinning = false});

  final String text;
  final IconData icon;
  final Tone tone;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.inkOf(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: context.colors.tint(tone), borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          isSpinning ? Spinner(icon: icon, size: 15, color: color) : Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(child: Txt(text, size: 12, weight: semi, color: color)),
        ],
      ),
    );
  }
}

class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
    this.count,
    this.height = 34,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;
  final int? count;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = isSelected ? c.onInk : c.text;
    return Tap(
      onTap: onTap,
      selected: isSelected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? c.ink : c.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: isSelected ? c.ink : c.lineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 5)],
            Flexible(child: Txt(label, size: 13, weight: semi, color: color, maxLines: 1)),
            if (count != null) ...[
              const SizedBox(width: 6),
              Txt('$count', size: 13, weight: medium, color: color.withValues(alpha: 0.6)),
            ],
          ],
        ),
      ),
    );
  }
}

enum ButtonKind { primary, outline, disabled, ok, danger, warn, soft, surface }

class DexButton extends StatelessWidget {
  const DexButton(
    this.label, {
    super.key,
    required this.onTap,
    this.kind = ButtonKind.primary,
    this.icon,
    this.height = 48,
    this.isBusy = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback onTap;
  final ButtonKind kind;
  final IconData? icon;
  final double height;
  final bool isBusy, expand;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (background, foreground) = switch (kind) {
      ButtonKind.primary => (c.accent, c.onAccent),
      ButtonKind.outline => (Colors.transparent, c.text),
      ButtonKind.disabled => (c.subtle, c.text3),
      ButtonKind.ok => (c.ok, Colors.white),
      ButtonKind.danger => (c.danger, Colors.white),
      ButtonKind.warn => (c.warnTint, c.warnInk),
      ButtonKind.soft => (c.accentTint, c.accentInk),
      ButtonKind.surface => (c.surface, c.text),
    };
    return Tap(
      onTap: isBusy ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: height,
        padding: EdgeInsets.symmetric(horizontal: expand ? 8 : 14),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(height < 44 ? 10 : 12),
          border: kind == ButtonKind.outline ? Border.all(color: c.lineStrong) : null,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isBusy) ...[
              Spinner(size: 20, color: foreground),
              const SizedBox(width: 8),
            ] else if (icon != null) ...[
              Icon(icon, size: height >= 50 ? 20 : 18, color: foreground),
              SizedBox(width: height >= 50 ? 8 : 6),
            ],
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Txt(
                  label,
                  size: height >= 50 ? 15 : (height >= 46 ? 14.5 : 13.5),
                  weight: semi,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, required this.color, this.height = 6, this.track});

  /// From 0 to 1.
  final double value;
  final Color color;
  final double height;
  final Color? track;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: height,
          color: track ?? context.colors.subtle,
          alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            widthFactor: value.clamp(0.0, 1.0).toDouble(),
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
}

/// Bar split into weighted segments with a small gap.
class SegmentBar extends StatelessWidget {
  const SegmentBar({super.key, required this.segments, this.height = 10});

  final List<({double weight, Color color})> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    final visible = segments.where((segment) => segment.weight > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, segment) in visible.indexed) ...[
              if (index > 0) const SizedBox(width: 2),
              Expanded(flex: (segment.weight * 100).round(), child: ColoredBox(color: segment.color)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Column with hairlines between its children.
class DividedColumn extends StatelessWidget {
  const DividedColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) Container(height: 1, color: context.colors.line),
            child,
          ],
        ],
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.leading, this.badge});

  final String title;
  final Widget? trailing, leading, badge;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 6)],
                Flexible(child: Txt(title, size: 17, weight: semi, tracking: -0.015, maxLines: 1)),
                if (badge != null) ...[const SizedBox(width: 8), badge!],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
}

class LinkText extends StatelessWidget {
  const LinkText(this.text, {super.key, required this.onTap, this.color});

  final String text;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Txt(text, size: 13, weight: semi, color: color ?? context.colors.accentInk),
        ),
      );
}

/// Title and subtitle at the top of a tab.
class TabTitle extends StatelessWidget {
  const TabTitle(this.title, this.subtitle, {super.key, this.trailing});

  final String title, subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Txt(title, size: 28, weight: semi, tracking: -0.03),
                const SizedBox(height: 2),
                Txt(subtitle, size: 12.5, color: context.colors.text2),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
}

/// Label above a value.
class Metric extends StatelessWidget {
  const Metric(this.label, this.value, {super.key, this.labelColor, this.color, this.size = 15, this.suffix});

  final String label, value;
  final Color? labelColor, color;
  final double size;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Txt(label, size: 11, color: labelColor ?? context.colors.text2, maxLines: 1),
          const SizedBox(height: 2),
          Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Txt(value, size: size, weight: semi, color: color),
                ),
              ),
              if (suffix != null) ...[const SizedBox(width: 5), suffix!],
            ],
          ),
        ],
      );
}

/// Segmented control with a sliding thumb.
class SlidingTabs extends StatelessWidget {
  const SlidingTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.icons,
    this.segmentWidth,
    this.onDark = false,
  });

  final List<String> labels;
  final List<IconData>? icons;
  final int index;
  final ValueChanged<int> onChanged;

  /// Fixed segment width. Fills the available width when null.
  final double? segmentWidth;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final count = labels.length;
    final active = onDark ? const Color(0xFF101B32) : c.text;
    final idle = onDark ? const Color(0xFFC9D1DF) : c.text2;
    return Container(
      width: segmentWidth == null ? null : segmentWidth! * count + 6,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: onDark ? const Color(0x1FFFFFFF) : c.subtle,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              alignment: Alignment(count == 1 ? 0 : index * 2 / (count - 1) - 1, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / count,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: onDark ? Colors.white : c.surface,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: onDark ? null : c.cardShadow,
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, label) in labels.indexed)
                Expanded(
                  child: Tap(
                    onTap: () => onChanged(i),
                    selected: i == index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (icons != null) ...[
                            Icon(icons![i], size: 17, color: i == index ? active : idle),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Txt(label,
                                size: segmentWidth == null ? 13 : 12,
                                weight: semi,
                                color: i == index ? active : idle,
                                maxLines: 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Minus, value, plus.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onDecrease,
    required this.onIncrease,
    this.caption,
    this.unit,
    this.height = 60,
  });

  final int value;
  final VoidCallback onDecrease, onIncrease;
  final String? caption, unit;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget button(IconData icon, String label, VoidCallback onTap) => Tap(
          onTap: onTap,
          label: label,
          child: SizedBox(width: 62, height: height, child: Icon(icon, size: height > 55 ? 26 : 24, color: c.text)),
        );
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height > 55 ? 14 : 12),
        border: Border.all(color: c.lineStrong),
      ),
      child: Row(
        children: [
          button(AppIcons.remove, 'Decrease', onDecrease),
          Container(width: 1, color: c.line),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Txt('$value', size: height > 55 ? 26 : 20, weight: semi, tracking: -0.02),
                      if (unit != null) ...[
                        const SizedBox(width: 5),
                        Txt(unit!, size: 12, weight: medium, color: c.text2),
                      ],
                    ],
                  ),
                  if (caption != null) Txt(caption!, size: 11, color: c.text2),
                ],
              ),
            ),
          ),
          Container(width: 1, color: c.line),
          button(AppIcons.add, 'Increase', onIncrease),
        ],
      ),
    );
  }
}

class JournalLine extends StatelessWidget {
  const JournalLine({super.key, required this.side, required this.account, required this.amount});

  final String side, account, amount;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 30, child: Txt(side, size: 12, mono: true, weight: medium, color: context.colors.text2)),
          Expanded(child: Txt(account, size: 12.5)),
          const SizedBox(width: 6),
          Txt(amount, size: 12.5, weight: semi),
        ],
      );
}

/// Icon next to a short line of text.
class IconLine extends StatelessWidget {
  const IconLine(this.icon, this.text, {super.key, this.color, this.iconColor, this.size = 12, this.weight});

  final IconData icon;
  final String text;
  final Color? color, iconColor;
  final double size;
  final FontWeight? weight;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.colors.text2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: size + 4, color: iconColor ?? ink),
        const SizedBox(width: 6),
        Expanded(child: Txt(text, size: size, color: ink, weight: weight ?? FontWeight.w400, height: 1.4)),
      ],
    );
  }
}

/// Centered card for empty and waiting states.
class MessageCard extends StatelessWidget {
  const MessageCard({super.key, required this.title, required this.body, required this.leading, this.action});

  final String title, body;
  final Widget leading;
  final Widget? action;

  @override
  Widget build(BuildContext context) => DexCard(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              leading,
              const SizedBox(height: 10),
              Txt(title, size: 15, weight: semi, align: TextAlign.center),
              const SizedBox(height: 6),
              Txt(body, size: 12.5, color: context.colors.text2, height: 1.45, align: TextAlign.center),
              if (action != null) ...[const SizedBox(height: 14), action!],
            ],
          ),
        ),
      );
}

/// Rotating progress icon.
class Spinner extends StatefulWidget {
  const Spinner({super.key, this.icon = AppIcons.progressActivity, this.size = 24, this.color});

  final IconData icon;
  final double size;
  final Color? color;

  @override
  State<Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<Spinner> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _controller, child: Icon(widget.icon, size: widget.size, color: widget.color));
}
