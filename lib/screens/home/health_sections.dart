import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../data/models.dart';
import '../../navigation/app_navigator.dart';
import '../../state/app_state.dart';
import '../../state/transfer.dart';
import '../../theme/app_icons.dart';
import '../../theme/atlas_theme.dart';
import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../widgets/page_frame.dart';

/// Capacity from 80% needs attention, from 90% is critical.
Tone capacityTone(int percent) => percent >= 90
    ? Tone.danger
    : percent >= 80
        ? Tone.warn
        : Tone.accent;

class SalesMixSection extends StatelessWidget {
  const SalesMixSection({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final company = app.company;
    final slices = company.salesMix;
    final palette = [c.accent, c.ai, c.ok];
    final (title, note) = switch (company.id) {
      'all' => ('Sales by company', 'Intercompany sales eliminated · MXN translated at 18.40 period average'),
      'manuf' => (
          'Sales by channel',
          'Company ledger in MXN · includes intercompany sales to Wholesale and Retail, eliminated in the group view'
        ),
      _ => ('Sales by branch', 'Company ledger · ${company.currency}'),
    };
    final shift = app.period.revenueChange - companies.first.revenueChange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title, trailing: Txt(app.period.label, size: 12, color: c.text2)),
        const SizedBox(height: 10),
        AtlasCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentBar(
                height: 12,
                segments: [
                  for (final (i, slice) in slices.indexed) (weight: slice.value / 1000, color: palette[i % 3]),
                ],
              ),
              for (final (i, slice) in slices.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: palette[i % 3], borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Txt(slice.name, size: 13.5, weight: medium, maxLines: 1)),
                      Txt(formatPercentChange(slice.change + shift),
                          size: 12, weight: semi, color: slice.change >= 0 ? c.okInk : c.dangerInk),
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 72),
                        child: Txt(formatCompactMoney(slice.value * app.period.factor, currency: company.currency),
                            size: 13.5, weight: semi, align: TextAlign.right),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Container(height: 1, color: c.line),
              const SizedBox(height: 10),
              Txt(note, size: 11.5, height: 1.45, color: c.text2),
            ],
          ),
        ),
      ],
    );
  }
}

