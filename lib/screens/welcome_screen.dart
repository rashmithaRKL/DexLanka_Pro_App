import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../navigation/app_navigator.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/basics.dart';
import '../widgets/charts.dart';
import '../widgets/effects.dart';

enum _SignIn { idle, scanning, done }

const _muted = Color(0xFFA9B4C9);
const _night = Color(0xFF0A1222);

/// Three-slide welcome, then a simulated Face ID / fingerprint sign-in.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  int _slide = 0;
  int _direction = 1;
  _SignIn _signIn = _SignIn.idle;
  final _timers = <Timer>[];

  static const _slides = [
    (
      'One platform.',
      'Every business.',
      Color(0xFF9AA6FF),
      'Retail, wholesale and manufacturing — every company, branch and warehouse in one place.'
    ),
    (
      'Your whole business.',
      'Live, in your pocket.',
      Color(0xFF5EE0B0),
      'Revenue, stock and cash across every company — plus the approvals waiting on you.'
    ),
    (
      'AI that drafts.',
      'You decide.',
      Color(0xFFB3A3FF),
      'Ask anything about your business. Every number links back to its source.'
    ),
  ];

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    super.dispose();
  }

  void _goTo(int slide) {
    if (_signIn != _SignIn.idle || slide == _slide || slide < 0 || slide >= _slides.length) return;
    setState(() {
      _direction = slide > _slide ? 1 : -1;
      _slide = slide;
    });
  }

  // Swap these timers for the local_auth package to use real biometrics.
  void _startSignIn() {
    if (_signIn != _SignIn.idle) return;
    setState(() => _signIn = _SignIn.scanning);
    _timers
      ..add(Timer(const Duration(milliseconds: 1500), () => setState(() => _signIn = _SignIn.done)))
      ..add(Timer(const Duration(milliseconds: 2300), context.nav.enterApp));
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final (title, accentTitle, accent, body) = _slides[_slide];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _night,
        body: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Stack(
            children: [
              const _DriftingGlow(left: -140, top: -80, size: 440, color: Color(0x575669F5), seconds: 14),
              const _DriftingGlow(right: -170, bottom: 110, size: 470, color: Color(0x3D8067F7), seconds: 19),
              Padding(
                padding: EdgeInsets.fromLTRB(22, padding.top + 4, 22, padding.bottom + 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 44,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Txt('0${_slide + 1} / 03',
                              size: 12, mono: true, weight: medium, tracking: 0.12, color: const Color(0xFF93A0B6)),
                          if (_slide < 2)
                            Tap(
                              onTap: () => _goTo(2),
                              child: const Padding(
                                padding: EdgeInsets.fromLTRB(16, 10, 0, 10),
                                child: Txt('Skip', weight: semi, color: Color(0xFFC9D1DF)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragEnd: (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (velocity.abs() > 80) _goTo(_slide + (velocity < 0 ? 1 : -1));
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: _art()))),
                            const SizedBox(height: 12),
                            _SlideText(
                              key: ValueKey(_slide),
                              title: title,
                              accentTitle: accentTitle,
                              accent: accent,
                              body: body,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.bottomCenter,
                      child: _signIn == _SignIn.idle ? _actions(context) : _BiometricCard(status: _signIn),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The slides share one logo, which travels between their layouts.
  Widget _art() {
    final (left, top, size, radius, font, color) = switch (_slide) {
      0 => (122.0, 122.0, 96.0, 28.0, 44.0, const Color(0xFF5669F5)),
      1 => (258.0, 8.0, 52.0, 16.0, 24.0, const Color(0xFF5669F5)),
      _ => (0.0, 78.0, 40.0, 13.0, 19.0, const Color(0xFF8067F7)),
    };
    const duration = Duration(milliseconds: 620);
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 340,
        height: 350,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                transitionBuilder: (child, animation) {
                  final isEntering = child.key == ValueKey(_slide);
                  final shift = 0.13 * _direction * (isEntering ? 1 : -1);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(begin: Offset(shift, 0), end: Offset.zero).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(_slide),
                  child: switch (_slide) {
                    0 => const _OrbitArt(),
                    1 => const _DashboardArt(),
                    _ => const _AssistantArt()
                  },
                ),
              ),
            ),
            AnimatedPositioned(
              duration: duration,
              curve: Curves.easeOutBack,
              left: left,
              top: top,
              width: size,
              height: size,
              child: Hero(
                tag: 'dexlanka-logo',
                flightShuttleBuilder: (_, __, ___, ____, _____) => const FittedBox(child: DexLogo(size: 40)),
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.75),
                        blurRadius: 36,
                        spreadRadius: -12,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: _Sheen(
                    radius: radius,
                    child: Center(child: Txt('D', size: font, weight: bold, tracking: -0.04, color: Colors.white)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final isLast = _slide == 2;
    final isIos = context.isIos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 3; i++)
              Tap(
                label: 'Slide ${i + 1}',
                selected: i == _slide,
                onTap: () => _goTo(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 6, 8),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutBack,
                    width: i == _slide ? 24 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _slide ? Colors.white : const Color(0x47FFFFFF),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Tap(
          onTap: () => isLast ? _startSignIn() : _goTo(_slide + 1),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(color: Color(0x998F9BFF), blurRadius: 36, spreadRadius: -16, offset: Offset(0, 18)),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(!isLast ? AppIcons.arrowForward : (isIos ? AppIcons.face : AppIcons.fingerprint),
                    size: 22, color: const Color(0xFF101B32)),
                const SizedBox(width: 10),
                Txt(!isLast ? 'Continue' : (isIos ? 'Continue with Face ID' : 'Continue with fingerprint'),
                    size: 16, weight: semi, color: const Color(0xFF101B32)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Tap(
            onTap: () => context.readApp.showToast('Email sign-in with MFA comes in the onboarding pass',
                icon: AppIcons.mail, tone: Tone.accent),
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Txt('Sign in with email instead', size: 13.5, weight: medium, color: _muted),
            ),
          ),
        ),
      ],
    );
  }
}

/// Square "A" mark. Shares its tag with the dashboard logo.
class DexLogo extends StatelessWidget {
  const DexLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: context.colors.hero, borderRadius: BorderRadius.circular(size * 0.3)),
          child: Txt('D', size: size * 0.4, weight: bold, color: Colors.white),
        ),
      );
}

class _DriftingGlow extends StatelessWidget {
  const _DriftingGlow({
    this.left,
    this.top,
    this.right,
    this.bottom,
    required this.size,
    required this.color,
    required this.seconds,
  });

  final double? left, top, right, bottom;
  final double size;
  final Color color;
  final int seconds;

  @override
  Widget build(BuildContext context) => Positioned(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        child: Loop(
          duration: Duration(seconds: seconds),
          child: Glow(size: size, color: color),
          builder: (_, t, child) => Transform.translate(offset: Offset(42, -34) * wave(t), child: child),
        ),
      );
}

/// Light that sweeps across the logo.
class _Sheen extends StatelessWidget {
  const _Sheen({required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            Loop(
              duration: const Duration(milliseconds: 3800),
              child: const FractionallySizedBox(
                widthFactor: 0.34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x80FFFFFF), Color(0x00FFFFFF)]),
                  ),
                ),
              ),
              builder: (_, t, child) {
                final sweep = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
                return FractionalTranslation(
                  translation: Offset(-1.2 + 2.4 * Curves.easeInOut.transform(sweep), 0),
                  child: Transform.rotate(angle: math.pi / 10, child: Transform.scale(scaleY: 1.8, child: child)),
                );
              },
            ),
          ],
        ),
      );
}

