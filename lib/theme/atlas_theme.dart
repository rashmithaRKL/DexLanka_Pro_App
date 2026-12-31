import 'package:flutter/material.dart';

/// Semantic tone shared by badges, toasts, alerts and bars.
enum Tone { ok, warn, danger, accent, ai, neutral }

/// Atlas color tokens. Read them with `context.colors`.
@immutable
class AtlasColors extends ThemeExtension<AtlasColors> {
  const AtlasColors({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.subtle,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.accentInk,
    required this.accentTint,
    required this.onAccent,
    required this.ok,
    required this.okInk,
    required this.okTint,
    required this.warn,
    required this.warnInk,
    required this.warnTint,
    required this.danger,
    required this.dangerInk,
    required this.dangerTint,
    required this.ai,
    required this.aiInk,
    required this.aiTint,
    required this.hero,
    required this.ink,
    required this.onInk,
    required this.scrim,
    required this.glass,
  });

  final bool isDark;
  final Color bg, surface, subtle, line, lineStrong;
  final Color text, text2, text3;
  final Color accent, accentInk, accentTint, onAccent;
  final Color ok, okInk, okTint;
  final Color warn, warnInk, warnTint;
  final Color danger, dangerInk, dangerTint;
  final Color ai, aiInk, aiTint;
  final Color hero, ink, onInk, scrim, glass;

  static const light = AtlasColors(
    isDark: false,
    bg: Color(0xFFF5F7FB),
    surface: Color(0xFFFFFFFF),
    subtle: Color(0xFFEEF1F7),
    line: Color(0xFFE3E7EF),
    lineStrong: Color(0xFFD5DBE6),
    text: Color(0xFF172033),
    text2: Color(0xFF5F6B80),
    text3: Color(0xFF748094),
    accent: Color(0xFF5669F5),
    accentInk: Color(0xFF4255E8),
    accentTint: Color(0xFFEEF0FE),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF16A477),
    okInk: Color(0xFF0E7F5C),
    okTint: Color(0xFFE7F6F0),
    warn: Color(0xFFF0A43A),
    warnInk: Color(0xFFA35F00),
    warnTint: Color(0xFFFDF3E4),
    danger: Color(0xFFE45151),
    dangerInk: Color(0xFFC23434),
    dangerTint: Color(0xFFFCECEC),
    ai: Color(0xFF8067F7),
    aiInk: Color(0xFF6A4FE6),
    aiTint: Color(0xFFF1EEFE),
    hero: Color(0xFF101B32),
    ink: Color(0xFF172033),
    onInk: Color(0xFFFFFFFF),
    scrim: Color(0x73101B32),
    glass: Color(0xE0FFFFFF),
  );

  static const dark = AtlasColors(
    isDark: true,
    bg: Color(0xFF0A1222),
    surface: Color(0xFF101B32),
    subtle: Color(0xFF16233D),
    line: Color(0xFF22304B),
    lineStrong: Color(0xFF2E3D5C),
    text: Color(0xFFE9EDF5),
    text2: Color(0xFF93A0B6),
    text3: Color(0xFF6F7C93),
    accent: Color(0xFF7B8BFF),
    accentInk: Color(0xFF9AA6FF),
    accentTint: Color(0x297B8BFF),
    onAccent: Color(0xFF0A1222),
    ok: Color(0xFF34C793),
    okInk: Color(0xFF4FD6A4),
    okTint: Color(0x2934C793),
    warn: Color(0xFFF5B65A),
    warnInk: Color(0xFFF7C377),
    warnTint: Color(0x29F5B65A),
    danger: Color(0xFFF07272),
    dangerInk: Color(0xFFFF8A8A),
    dangerTint: Color(0x29F07272),
    ai: Color(0xFF9D88FF),
    aiInk: Color(0xFFB3A3FF),
    aiTint: Color(0x299D88FF),
    hero: Color(0xFF16233D),
    ink: Color(0xFFE9EDF5),
    onInk: Color(0xFF0A1222),
    scrim: Color(0x9E000000),
    glass: Color(0xEB101B32),
  );

  /// Strong fill for bars, dots and solid buttons.
  Color solid(Tone tone) => switch (tone) {
        Tone.ok => ok,
        Tone.warn => warn,
        Tone.danger => danger,
        Tone.accent => accent,
        Tone.ai => ai,
        Tone.neutral => text3,
      };

  /// Readable text or icon color on [tint] or on a surface.
  Color inkOf(Tone tone) => switch (tone) {
        Tone.ok => okInk,
        Tone.warn => warnInk,
        Tone.danger => dangerInk,
        Tone.accent => accentInk,
        Tone.ai => aiInk,
        Tone.neutral => text2,
      };

  /// Soft background behind [inkOf].
  Color tint(Tone tone) => switch (tone) {
        Tone.ok => okTint,
        Tone.warn => warnTint,
        Tone.danger => dangerTint,
        Tone.accent => accentTint,
        Tone.ai => aiTint,
        Tone.neutral => subtle,
      };

  List<BoxShadow> get cardShadow => isDark
      ? const [BoxShadow(color: Color(0xFF22304B), spreadRadius: 1)]
      : const [
          BoxShadow(color: Color(0x0D101B32), spreadRadius: 1),
          BoxShadow(color: Color(0x0F101B32), blurRadius: 2, offset: Offset(0, 1)),
        ];

  List<BoxShadow> get floatShadow => isDark
      ? const [
          BoxShadow(color: Color(0x99000000), blurRadius: 32, spreadRadius: -12, offset: Offset(0, 16)),
          BoxShadow(color: Color(0xFF2E3D5C), spreadRadius: 1),
        ]
      : const [BoxShadow(color: Color(0x59101B32), blurRadius: 28, spreadRadius: -10, offset: Offset(0, 12))];

  @override
  AtlasColors copyWith() => this;

  @override
  AtlasColors lerp(covariant AtlasColors? other, double t) => other == null || t < 0.5 ? this : other;
}

extension AtlasColorsContext on BuildContext {
  AtlasColors get colors => Theme.of(this).extension<AtlasColors>()!;

  /// The design has two navigation styles: iOS and Android (Material 3).
  bool get isIos {
    final platform = Theme.of(this).platform;
    return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  }
}

ThemeData buildAtlasTheme(AtlasColors c) {
  final brightness = c.isDark ? Brightness.dark : Brightness.light;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: c.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF5669F5),
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      surface: c.surface,
      onSurface: c.text,
      error: c.danger,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: 0.25),
      selectionHandleColor: c.accent,
    ),
    extensions: [c],
  );
}
