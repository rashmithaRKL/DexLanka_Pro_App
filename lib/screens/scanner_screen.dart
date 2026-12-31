import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../state/app_state.dart';
import '../state/transfer.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';

enum ScanMode { lookup, receive, count }

enum _ScanResult { idle, reading, found, notOnOrder, counting, purchaseOrder, unknown }

enum _DemoCode { product, purchaseOrder, damaged }

/// Scanner with a simulated camera.
///
/// To scan for real, replace [_CameraPlaceholder] with a camera view (for
/// example the mobile_scanner package) and call [_ScannerScreenState._scan].
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, this.initialMode = ScanMode.lookup});

  final ScanMode initialMode;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  static const _bin = 'B-04-03-1';

  late ScanMode _mode = widget.initialMode;
  _ScanResult _result = _ScanResult.idle;
  bool _isTorchOn = false;
  int _count = 1;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _reset() {
    _timer?.cancel();
    setState(() => _result = _ScanResult.idle);
  }

  void _scan(_DemoCode code) {
    context.readApp.hideToast();
    setState(() => _result = _ScanResult.reading);
    _timer = Timer(const Duration(milliseconds: 750), () {
      setState(() {
        _count = 1;
        _result = switch (code) {
          _DemoCode.purchaseOrder => _ScanResult.purchaseOrder,
          _DemoCode.damaged => _ScanResult.unknown,
          _DemoCode.product => switch (_mode) {
              ScanMode.lookup => _ScanResult.found,
              ScanMode.receive => _ScanResult.notOnOrder,
              ScanMode.count => _ScanResult.counting,
            },
        };
      });
      if (_result == _ScanResult.purchaseOrder) {
        _timer = Timer(const Duration(milliseconds: 1100), () => context.nav.openReceiving(replace: true));
      }
    });
  }

  void _typeCode() => context.readApp
      .showToast('Manual entry: type a SKU, barcode or PO number', icon: AppIcons.keyboard, tone: Tone.accent);

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final frameTop = size.height * 0.27;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF05080F),
        body: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Stack(
            children: [
              Positioned.fill(child: _CameraPlaceholder(isTorchOn: _isTorchOn)),
              Positioned(
                left: 16,
                right: 16,
                top: padding.top + 8,
                child: Row(
                  children: [
                    _RoundButton(AppIcons.close, label: 'Close', onTap: () => Navigator.of(context).maybePop()),
                    Expanded(
                      child: Center(
                        child: SlidingTabs(
                          onDark: true,
                          segmentWidth: 72,
                          labels: const ['Look up', 'Receive', 'Count'],
                          index: _mode.index,
                          onChanged: (i) {
                            _mode = ScanMode.values[i];
                            _reset();
                          },
                        ),
                      ),
                    ),
                    _RoundButton(
                      _isTorchOn ? AppIcons.flashlightOn : AppIcons.flashlightOff,
                      label: 'Flashlight',
                      isOn: _isTorchOn,
                      onTap: () => setState(() => _isTorchOn = !_isTorchOn),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: frameTop,
                child: Column(
                  children: [
                    _Viewfinder(isIdle: _result == _ScanResult.idle, isReading: _result == _ScanResult.reading),
                    const SizedBox(height: 16),
                    Txt(
                      switch (_mode) {
                        ScanMode.lookup => 'Point at any barcode or QR code',
                        ScanMode.receive => 'Scan the PO label, then each item',
                        ScanMode.count => 'Scan the bin, then each item',
                      },
                      weight: medium,
                      color: const Color(0xD9FFFFFF),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: padding.bottom + 12,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: _panel(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final product = productById('esp');
    final name = '${product.name} · ${product.size}';
    return switch (_result) {
      _ScanResult.reading => const SizedBox.shrink(),
      _ScanResult.idle => _DemoCodes(onScan: _scan, onTypeCode: _typeCode),
      _ScanResult.found => _ResultCard(
          icon: AppIcons.checkCircle,
          tone: Tone.ok,
          title: name,
          detail: '${product.barcode} · ${product.sku}',
          isDetailMono: true,
          extra: _FoundDetails(available: context.app.stockOf(product, Site.dallas).available, bin: _bin),
          actions: [
            AtlasButton('Scan next', kind: ButtonKind.outline, onTap: _reset),
            AtlasButton('Open product', onTap: () => context.nav.openProduct(product.id, site: Site.dallas)),
          ],
        ),
      _ScanResult.notOnOrder => _ResultCard(
          icon: AppIcons.report,
          tone: Tone.warn,
          title: 'Not on PO-24118',
          detail: '$name isn’t expected in this delivery. Set it aside — it won’t be added to stock.',
          actions: [
            AtlasButton('Scan next', kind: ButtonKind.outline, onTap: _reset),
            AtlasButton('Report extra item', kind: ButtonKind.warn, onTap: () {
              context.readApp.showToast('Extra item reported on PO-24118', icon: AppIcons.report, tone: Tone.warn);
              _reset();
            }),
          ],
        ),
      _ScanResult.counting => _ResultCard(
          title: name,
          eyebrow: 'Blind count · bin $_bin',
          detail: 'System quantity is hidden until you submit',
          extra: QuantityStepper(
            value: _count,
            onDecrease: () => setState(() => _count = _count > 0 ? _count - 1 : 0),
            onIncrease: () => setState(() => _count++),
          ),
          actions: [
            AtlasButton('Save count', height: 52, onTap: () {
              context.readApp.showToast('Saved to count CC-0219 · blind count, variance checked by the server',
                  icon: AppIcons.factCheck);
              _reset();
            }),
          ],
        ),
      _ScanResult.purchaseOrder => const _ResultCard(
          icon: AppIcons.progressActivity,
          isIconSpinning: true,
          tone: Tone.accent,
          title: 'PO-24118 · Kettleworks Ltd.',
          detail: '4 lines · opening receiving…',
        ),
      _ScanResult.unknown => _ResultCard(
          icon: AppIcons.error,
          tone: Tone.danger,
          title: 'Code not recognised',
          detail: '0 850012 3??2 1 is partly unreadable. Try more light, or enter the code by hand.',
          actions: [
            AtlasButton('Type code', kind: ButtonKind.outline, onTap: _typeCode),
            AtlasButton('Try again', onTap: _reset),
          ],
        ),
    };
  }
}

class _CameraPlaceholder extends StatelessWidget {
  const _CameraPlaceholder({required this.isTorchOn});

  final bool isTorchOn;

  @override
  Widget build(BuildContext context) => Stripes(
        first: const Color(0xFF0C1424),
        second: const Color(0xFF0A1120),
        width: 10,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          color: isTorchOn ? const Color(0x12FFFFFF) : Colors.transparent,
          alignment: const Alignment(0, 0.3),
          child: const Txt('LIVE CAMERA FEED',
              size: 11, mono: true, weight: medium, tracking: 0.08, color: Color(0x38FFFFFF)),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(this.icon, {required this.label, required this.onTap, this.isOn = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isOn;

  @override
  Widget build(BuildContext context) => Tap(
        label: label,
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: isOn ? Colors.white : const Color(0x24FFFFFF), shape: BoxShape.circle),
          child: Icon(icon, size: 22, color: isOn ? const Color(0xFF101B32) : Colors.white),
        ),
      );
}

class _Viewfinder extends StatelessWidget {
  const _Viewfinder({required this.isIdle, required this.isReading});

  final bool isIdle, isReading;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 270,
        height: 170,
        child: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: _CornerPainter())),
            if (isIdle)
              Loop(
                duration: const Duration(milliseconds: 2200),
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF8F9BFF),
                    boxShadow: [BoxShadow(color: Color(0xCC8F9BFF), blurRadius: 14, spreadRadius: 2)],
                  ),
                ),
                builder: (_, t, child) => Align(alignment: Alignment(0, -0.84 + 1.68 * wave(t)), child: child),
              ),
            if (isReading)
              Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0x298F9BFF), borderRadius: BorderRadius.circular(14)),
                child: const Spinner(size: 34, color: Colors.white),
              ),
          ],
        ),
      );
}