class InventoryHealthSection extends StatelessWidget {
  const InventoryHealthSection({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final nav = context.nav;
    final company = app.company;
    final total = company.health.fold(0, (a, b) => a + b);
    final segments = [
      ('Healthy', c.ok),
      ('Low', c.danger),
      ('Out', c.dangerInk),
      ('Excess', c.accent),
      ('Expiring', c.warn),
    ];
    final alerts = app.visibleAlerts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Inventory health',
          trailing: LinkText('All products', onTap: () => nav.goToTab(AppTab.inventory)),
        ),
        const SizedBox(height: 6),
        AtlasCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Txt('Stock value · ${formatNumber(company.skuCount)} SKUs', size: 12, color: c.text2),
                        const SizedBox(height: 2),
                        Txt(formatCompactMoney(app.inventoryValue, currency: company.currency),
                            size: 24, weight: semi, tracking: -0.025),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Txt('Healthy', size: 12, color: c.text2),
                      const SizedBox(height: 2),
                      Txt('${(company.health.first / total * 100).round()}%', size: 17, weight: semi, color: c.okInk),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SegmentBar(segments: [
                // Small groups get at least 4% so they stay visible.
                for (final (i, count) in company.health.indexed)
                  (
                    weight: count == 0 ? 0 : (count / total * 100).clamp(4, 100).toDouble(),
                    color: segments[i].$2,
                  ),
              ]),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final (i, (label, color)) in segments.indexed)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(formatNumber(company.health[i]), size: 15, weight: semi),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                              ),
                              const SizedBox(width: 4),
                              Flexible(child: Txt(label, size: 11, color: c.text2, maxLines: 1)),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Icon(AppIcons.hourglassBottom, size: 19, color: c.warnInk),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: formatCompactMoney(company.deadValue, currency: company.currency),
                              style: const TextStyle(fontWeight: semi),
                            ),
                            TextSpan(text: ' tied up in ${company.deadSkus} SKUs with no sales in 90 days'),
                          ],
                        ),
                        style: Txt.style(context, size: 12.5, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(height: 1, color: c.line),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: c.danger, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  const Expanded(child: Txt('Low-stock alerts', size: 13, weight: semi)),
                  LinkText('See ${alerts.length}', onTap: () {
                    app.setFilter(InventoryFilter.low);
                    nav.goToTab(AppTab.inventory);
                  }),
                ],
              ),
              if (alerts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: IconLine(AppIcons.checkCircle, 'Every product is above its reorder point',
                      size: 13, color: c.okInk),
                )
              else
                for (final alert in alerts.take(3)) _AlertRow(alert),
            ],
          ),
        ),
      ],
    );
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow(this.alert);

  final StockAlert alert;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final nav = context.nav;
    final isUrgent = alert.daysLeft < 3;
    final days = alert.daysLeft.toStringAsFixed(1).replaceAll('.0', '');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
      child: Row(
        children: [
          Expanded(
            child: Tap(
              onTap: () => alert.productId == null
                  ? app.showToast('${alert.name} is a raw material — opens in Manufacturing',
                      icon: AppIcons.info, tone: Tone.accent)
                  : nav.openProduct(alert.productId!, site: Site.dallas),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt(alert.name, size: 13.5, weight: semi, maxLines: 1),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      SizedBox(
                        width: 50,
                        child: ProgressLine(
                          value: alert.coverage.clamp(4, 100) / 100,
                          height: 5,
                          color: isUrgent ? c.danger : c.warn,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Txt(alert.available <= 0 ? 'Out of stock' : '$days days left',
                          size: 11.5, weight: semi, color: isUrgent ? c.dangerInk : c.warnInk),
                      const SizedBox(width: 8),
                      Expanded(child: Txt(alert.location, size: 11.5, color: c.text2, maxLines: 1)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          AtlasButton(
            alert.canTransfer ? 'Transfer' : 'Reorder',
            height: 36,
            expand: false,
            kind: ButtonKind.soft,
            onTap: () => alert.canTransfer
                ? nav.openTransfer(Transfer(isDraftedByAi: true))
                : app.showToast('Draft PO created for ${alert.name} · awaiting approval', icon: AppIcons.shoppingCart),
          ),
        ],
      ),
    );
  }
}

class WarehousePerformanceSection extends StatefulWidget {
  const WarehousePerformanceSection({super.key});

  @override
  State<WarehousePerformanceSection> createState() => _WarehousePerformanceSectionState();
}

class _WarehousePerformanceSectionState extends State<WarehousePerformanceSection> {
  static const _collapsedCount = 4;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final ids = app.branch?.warehouses ?? app.company.warehouses;
    final rows = [
      for (final id in ids) warehouseStats.firstWhere((warehouse) => warehouse.id == id),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Warehouse performance', trailing: Txt('Today', size: 12, color: c.text2)),
        const SizedBox(height: 10),
        AtlasCard(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: DividedColumn(
              children: [
                for (final warehouse in _showAll ? rows : rows.take(_collapsedCount)) _WarehouseRow(warehouse),
                if (rows.length > _collapsedCount)
                  Tap(
                    onTap: () => setState(() => _showAll = !_showAll),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Txt(_showAll ? 'Show fewer' : 'Show all ${rows.length} locations',
                          size: 13, weight: semi, color: c.accentInk, align: TextAlign.center),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WarehouseRow extends StatelessWidget {
  const _WarehouseRow(this.warehouse);

  final WarehouseStats warehouse;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = capacityTone(warehouse.utilization);
    final site = Site.byId(warehouse.id);
    Widget name = Txt(warehouse.name, size: 13.5, weight: semi, maxLines: 1);
    if (site != null) name = TextHero(tag: 'warehouse-${site.id}', child: name);
    return Tap(
      onTap: () => site != null
          ? context.nav.openWarehouse(site)
          : context.readApp.showToast('${warehouse.name} overview · same layout as Dallas DC, next pass',
              icon: AppIcons.info, tone: Tone.accent),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconTile(warehouse.icon, size: 32, iconSize: 18, radius: 10, tone: Tone.neutral),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, Txt(warehouse.company, size: 11.5, color: c.text2)],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Txt('${warehouse.utilization}%',
                        size: 15, weight: semi, color: tone == Tone.accent ? c.text : c.inkOf(tone)),
                    Txt('capacity', size: 11, color: c.text2),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 9),
            ProgressLine(value: warehouse.utilization / 100, color: c.solid(tone)),
            const SizedBox(height: 9),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _stat(context, 'Accuracy', '${warehouse.accuracy.toStringAsFixed(1)}%'),
                _stat(context, 'Open picks', '${warehouse.openPicks}'),
                _stat(context, 'On-time', '${warehouse.onTime.toStringAsFixed(1)}%'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value) => Text.rich(
        TextSpan(
          text: '$label ',
          children: [TextSpan(text: value, style: TextStyle(color: context.colors.text, fontWeight: semi))],
        ),
        style: Txt.style(context, size: 11.5, color: context.colors.text2),
      );
}
