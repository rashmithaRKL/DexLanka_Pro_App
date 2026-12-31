import 'package:flutter/material.dart';

import '../data/models.dart';
import '../screens/product_screen.dart';
import '../screens/receiving/receive_screen.dart';
import '../screens/scanner_screen.dart';
import '../screens/shell.dart';
import '../screens/transfer_screen.dart';
import '../screens/warehouse_screen.dart';
import '../screens/welcome_screen.dart';
import '../state/app_state.dart';
import '../state/transfer.dart';
import 'reveal.dart';

/// All navigation in one place.
///
/// Two navigators: the shell keeps the tab bar visible (tabs, product,
/// warehouse), the root covers it (welcome, scanner, receive, transfer, sheets).
class AppNavigator {
  AppNavigator(this.state);

  final AppState state;
  final rootKey = GlobalKey<NavigatorState>();
  final shellKey = GlobalKey<NavigatorState>();
  late final shellObserver = _TopRouteObserver();

  NavigatorState get _root => rootKey.currentState!;
  NavigatorState? get _shell => shellKey.currentState;

  static const _product = '/product';
  static const _warehouse = '/warehouse';

  /// Tab to highlight: a product belongs to Inventory, a warehouse to Operations.
  AppTab highlightedTab(String? topRoute) => switch (topRoute) {
        _product => AppTab.inventory,
        _warehouse => AppTab.operations,
        _ => state.tab,
      };

  /// Name of the current shell page, used as the iOS back label.
  String get currentTitle => switch (shellObserver.top.value) {
        _product => 'Product',
        _warehouse => 'Warehouse',
        _ => switch (state.tab) {
            AppTab.home => 'Home',
            AppTab.inventory => 'Inventory',
            AppTab.operations => 'Operations',
            AppTab.insights => 'Insights',
            AppTab.more => 'More',
          },
      };

  void _closeRootPages() => _root.popUntil((route) => route.isFirst);

  void goToTab(AppTab tab) {
    _closeRootPages();
    _shell?.popUntil((route) => route.isFirst);
    state.selectTab(tab);
  }

  void openProduct(String productId, {Site? site, int initialTab = 0}) {
    if (site != null) state.selectSite(site);
    final backLabel = currentTitle;
    _closeRootPages();
    _shell!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: _product),
      builder: (_) => ProductScreen(productId: productId, backLabel: backLabel, initialTab: initialTab),
    ));
  }

  void openWarehouse(Site site) {
    final backLabel = currentTitle;
    _closeRootPages();
    if (shellObserver.top.value == _warehouse) _shell!.pop();
    _shell!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: _warehouse),
      builder: (_) =>
          WarehouseScreen(initialSite: site, backLabel: backLabel == 'Warehouse' ? 'Operations' : backLabel),
    ));
  }

  /// [replace] is used by the scanner, so Back skips the camera.
  void openReceiving({bool replace = false}) {
    state.openReceiving();
    final route = MaterialPageRoute<void>(builder: (_) => ReceiveScreen(backLabel: currentTitle));
    replace ? _root.pushReplacement(route) : _root.push(route);
  }

  void openTransfer([Transfer? draft]) {
    draft == null ? state.openTransfer() : state.startTransfer(draft);
    _root.push(MaterialPageRoute<void>(builder: (_) => TransferScreen(backLabel: currentTitle)));
  }

  void openScanner({ScanMode mode = ScanMode.lookup, Rect? origin}) =>
      _root.push(RevealRoute<void>(origin: origin, builder: (_) => ScannerScreen(initialMode: mode)));

  void enterApp() => _root.pushReplacement(_fade(const Shell()));

  void replayWelcome() {
    state.selectTab(AppTab.home);
    _root.pushReplacement(_fade(const WelcomeScreen()));
  }

  PageRoute<void> _fade(Widget page) => PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 700),
        pageBuilder: (_, __, ___) => page,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut), child: child),
      );
}

class _TopRouteObserver extends NavigatorObserver {
  final top = ValueNotifier<String?>(null);

  void _update(Route<dynamic>? route) {
    final name = route?.settings.name;
    // Navigators report routes while building, so tell listeners afterwards.
    WidgetsBinding.instance.addPostFrameCallback((_) => top.value = name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _update(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _update(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _update(previousRoute);
}

class NavigatorScope extends InheritedWidget {
  const NavigatorScope({super.key, required this.navigator, required super.child});

  final AppNavigator navigator;

  @override
  bool updateShouldNotify(NavigatorScope oldWidget) => navigator != oldWidget.navigator;
}

extension AppNavigatorContext on BuildContext {
  AppNavigator get nav => getInheritedWidgetOfExactType<NavigatorScope>()!.navigator;
}