class _CornerPainter extends CustomPainter {
  const _CornerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const arm = 34.0;
    const inset = 1.5;
    final frame = RRect.fromRectAndRadius(
        Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset), const Radius.circular(13));
    final corners = Path()
      ..addRect(const Rect.fromLTWH(0, 0, arm, arm))
      ..addRect(Rect.fromLTWH(size.width - arm, 0, arm, arm))
      ..addRect(Rect.fromLTWH(0, size.height - arm, arm, arm))
      ..addRect(Rect.fromLTWH(size.width - arm, size.height - arm, arm, arm));
    canvas
      ..clipPath(corners)
      ..drawRRect(
        frame,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(_CornerPainter old) => false;
}

class _DemoCodes extends StatelessWidget {
  const _DemoCodes({required this.onScan, required this.onTypeCode});

  final ValueChanged<_DemoCode> onScan;
  final VoidCallback onTypeCode;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xD1101B32),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x14FFFFFF)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Txt.eyebrow('Simulate a scan', color: const Color(0xFF93A0B6))),
                Tap(
                  onTap: onTypeCode,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(AppIcons.keyboard, size: 16, color: Color(0xFF9AA6FF)),
                        SizedBox(width: 4),
                        Txt('Type code', size: 12.5, weight: semi, color: Color(0xFF9AA6FF)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (i, (code, icon, label)) in const [
                  (_DemoCode.product, AppIcons.barcode, 'Product'),
                  (_DemoCode.purchaseOrder, AppIcons.qrCode2, 'PO label'),
                  (_DemoCode.damaged, AppIcons.brokenImage, 'Damaged'),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Tap(
                      onTap: () => onScan(code),
                      child: Container(
                        height: 66,
                        decoration:
                            BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(14)),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 22, color: Colors.white),
                            const SizedBox(height: 4),
                            Txt(label, size: 12, weight: semi, maxLines: 1),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.title,
    required this.detail,
    this.eyebrow,
    this.icon,
    this.tone = Tone.accent,
    this.isIconSpinning = false,
    this.isDetailMono = false,
    this.extra,
    this.actions = const [],
  });

  final String title, detail;
  final String? eyebrow;
  final IconData? icon;
  final Tone tone;
  final bool isIconSpinning, isDetailMono;
  final Widget? extra;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Appear(
      rise: 60,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: c.text),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    if (isIconSpinning)
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.tint(tone), borderRadius: BorderRadius.circular(12)),
                        child: Spinner(color: c.inkOf(tone)),
                      )
                    else
                      IconTile(icon!, size: 44, iconSize: 24, radius: 12, tone: tone),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (eyebrow != null) ...[Txt.eyebrow(eyebrow!, color: c.text2), const SizedBox(height: 2)],
                        Txt(title, size: 15, weight: semi),
                        const SizedBox(height: 3),
                        Txt(detail,
                            size: isDetailMono ? 11 : 12.5,
                            mono: isDetailMono,
                            weight: isDetailMono ? medium : FontWeight.w400,
                            height: 1.4,
                            color: c.text2),
                      ],
                    ),
                  ),
                ],
              ),
              if (extra != null) ...[const SizedBox(height: 12), extra!],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (i, action) in actions.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: action),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FoundDetails extends StatelessWidget {
  const _FoundDetails({required this.available, required this.bin});

  final int available;
  final String bin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isLow = available < productById('esp').stock[Site.dallas]!.reorderPoint;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(child: Metric('Available', formatNumber(available), color: isLow ? c.dangerInk : c.okInk)),
          Expanded(child: Metric('Location', Site.dallas.label)),
          Expanded(child: Metric('Pick bin', bin)),
        ],
      ),
    );
  }
}
