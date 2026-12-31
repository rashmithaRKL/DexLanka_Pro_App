import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../state/app_state.dart';
import '../state/receiving.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';
import '../widgets/page_frame.dart';
import 'home/health_sections.dart';
import 'scanner_screen.dart';
import 'shell.dart';

const _muted = Color(0xFFA9B4C9);

class WarehouseScreen extends StatefulWidget {
  const WarehouseScreen({super.key, required this.initialSite, required this.backLabel});

  final Site initialSite;
  final String backLabel;

  @override
  State<WarehouseScreen> createState() => _WarehouseScreenState();
}

class _WarehouseScreenState extends State<WarehouseScreen> {
  late Site _site = widget.initialSite;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final nav = context.nav;
    final warehouse = warehouseDetails[_site]!;
    return PageFrame(
      title: warehouse.name,
      subtitle: warehouse.company,
      backLabel: widget.backLabel,
      titleHeroTag: _site == widget.initialSite ? 'warehouse-${_site.id}' : null,
      gap: 16,
      bottomPadding: bottomBarSpace(context),
      actions: [BarAction(AppIcons.qrCodeScanner, label: 'Scan', onTap: () => nav.openScanner())],
      children: [
        Row(
          children: [
            for (final site in Site.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoicePill(
                  label: site.label,
                  icon: AppIcons.warehouse,
                  isSelected: site == _site,
                  onTap: () => setState(() => _site = site),
                ),
              ),
          ],
        ),
        _Hero(warehouse),
        Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _Stat('Inbound today', warehouse.inbound, warehouse.inboundNote,
                      icon: AppIcons.southWest, tone: Tone.ok),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Stat('Outbound today', warehouse.outbound, warehouse.outboundNote,
                      icon: AppIcons.northEast, tone: Tone.accent),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _Stat('Pending picks', '${warehouse.picks}', 'lines across 3 waves')),
                const SizedBox(width: 10),
                Expanded(child: _Stat('Pending packing', '${warehouse.packs}', 'orders at 2 stations')),
              ],
            ),
          ],
        ),
        Row(
          children: [
            for (final (label, icon, onTap) in [
              ('Receive', AppIcons.moveToInbox, () => nav.openReceiving()),
              ('Transfer', AppIcons.swapHoriz, () => nav.openTransfer()),
              ('Scan', AppIcons.qrCodeScanner, () => nav.openScanner()),
              ('Count', AppIcons.factCheck, () => nav.openScanner(mode: ScanMode.count)),
            ])
              Expanded(
                child: Tap(
                  onTap: onTap,
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: label == 'Receive' ? c.accent : c.surface,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: label == 'Receive' ? null : c.cardShadow,
                        ),
                        child: Icon(icon, size: 24, color: label == 'Receive' ? c.onAccent : c.accentInk),
                      ),
                      const SizedBox(height: 6),
                      Txt(label, size: 11.5, weight: semi),
                    ],
                  ),
                ),
              ),
          ],
        ),
        _Section(
          'Dock schedule',
          AtlasCard(
            child: DividedColumn(children: [for (final slot in warehouse.docks) DockRow(slot, showAction: true)]),
          ),
        ),
        _Section(
          'Zone capacity',
          AtlasCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(children: [for (final zone in warehouse.zones) _ZoneRow(zone)]),
          ),
        ),
        _Section(
          'Team on shift',
          AtlasCard(child: DividedColumn(children: [for (final member in warehouse.team) _TeamRow(member)])),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.child);

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SectionHeader(title), const SizedBox(height: 10), child],
      );
}

class _Hero extends StatelessWidget {
  const _Hero(this.warehouse);

  final WarehouseDetail warehouse;

