import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/atlas_theme.dart';
import 'basics.dart';

/// Shows [AppState.toast] above every screen and sheet.
class ToastHost extends StatelessWidget {
  const ToastHost({super.key});

  @override
  Widget build(BuildContext context) {
    final toast = context.app.toast;
    final c = context.colors;
    final media = MediaQuery.of(context);
    // Toasts sit on the ink color, which is the inverse of the page.
    final inverse = c.isDark ? AtlasColors.light : AtlasColors.dark;
    return Positioned(
      left: 16,
      right: 16,
      bottom: media.viewInsets.bottom + media.padding.bottom + 94,
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: toast == null
              ? const SizedBox(key: ValueKey('none'), width: double.infinity)
              : Center(
                  key: ValueKey(toast.text),
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 370),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: c.ink,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: c.floatShadow,
                      ),
                      child: Row(
                        children: [
                          Icon(toast.icon, size: 20, fill: 1, color: inverse.inkOf(toast.tone)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Txt(toast.text, size: 13.5, weight: medium, color: c.onInk, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
