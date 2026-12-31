import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/atlas_theme.dart';

/// Where a widget is on screen. Used as the starting point of a reveal.
Rect? globalRectOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Opens a full screen by growing it out of [origin].
class RevealRoute<T> extends PageRouteBuilder<T> {
  RevealRoute({required WidgetBuilder builder, this.origin, super.settings})
      : super(
          transitionDuration: const Duration(milliseconds: 480),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (context, _, __) => builder(context),
        );

  final Rect? origin;

  @override
  Widget buildTransitions(
      BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
    final from = origin;
    if (from == null) return FadeTransition(opacity: curve, child: child);
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.35)),
      child: AnimatedBuilder(
        animation: curve,
        child: child,
        builder: (context, child) => ClipRRect(clipper: _ScreenClipper(from, curve.value), child: child),
      ),
    );
  }
}

class _ScreenClipper extends CustomClipper<RRect> {
  _ScreenClipper(this.origin, this.t);

  final Rect origin;
  final double t;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(Rect.lerp(origin, Offset.zero & size, t)!, Radius.circular(lerpDouble(16, 0, t)!));

  @override
  bool shouldReclip(_ScreenClipper old) => old.t != t;
}

/// Bottom sheet that grows out of [origin], or slides up when there is none.
Future<T?> showAtlasSheet<T>(BuildContext context,
        {required WidgetBuilder builder, Rect? origin, double? heightFactor}) =>
    Navigator.of(context, rootNavigator: true).push(_SheetRoute<T>(builder, origin, heightFactor));

class _SheetRoute<T> extends PageRouteBuilder<T> {
  _SheetRoute(this.sheetBuilder, this.origin, this.heightFactor)
      : super(
          opaque: false,
          barrierDismissible: true,
          barrierLabel: 'Close',
          transitionDuration: const Duration(milliseconds: 420),
          reverseTransitionDuration: const Duration(milliseconds: 280),
          pageBuilder: (context, _, __) => const SizedBox.shrink(),
        );

  final WidgetBuilder sheetBuilder;
  final Rect? origin;
  final double? heightFactor;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      _SheetFrame(animation: animation, origin: origin, heightFactor: heightFactor, child: sheetBuilder(context));

  @override
  Widget buildTransitions(BuildContext context, Animation<double> _, Animation<double> __, Widget child) => child;
}

class _SheetFrame extends StatefulWidget {
  const _SheetFrame({required this.animation, required this.origin, required this.heightFactor, required this.child});

  final Animation<double> animation;
  final Rect? origin;
  final double? heightFactor;
  final Widget child;

  @override
  State<_SheetFrame> createState() => _SheetFrameState();
}

class _SheetFrameState extends State<_SheetFrame> {
  late final _curve =
      CurvedAnimation(parent: widget.animation, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: FadeTransition(opacity: _curve, child: ColoredBox(color: c.scrim)),
          ),
        ),
        Positioned.fill(
          bottom: media.viewInsets.bottom,
          child: Flow(
            delegate: _SheetFlow(_curve, widget.origin, widget.heightFactor, media.padding.top),
            children: [
              ClipRRect(
                clipper: _SheetClipper(_curve, widget.origin),
                child: Material(
                  color: c.surface,
                  child: DefaultTextStyle.merge(style: TextStyle(color: c.text), child: widget.child),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SheetFlow extends FlowDelegate {
  _SheetFlow(this.animation, this.origin, this.heightFactor, this.topInset) : super(repaint: animation);

  final Animation<double> animation;
  final Rect? origin;
  final double? heightFactor;
  final double topInset;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    final available = constraints.maxHeight - topInset - 12;
    final wanted = heightFactor == null ? available : (constraints.maxHeight * heightFactor!).clamp(0.0, available);
    return BoxConstraints(
      minWidth: constraints.maxWidth,
      maxWidth: constraints.maxWidth,
      minHeight: heightFactor == null ? 0 : wanted.toDouble(),
      maxHeight: wanted.toDouble(),
    );
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final sheet = context.getChildSize(0)!;
    final end = Offset(0, context.size.height - sheet.height);
    final start = origin?.topLeft ?? Offset(0, context.size.height);
    final at = Offset.lerp(start, end, animation.value)!;
    context.paintChild(0, transform: Matrix4.translationValues(at.dx, at.dy, 0));
  }

  @override
  bool shouldRelayout(_SheetFlow old) => old.heightFactor != heightFactor || old.topInset != topInset;

  @override
  bool shouldRepaint(_SheetFlow old) => old.origin != origin;
}

class _SheetClipper extends CustomClipper<RRect> {
  _SheetClipper(this.animation, this.origin) : super(reclip: animation);

  final Animation<double> animation;
  final Rect? origin;

  @override
  RRect getClip(Size size) {
    final t = animation.value;
    final visible = origin == null ? size : Size.lerp(origin!.size, size, t)!;
    return RRect.fromRectAndCorners(
      Offset.zero & visible,
      topLeft: const Radius.circular(22),
      topRight: const Radius.circular(22),
      bottomLeft: Radius.circular(origin == null ? 0 : 22 * (1 - t)),
      bottomRight: Radius.circular(origin == null ? 0 : 22 * (1 - t)),
    );
  }

  @override
  bool shouldReclip(_SheetClipper old) => old.origin != origin;
}

/// Grab handle plus scrollable, padded content for short sheets.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHandle(),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.paddingOf(context).bottom),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ],
      );
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 150) Navigator.of(context).maybePop();
        },
        child: SizedBox(
          height: 24,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(color: context.colors.lineStrong, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ),
      );
}