  @override
  Widget build(BuildContext context) => Material(
        color: context.colors.hero,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Stack(
            children: [
              const Positioned(right: -60, bottom: -80, child: Glow(size: 200, color: Color(0x615669F5))),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Txt.eyebrow('Stock value', weight: semi, color: _muted),
                              const SizedBox(height: 2),
                              Txt(formatCompactMoney(warehouse.value), size: 28, weight: semi, tracking: -0.03),
                              const SizedBox(height: 2),
                              Txt('${warehouse.skuCount} SKUs · ${warehouse.address}', size: 12, color: _muted),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox.square(
                          dimension: 76,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: warehouse.utilization / 100),
                            duration: const Duration(milliseconds: 700),
                            curve: Curves.easeOutCubic,
                            builder: (_, value, child) => CustomPaint(painter: _RingPainter(value), child: child),
                            child: MediaQuery.withNoTextScaling(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Txt('${warehouse.utilization}%', size: 17, weight: semi),
                                  const Txt('capacity', size: 9.5, color: _muted),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(height: 1, color: const Color(0x17FFFFFF)),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Metric('Stock accuracy', '${warehouse.accuracy}%', labelColor: _muted)),
                        Expanded(
                            child: Metric('Bins used', warehouse.bins.replaceAll(' bins', ''),
                                size: 13, labelColor: _muted)),
                        const SizedBox(width: 8),
                        Expanded(child: Metric('Transfers', '${warehouse.transfers} open', labelColor: _muted)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8;
    final rect = (Offset.zero & size).deflate(4);
    canvas
      ..drawArc(rect, 0, 2 * math.pi, false, paint..color = const Color(0x1AFFFFFF))
      ..drawArc(rect, -math.pi / 2, 2 * math.pi * value, false, paint..color = const Color(0xFF8F9BFF));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.note, {this.icon, this.tone = Tone.neutral});

  final String label, value, note;
  final IconData? icon;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AtlasCard(
      radius: 16,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[Icon(icon, size: 17, color: c.inkOf(tone)), const SizedBox(width: 6)],
              Expanded(child: Txt(label, size: 12, color: c.text2, maxLines: 1)),
            ],
          ),
          const SizedBox(height: 4),
          Txt(value, size: 22, weight: semi),
          const SizedBox(height: 4),
          Txt(note, size: 11.5, color: c.text2, maxLines: 1),
        ],
      ),
    );
  }
}

/// A dock appointment. PO-24118 also reflects the receipt made in this app.
class DockRow extends StatelessWidget {
  const DockRow(this.slot, {super.key, this.showAction = false});

  final DockSlot slot;
  final bool showAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final receiving = context.app.receiving;
    final isReceived = slot.isReceivable && receiving != null && receiving.stage != ReceivingStage.verify;
    final isSynced = receiving?.sync == SyncStatus.synced;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 50, child: Txt(slot.time, size: 12.5, weight: semi)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Txt(slot.title, size: 13.5, weight: semi),
                const SizedBox(height: 3),
                Txt(
                  !isReceived
                      ? slot.detail
                      : isSynced
                          ? 'Receipt posted · GRN-77131'
                          : 'Receipt saved offline · pending sync',
                  size: 12,
                  color: c.text2,
                ),
                if (showAction && slot.isReceivable && !isReceived) ...[
                  const SizedBox(height: 8),
                  AtlasButton('Start receiving',
                      icon: AppIcons.moveToInbox, height: 38, expand: false, onTap: context.nav.openReceiving),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusBadge(
            !isReceived ? slot.status : (isSynced ? 'Received' : 'Pending sync'),
            tone: !isReceived ? slot.tone : (isSynced ? Tone.ok : Tone.warn),
          ),
        ],
      ),
    );
  }
}

class _ZoneRow extends StatelessWidget {
  const _ZoneRow(this.zone);

  final Zone zone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = capacityTone(zone.fill);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.subtle, borderRadius: BorderRadius.circular(8)),
            child: Txt(zone.code, size: 12, weight: bold),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Txt(zone.name, size: 12.5, weight: medium),
                const SizedBox(height: 5),
                ProgressLine(value: zone.fill / 100, color: c.solid(tone)),
              ],
            ),
          ),
          SizedBox(
            width: 54,
            child: Txt('${zone.fill}%',
                size: 13.5, weight: semi, align: TextAlign.right, color: tone == Tone.accent ? c.text : c.inkOf(tone)),
          ),
        ],
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  const _TeamRow(this.member);

  final TeamMember member;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.accentTint, shape: BoxShape.circle),
            child: Txt(member.initials, size: 12, weight: bold, color: c.accentInk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Txt(member.name, size: 13.5, weight: semi)),
                    Txt('${member.progress}%', size: 12, weight: semi),
                  ],
                ),
                const SizedBox(height: 3),
                Txt(member.task, size: 12, color: c.text2),
                const SizedBox(height: 6),
                ProgressLine(value: member.progress / 100, height: 4, color: c.ok),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
