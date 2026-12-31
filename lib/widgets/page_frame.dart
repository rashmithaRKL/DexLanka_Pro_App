import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import 'basics.dart';

/// Frame for pushed pages: title bar, scrolling content and an optional bottom bar.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.backLabel,
    required this.children,
    this.actions = const [],
    this.bottomBar,
    this.bottomPadding,
    this.gap = 14,
    this.titleHeroTag,
  });

  final String title, subtitle, backLabel;
  final List<Widget> children, actions;
  final Widget? bottomBar;
  final double? bottomPadding;
  final double gap;
  final Object? titleHeroTag;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      extendBody: true,
      body: Column(
        children: [
          _TitleBar(
            title: title,
            subtitle: subtitle,
            backLabel: backLabel,
            actions: actions,
            heroTag: titleHeroTag,
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding ?? inset + (bottomBar == null ? 32 : 100)),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, child) in children.indexed) ...[
                          if (index > 0) SizedBox(height: gap),
                          child,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: bottomBar == null ? null : _BottomBar(child: bottomBar!),
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.title,
    required this.subtitle,
    required this.backLabel,
    required this.actions,
    required this.heroTag,
  });

  final String title, subtitle, backLabel;
  final List<Widget> actions;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isIos = context.isIos;
    Widget titleText = Txt(title, size: isIos ? 16 : 19, weight: semi, maxLines: 1);
    if (heroTag != null) titleText = TextHero(tag: heroTag!, child: titleText);
    final titles = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: isIos ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        titleText,
        Txt(subtitle, size: isIos ? 11 : 12, color: c.text2, maxLines: 1),
      ],
    );
    final back = Tap(
      label: 'Back',
      onTap: () => Navigator.of(context).maybePop(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
        child: isIos
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.arrowBackIosNew, size: 20, color: c.accentInk),
                  const SizedBox(width: 2),
                  Txt(backLabel, size: 16, weight: medium, color: c.accentInk, maxLines: 1),
                ],
              )
            : Icon(AppIcons.arrowBack, size: 24, color: c.text),
      ),
    );
    final trailing = Row(mainAxisSize: MainAxisSize.min, children: actions);
    return Container(
      padding: EdgeInsets.fromLTRB(6, MediaQuery.viewPaddingOf(context).top, 6, 0),
      decoration: BoxDecoration(color: c.bg, border: Border(bottom: BorderSide(color: c.line))),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.1,
        child: SizedBox(
          height: isIos ? 48 : 64,
          child: isIos
              ? NavigationToolbar(leading: back, middle: titles, trailing: trailing, middleSpacing: 8)
              : Row(children: [back, Expanded(child: titles), trailing]),
        ),
      ),
    );
  }
}

class BarAction extends StatelessWidget {
  const BarAction(this.icon, {super.key, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        label: label,
        onTap: onTap,
        child: SizedBox(width: 40, height: 44, child: Icon(icon, size: 22, color: context.colors.text)),
      );
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewPaddingOf(context).bottom),
          decoration: BoxDecoration(color: c.glass, border: Border(top: BorderSide(color: c.line))),
          child: child,
        ),
      ),
    );
  }
}

/// Text that travels between two pages, scaling to its new size on the way.
class TextHero extends StatelessWidget {
  const TextHero({super.key, required this.tag, required this.child});

  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) => Hero(
        tag: tag,
        flightShuttleBuilder: (_, __, ___, ____, toContext) => FittedBox(
          alignment: Alignment.centerLeft,
          child: DefaultTextStyle(
            style: TextStyle(color: toContext.colors.text),
            child: (toContext.widget as Hero).child,
          ),
        ),
        child: child,
      );
}
