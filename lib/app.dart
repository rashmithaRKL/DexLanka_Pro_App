import 'package:flutter/material.dart';

import 'navigation/app_navigator.dart';
import 'screens/shell.dart';
import 'screens/welcome_screen.dart';
import 'state/app_state.dart';
import 'theme/atlas_theme.dart';
import 'widgets/toast.dart';

class AtlasApp extends StatefulWidget {
  const AtlasApp({super.key, this.showWelcome = true, this.themeMode, this.platform});

  /// Skip the welcome and sign-in, for tests and previews.
  final bool showWelcome;
  final ThemeMode? themeMode;

  /// Forces the iOS or Android look, for tests and previews.
  final TargetPlatform? platform;

  @override
  State<AtlasApp> createState() => _AtlasAppState();
}

class _AtlasAppState extends State<AtlasApp> {
  final _state = AppState();
  late final _navigator = AppNavigator(_state);

  @override
  void initState() {
    super.initState();
    if (widget.themeMode != null) _state.themeMode = widget.themeMode!;
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
        state: _state,
        child: NavigatorScope(
          navigator: _navigator,
          child: ListenableBuilder(
            listenable: _state,
            builder: (context, _) => MaterialApp(
              title: 'Atlas ERP',
              debugShowCheckedModeBanner: false,
              navigatorKey: _navigator.rootKey,
              theme: buildAtlasTheme(AtlasColors.light).copyWith(platform: widget.platform),
              darkTheme: buildAtlasTheme(AtlasColors.dark).copyWith(platform: widget.platform),
              themeMode: _state.themeMode,
              builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: 0.9,
                maxScaleFactor: 1.3,
                child: Stack(children: [child!, const ToastHost()]),
              ),
              home: widget.showWelcome ? const WelcomeScreen() : const Shell(),
            ),
          ),
        ),
      );
}
