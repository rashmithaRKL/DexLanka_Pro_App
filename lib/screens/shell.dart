import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../navigation/app_navigator.dart';
import '../navigation/reveal.dart';
import '../sheets/ask_atlas_sheet.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';
import 'home/home_screen.dart';
import 'insights_screen.dart';
import 'inventory_screen.dart';
import 'more_screen.dart';
import 'operations_screen.dart';

/// Tab bar, Ask Atlas button and the pages that keep them visible.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _heroes = MaterialApp.createMaterialHeroController();

  @override
  void dispose() {
    _heroes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = context.nav;
    return ValueListenableBuilder(
      valueListenable: nav.shellObserver.top,
      builder: (context, topRoute, _) {
        final tab = nav.highlightedTab(topRoute);
        final isAtRoot = topRoute != '/product' && topRoute != '/warehouse';
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: context.colors.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: PopScope(
            canPop: isAtRoot && context.app.tab == AppTab.home,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              isAtRoot ? nav.goToTab(AppTab.home) : nav.shellKey.currentState!.maybePop();
            },
            child: Scaffold(
              extendBody: true,
              resizeToAvoidBottomInset: false,
              body: HeroControllerScope(
                controller: _heroes,
                child: Navigator(
                  key: nav.shellKey,
                  observers: [nav.shellObserver],
                  onGenerateRoute: (settings) =>
                      MaterialPageRoute<void>(settings: settings, builder: (_) => const _TabPage()),
                ),
              ),
              bottomNavigationBar: _TabBar(selected: tab),
              floatingActionButton: tab == AppTab.more ? null : const _AskAtlasButton(),
            ),
          ),
        );
      },
    );
  }
}

class _TabPage extends StatelessWidget {
  const _TabPage();

  @override
  Widget build(BuildContext context) {
    final tab = context.app.tab;
    return Scaffold(
      body: Appear(
        key: ValueKey(tab),
        child: switch (tab) {
          AppTab.home => const HomeScreen(),
          AppTab.inventory => const InventoryScreen(),
          AppTab.operations => const OperationsScreen(),
          AppTab.insights => const InsightsScreen(),
          AppTab.more => const MoreScreen(),
        },
      ),
    );
  }
}

/// Scrollable tab content with room for the status bar, tab bar and button.
class TabScroll extends StatelessWidget {
  const TabScroll({super.key, required this.storageKey, required this.gap, required this.children});

  final String storageKey;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: PageStorageKey(storageKey),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, bottomBarSpace(context)),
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
      );
}

/// Bottom padding that lets content scroll clear of the tab bar and the button.
double bottomBarSpace(BuildContext context) {
  final bar = (context.isIos ? 50.0 : 72.0) + MediaQuery.viewPaddingOf(context).bottom;
  return bar + 84;
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.selected});

  final AppTab selected;

  static const _items = [
    (AppTab.home, 'Home', AppIcons.home),
    (AppTab.inventory, 'Inventory', AppIcons.inventory2),
    (AppTab.operations, 'Operations', AppIcons.localShipping),
    (AppTab.insights, 'Insights', AppIcons.insights),
    (AppTab.more, 'More', AppIcons.moreHoriz),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isIos = context.isIos;
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final content = Container(
      height: (isIos ? 58 : 72) + inset,
      padding: EdgeInsets.fromLTRB(4, isIos ? 5 : 10, 4, inset),
      decoration: BoxDecoration(
        color: isIos ? c.glass : c.surface,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth / _items.length;
          final pill = isIos ? Size(width - 12, 48) : const Size(60, 32);
          final index = _items.indexWhere((item) => item.$1 == selected);
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 480),
                curve: Curves.easeOutBack,
                top: 0,
                left: width * index + (width - pill.width) / 2,
                width: pill.width,
                height: pill.height,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.accentTint, borderRadius: BorderRadius.circular(16)),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (tab, label, icon) in _items)
                    Expanded(
                      child: Tap(
                        onTap: () => context.nav.goToTab(tab),
                        selected: tab == selected,
                        child: isIos
                            ? _iosItem(c, label, icon, tab == selected)
                            : _androidItem(c, label, icon, tab == selected),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
    final bar = MediaQuery.withNoTextScaling(child: content);
    if (!isIos) return bar;
    return ClipRect(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: bar));
  }

  Widget _iosItem(AtlasColors c, String label, IconData icon, bool isSelected) {
    final color = isSelected ? c.accentInk : c.text3;
    return SizedBox(
      height: 48,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 25, fill: isSelected ? 1 : 0, color: color),
          const SizedBox(height: 2),
          Txt(label, size: 10, weight: semi, color: color, maxLines: 1),
        ],
      ),
    );
  }

  Widget _androidItem(AtlasColors c, String label, IconData icon, bool isSelected) => Column(
        children: [
          SizedBox(
            height: 32,
            child: Icon(icon, size: 24, fill: isSelected ? 1 : 0, color: isSelected ? c.accentInk : c.text2),
          ),
          const SizedBox(height: 4),
          Txt(label, size: 12, weight: isSelected ? bold : medium, color: isSelected ? c.text : c.text2, maxLines: 1),
        ],
      );
}

class _AskAtlasButton extends StatelessWidget {
  const _AskAtlasButton();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isIos = context.isIos;
    return Builder(
      builder: (context) => Tap(
        label: 'Ask Atlas',
        onTap: () => showAskAtlas(context, origin: globalRectOf(context)),
        child: Container(
          height: 56,
          width: isIos ? 56 : null,
          padding: isIos ? null : const EdgeInsets.fromLTRB(16, 0, 20, 0),
          decoration: BoxDecoration(
            color: c.ai,
            borderRadius: BorderRadius.circular(isIos ? 28 : 16),
            boxShadow: const [
              BoxShadow(color: Color(0xA68067F7), blurRadius: 24, spreadRadius: -8, offset: Offset(0, 12)),
            ],
          ),
          child: isIos
              ? const Icon(AppIcons.autoAwesome, size: 26, fill: 1, color: Colors.white)
              : const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.autoAwesome, size: 24, fill: 1, color: Colors.white),
                    SizedBox(width: 10),
                    Txt('Ask Atlas', weight: semi, color: Colors.white),
                  ],
                ),
        ),
      ),
    );
  }
}
