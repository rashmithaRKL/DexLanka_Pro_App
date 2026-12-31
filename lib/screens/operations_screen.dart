import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';
import 'shell.dart';
import 'warehouse_screen.dart';

class OperationsScreen extends StatelessWidget {
  const OperationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = context.nav;
    final transfer = context.app.transfer;
    final hasActiveTransfer = transfer != null && transfer.isActive;
    final tiles = [
      _Tile('Scan', 'Look up · receive · count', AppIcons.qrCodeScanner,
          onTap: (rect) => nav.openScanner(origin: rect)),
      _Tile('Receive', 'PO-24118 at dock 2', AppIcons.moveToInbox, onTap: (_) => nav.openReceiving()),
      _Tile('Transfer', hasActiveTransfer ? 'TR-1186 in progress' : 'Move stock between DCs', AppIcons.swapHoriz,
          onTap: (_) => nav.openTransfer()),
      _Tile('Warehouses', 'Dallas · Houston', AppIcons.warehouse, onTap: (_) => nav.openWarehouse(Site.dallas)),
    ];
    return TabScroll(
      storageKey: 'operations',
      gap: 16,
      children: [
        const TabTitle('Operations', 'Atlas Wholesale · Dallas DC'),
        Column(
          children: [
            for (var i = 0; i < tiles.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(children: [Expanded(child: tiles[i]), const SizedBox(width: 10), Expanded(child: tiles[i + 1])]),
            ],
          ],
        ),
        const SectionHeader('In flight'),
        AtlasCard(
          child: DividedColumn(
            children: [
              const _FlightRow(AppIcons.swapHoriz, 'TR-1185 · Houston → Dallas', '240 units · arriving 10:00',
                  'In transit', Tone.accent),
              if (hasActiveTransfer)
                Tap(
                  onTap: nav.openTransfer,
                  child: _FlightRow(
                    AppIcons.swapHoriz,
                    'TR-1186 · ${transfer.from.label} → ${transfer.to.label}',
                    transfer.steps[transfer.step].detail,
                    transfer.steps[transfer.step].title,
                    Tone.warn,
                  ),
                ),
              const _FlightRow(AppIcons.shoppingBasket, 'Wave 3 picking · Dallas DC', 'Mia Kim · 41 of 64 lines', '64%',
                  Tone.neutral),
            ],
          ),
        ),
        const SectionHeader('Next at the dock'),
        AtlasCard(
          child: DividedColumn(
            children: [for (final slot in warehouseDetails[Site.dallas]!.docks.take(3)) DockRow(slot)],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.detail, this.icon, {required this.onTap});

  final String label, detail;
  final IconData icon;
  final void Function(Rect? origin) onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: () => onTap(globalRectOf(context)),
        child: AtlasCard(
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconTile(icon, size: 40, iconSize: 22, radius: 12),
              ),
              const SizedBox(height: 8),
              Txt(label, size: 15, weight: semi),
              const SizedBox(height: 4),
              Txt(detail, size: 12, color: context.colors.text2, maxLines: 1),
            ],
          ),
        ),
      );
}

class _FlightRow extends StatelessWidget {
  const _FlightRow(this.icon, this.title, this.detail, this.status, this.tone);

  final IconData icon;
  final String title, detail, status;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: context.colors.text2),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt(title, size: 13.5, weight: semi),
                  const SizedBox(height: 2),
                  Txt(detail, size: 12, color: context.colors.text2),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusBadge(status, tone: tone),
          ],
        ),
      );
}