class _SlideText extends StatelessWidget {
  const _SlideText({
    super.key,
    required this.title,
    required this.accentTitle,
    required this.accent,
    required this.body,
  });

  final String title, accentTitle, body;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _line(title, Colors.white, 150),
          _line(accentTitle, accent, 300),
          const SizedBox(height: 12),
          Appear(
            delay: 450,
            duration: 500,
            rise: 18,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Txt(body, size: 15, height: 1.47, color: _muted),
            ),
          ),
        ],
      );

  Widget _line(String text, Color color, int delay) => ClipRect(
        child: Appear(
          delay: delay,
          duration: 700,
          rise: 26,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Txt(text, size: 34, height: 1.18, weight: semi, tracking: -0.035, color: color),
          ),
        ),
      );
}

// Slide 1 ---------------------------------------------------------------------

class _OrbitArt extends StatelessWidget {
  const _OrbitArt();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 340,
        height: 340,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Loop(
              duration: const Duration(milliseconds: 3200),
              child: const Glow(size: 210, color: Color(0x8C5669F5)),
              builder: (_, t, child) => Opacity(
                opacity: 0.55 + 0.45 * wave(t),
                child: Transform.scale(scale: 1 + 0.14 * wave(t), child: child),
              ),
            ),
            for (final offset in const [0.0, 0.5])
              Loop(
                duration: const Duration(milliseconds: 2800),
                offset: offset,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(34),
                    border: Border.all(color: const Color(0xB38F9BFF), width: 1.5),
                  ),
                ),
                builder: (_, t, child) {
                  final eased = Curves.easeOut.transform(t);
                  return Opacity(
                    opacity: 0.55 * (1 - eased),
                    child: Transform.scale(scale: 0.7 + 1.7 * eased, child: child),
                  );
                },
              ),
            const _Orbit(size: 340, seconds: 60, color: Color(0x14FFFFFF), satellites: [
              (0.0, AppIcons.factory, Color(0xFFF7C377), Color(0x29F0A43A)),
              (0.5, AppIcons.autoAwesome, Color(0xFFB3A3FF), Color(0x2E9D88FF)),
            ]),
            const _Orbit(size: 250, seconds: -40, start: 0.32, color: Color(0x21FFFFFF), satellites: [
              (0.0, AppIcons.warehouse, Color(0xFF4FD6A4), Color(0x2934C793)),
            ]),
            const _Orbit(size: 160, seconds: 26, start: 0.3, color: Color(0x477B8BFF), satellites: [
              (0.0, AppIcons.storefront, Color(0xFF9AA6FF), Color(0x2E7B8BFF)),
            ]),
          ],
        ),
      );
}

class _Orbit extends StatelessWidget {
  const _Orbit({
    required this.size,
    required this.seconds,
    required this.color,
    required this.satellites,
    this.start = 0,
  });

  final double size, start;

  /// Time for one turn. Negative turns the other way.
  final int seconds;
  final Color color;
  final List<(double, IconData, Color, Color)> satellites;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Loop(
          duration: Duration(seconds: seconds.abs()),
          offset: start,
          builder: (_, t, __) => Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color)),
                child: const SizedBox.expand(),
              ),
              for (final (angle, icon, ink, tint) in satellites)
                Transform.translate(
                  offset: Offset.fromDirection((t * seconds.sign + angle) * 2 * math.pi - math.pi / 2, size / 2),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(tint, _night),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: ink.withValues(alpha: 0.4)),
                    ),
                    child: Icon(icon, size: 19, color: ink),
                  ),
                ),
            ],
          ),
        ),
      );
}

// Slide 2 ---------------------------------------------------------------------

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child, required this.padding, this.radius});

  final Widget child;
  final EdgeInsets padding;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    final corners = radius ?? BorderRadius.circular(18);
    return ClipRRect(
      borderRadius: corners,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0x12FFFFFF),
            borderRadius: corners,
            border: Border.all(color: const Color(0x1AFFFFFF)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Floating extends StatelessWidget {
  const _Floating({required this.child, required this.milliseconds, required this.delay, this.offset = 0});

  final Widget child;
  final int milliseconds, delay;
  final double offset;

  @override
  Widget build(BuildContext context) => Appear(
        delay: delay,
        duration: 600,
        rise: 18,
        child: Loop(
          duration: Duration(milliseconds: milliseconds),
          offset: offset,
          child: child,
          builder: (_, t, child) => Transform.translate(offset: Offset(0, -7 * wave(t)), child: child),
        ),
      );
}

class _DashboardArt extends StatelessWidget {
  const _DashboardArt();

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 34,
            width: 304,
            child: _Floating(
              milliseconds: 6000,
              delay: 50,
              child: _GlassCard(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt.eyebrow('Total revenue · Nov 1–15', weight: semi, color: _muted),
                    const SizedBox(height: 6),
                    const Row(
                      children: [
                        Txt(r'$2,841,560', size: 28, weight: semi, tracking: -0.03),
                        SizedBox(width: 10),
                        _ChangeChip('8.2%'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1900),
                      curve: const Interval(0.24, 1, curve: Curves.easeOutCubic),
                      builder: (_, t, __) => CustomPaint(size: const Size(268, 54), painter: _WelcomeLine(t)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 188,
            width: 250,
            child: _Floating(
              milliseconds: 7000,
              delay: 200,
              offset: 0.3,
              child: _GlassCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Txt('Inventory value', size: 12, color: _muted),
                        Txt(r'$3.42M', size: 17, weight: semi),
                      ],
                    ),
                    SizedBox(height: 8),
                    SegmentBar(height: 8, segments: [
                      (weight: 84, color: Color(0xFF34C793)),
                      (weight: 5, color: Color(0xFFF07272)),
                      (weight: 5, color: Color(0xFF7B8BFF)),
                      (weight: 6, color: Color(0xFFF5B65A)),
                    ]),
                    SizedBox(height: 8),
                    Txt('1,284 SKUs · 89% healthy · 23 low', size: 11.5, color: _muted),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: 290,
            width: 240,
            child: _Floating(
              milliseconds: 6500,
              delay: 350,
              offset: 0.6,
              child: _GlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                child: Row(
                  children: [
                    Appear(
                      delay: 1100,
                      duration: 500,
                      rise: 0,
                      scale: 0.3,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(color: Color(0xFF34C793), shape: BoxShape.circle),
                        child: const Icon(AppIcons.check, size: 19, color: _night),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt('PO-24131 approved', size: 13, weight: semi),
                          Txt(r'$48,200 · Sierra Verde Imports', size: 11, color: _muted, maxLines: 1),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
}

class _ChangeChip extends StatelessWidget {
  const _ChangeChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(5, 3, 8, 3),
        decoration: BoxDecoration(color: const Color(0x2E34C793), borderRadius: BorderRadius.circular(99)),
        child: Row(
          children: [
            const Icon(AppIcons.trendingUp, size: 15, color: Color(0xFF5EE0B0)),
            const SizedBox(width: 2),
            Txt(text, size: 12, weight: semi, color: const Color(0xFF5EE0B0)),
          ],
        ),
      );
}

class _WelcomeLine extends CustomPainter {
  _WelcomeLine(this.progress);

  final double progress;

  static const _points = [
    Offset(2, 44),
    Offset(66, 36),
    Offset(124, 32),
    Offset(184, 22),
    Offset(266, 6),
  ];

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
        partialPath(smoothPath(_points), progress),
        Paint()
          ..color = const Color(0xFF8F9BFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );

  @override
  bool shouldRepaint(_WelcomeLine old) => old.progress != progress;
}

// Slide 3 ---------------------------------------------------------------------

class _AssistantArt extends StatelessWidget {
  const _AssistantArt();

  static const _answerCorners = BorderRadius.only(
    topLeft: Radius.circular(4),
    topRight: Radius.circular(18),
    bottomLeft: Radius.circular(18),
    bottomRight: Radius.circular(18),
  );

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned(
            right: 0,
            top: 0,
            width: 250,
            child: Appear(
              delay: 150,
              duration: 500,
              rise: 18,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: const Txt('Which products run out in the next 14 days?',
                    size: 14.5, height: 1.4, weight: medium, color: Color(0xFF101B32)),
              ),
            ),
          ),
          Positioned(
            left: 50,
            right: 0,
            top: 78,
            child: Appear(
              delay: 900,
              duration: 500,
              rise: 18,
              child: _GlassCard(
                radius: _answerCorners,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Txt(
                        '4 products run out within 14 days. Houston DC can cover House Espresso — no purchase needed.',
                        size: 13.5,
                        height: 1.5,
                        color: Color(0xFFE9EDF5)),
                    const SizedBox(height: 10),
                    _row('House Espresso · Dallas DC', '3.7 days'),
                    const SizedBox(height: 6),
                    _row('Oat Milk · Domain store', 'Out now'),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: const Color(0x1F9D88FF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF9D88FF)),
                      ),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Txt('Draft transfer · 400 bags', size: 12.5, weight: semi, color: Color(0xFFC9BEFF)),
                          ),
                          Container(
                            height: 30,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9D88FF),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Txt('Review', size: 12, weight: bold, color: _night),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Appear(
              delay: 1300,
              duration: 500,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(AppIcons.verifiedUser, size: 16, color: Color(0xFF93A0B6)),
                  SizedBox(width: 6),
                  Txt('Drafts only — nothing moves without you', size: 12, color: Color(0xFF93A0B6)),
                ],
              ),
            ),
          ),
        ],
      );

  Widget _row(String label, String value) => Row(
        children: [
          Expanded(child: Txt(label, size: 12, color: const Color(0xFFC9D1DF), maxLines: 1)),
          Txt(value, size: 12, weight: semi, color: const Color(0xFFFF9A9A)),
        ],
      );
}

// Sign-in ---------------------------------------------------------------------

class _BiometricCard extends StatelessWidget {
  const _BiometricCard({required this.status});

  final _SignIn status;

  @override
  Widget build(BuildContext context) {
    final isIos = context.isIos;
    final isDone = status == _SignIn.done;
    return _GlassCard(
      radius: BorderRadius.circular(24),
      padding: const EdgeInsets.all(22),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            SizedBox.square(
              dimension: 84,
              child: isDone
                  ? Appear(
                      rise: 0,
                      scale: 0.3,
                      child: Container(
                        decoration: const BoxDecoration(color: Color(0xFF34C793), shape: BoxShape.circle),
                        child: const Icon(AppIcons.check, size: 44, color: _night),
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        const CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF8F9BFF)),
                        Loop(
                          duration: const Duration(milliseconds: 1200),
                          child: Icon(isIos ? AppIcons.face : AppIcons.fingerprint, size: 42, color: Colors.white),
                          builder: (_, t, child) => Opacity(opacity: 0.4 + 0.6 * wave(t), child: child),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            Txt(isDone ? 'Welcome back, Daniel' : 'Looking for Daniel…', size: 17, weight: semi),
            const SizedBox(height: 6),
            Txt('DexLanka Pro Holdings · Owner · ${isIos ? 'Face ID' : 'Fingerprint'}', size: 13, color: _muted),
          ],
        ),
      ),
    );
  }
}
