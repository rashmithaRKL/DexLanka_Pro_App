import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../state/app_state.dart';
import '../state/transfer.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';
import '../widgets/page_frame.dart';
import 'inventory_screen.dart';
import 'shell.dart';

class ProductScreen extends StatefulWidget {
  const ProductScreen({super.key, required this.productId, required this.backLabel, this.initialTab = 0});

  final String productId, backLabel;

  /// 0 overview, 1 batches, 2 movements.
  final int initialTab;

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final product = productById(widget.productId);
    final site = app.site;
    final level = app.stockOf(product, site);
    final status = app.statusOf(product, site);
    final incoming = app.incomingFor(product, site);
    final isLow = level.available < level.reorderPoint;

    return PageFrame(
      title: product.name,
      subtitle: product.sku,
      backLabel: widget.backLabel,
      gap: 16,
      bottomPadding: bottomBarSpace(context),
      actions: [
        BarAction(AppIcons.qrCodeScanner, label: 'Scan', onTap: () => context.nav.openScanner()),
        BarAction(
          context.isIos ? AppIcons.moreHoriz : AppIcons.moreVert,
          label: 'More',
          onTap: () =>
              app.showToast('Edit, print label, archive — in the web ERP', icon: AppIcons.info, tone: Tone.accent),
        ),
      ],
      children: [
        SizedBox(
          height: 178,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ProductImage(product, isLarge: true),
              Positioned(
                left: 0,
                right: 0,
                bottom: 40,
                child: Txt('PRODUCT PHOTO',
                    size: 11, mono: true, weight: medium, tracking: 0.06, color: c.text2, align: TextAlign.center),
              ),
              Positioned(
                  left: 12,
                  top: 12,
                  child: StatusBadge('${status.label} · ${site.label}', tone: status.tone, size: 11)),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                text: '${product.name} ',
                children: [TextSpan(text: product.size, style: TextStyle(color: c.text2, fontWeight: medium))],
              ),
              style: Txt.style(context, size: 24, height: 1.17, weight: semi, tracking: -0.025),
            ),
            const SizedBox(height: 6),
            Txt('${product.sku} · ${product.barcode}', size: 12, mono: true, weight: medium, color: c.text2),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in [
                  product.category,
                  product.tracking == 'None' ? 'Not tracked' : product.tracking,
                  'Weighted average cost',
                ])
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: c.subtle, borderRadius: BorderRadius.circular(99)),
                    child: Txt(tag, size: 11.5, weight: semi, color: c.text2),
                  ),
              ],
            ),
          ],
        ),
        AtlasCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
          child: IntrinsicHeight(
            child: Row(
              children: [
                for (final (i, (label, value, color)) in [
                  ('On hand', level.onHand, c.text),
                  ('Reserved', level.reserved, c.text2),
                  ('Available', level.available, isLow ? c.dangerInk : c.okInk),
                  ('Incoming', incoming, incoming > 0 ? c.accentInk : c.text3),
                ].indexed) ...[
                  if (i > 0) Container(width: 1, color: c.line),
                  Expanded(
                    child: Column(
                      children: [
                        Txt(formatNumber(value), size: 19, weight: semi, tracking: -0.02, color: color),
                        const SizedBox(height: 3),
                        Txt(label, size: 11, color: c.text2, maxLines: 1),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (isLow) _LowStockCard(product: product, level: level, site: site),
        SlidingTabs(
          labels: ['Overview', product.isSerialTracked ? 'Serials' : 'Batches', 'Movements'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        Appear(
          key: ValueKey(_tab),
          rise: 0,
          child: switch (_tab) {
            0 => _Overview(product: product, level: level),
            1 => _Batches(product),
            _ => _Movements(product: product, site: site),
          },
        ),
      ],
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.product, required this.level, required this.site});

  final Product product;
  final StockLevel level;
  final Site site;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final daysLeft = (level.available / product.dailyDemand).floor();
    final runsOut = formatShortDate(DateTime(demoToday.year, demoToday.month, demoToday.day + daysLeft));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.dangerTint, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.warning, size: 22, color: c.dangerInk),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt(
                      level.available <= 0 ? 'Out of stock at ${site.label}' : 'Runs out $runsOut at ${site.label}',
                      weight: semi,
                      color: c.dangerInk,
                    ),
                    const SizedBox(height: 3),
                    Txt(
                      '${formatNumber(level.available)} available · forecast ${'${product.dailyDemand}'.replaceAll('.0', '')}/day · reorder point ${level.reorderPoint}',
                      size: 12.5,
                      height: 1.35,
                      color: c.text.withValues(alpha: 0.8),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AtlasButton(
                  'Request transfer',
                  icon: AppIcons.swapHoriz,
                  height: 42,
                  onTap: () {
                    const size = Transfer.caseSize;
                    final cases = math.max(1, ((level.reorderPoint - level.available) / size).ceil());
                    context.nav.openTransfer(
                      Transfer(from: site.other, to: site, items: [TransferItem(product, cases * size)]),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AtlasButton(
                  'Draft PO',
                  icon: AppIcons.addShoppingCart,
                  height: 42,
                  kind: ButtonKind.surface,
                  onTap: () => context.readApp.showToast(
                      'Draft PO-24140 · ${product.name} · sent to Maya Chen for approval',
                      icon: AppIcons.shoppingCart),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.product, required this.level});

  final Product product;
  final StockLevel level;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final highest = [for (final site in Site.values) app.stockOf(product, site).onHand].reduce(math.max);
    final bestWeek = math.max(1, product.weeklySales.reduce(math.max));
    final sold = product.weeklySales.fold(0, (a, b) => a + b);

    Widget price(String label, double value) {
      final margin = (value - product.cost) / value * 100;
      return Metric(label, formatMoney(value, cents: true),
          suffix: Txt('${margin.toStringAsFixed(1)}%', size: 13, weight: semi, color: c.okInk));
    }

    return Column(
      children: [
        AtlasCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                      child:
                          Metric('Stock value here', formatMoney(level.onHand * product.cost, cents: true), size: 17)),
                  const SizedBox(width: 16),
                  Expanded(child: Metric('Moving average cost', formatMoney(product.cost, cents: true), size: 17)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: price('Wholesale · margin', product.wholesalePrice)),
                  const SizedBox(width: 16),
                  Expanded(child: price('Retail · margin', product.retailPrice)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AtlasCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Txt('Stock by warehouse · Atlas Wholesale', weight: semi),
              for (final site in Site.values)
                Tap(
                  onTap: () => app.selectSite(site),
                  selected: site == app.site,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 92,
                          child: Txt(site.label, size: 13, weight: site == app.site ? bold : medium, maxLines: 1),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ProgressLine(
                            value: app.stockOf(product, site).onHand / math.max(1, highest),
                            height: 8,
                            color: site == app.site ? c.accent : c.lineStrong,
                          ),
                        ),
                        SizedBox(
                          width: 60,
                          child: Txt(formatNumber(app.stockOf(product, site).onHand),
                              size: 13, weight: semi, align: TextAlign.right),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10)),
                child: IconLine(
                  AppIcons.lock,
                  'Other companies hold ${product.otherCompanies}. Their stock isn’t transferable — it would be an intercompany sale.',
                  iconColor: c.text3,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AtlasCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(child: Txt('Weekly sales', weight: semi)),
                  Txt('${formatNumber(sold)} ${product.unit} · 8 weeks', size: 12, color: c.text2),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 64,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, units) in product.weeklySales.indexed) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: math.max(2, units / bestWeek * 64),
                          decoration: BoxDecoration(
                            color: i == product.weeklySales.length - 1 ? c.accent : c.lineStrong,
                            borderRadius:
                                const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Batches extends StatelessWidget {
  const _Batches(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = batches[product.id] ?? const <Batch>[];
    if (items.isEmpty) {
      final isTracked = product.tracking != 'None';
      return MessageCard(
        leading: Icon(AppIcons.labelOff, size: 28, color: c.text3),
        title: isTracked ? 'No batches on hand' : 'Not batch- or serial-tracked',
        body: isTracked
            ? 'Batches appear here after the next receipt.'
            : 'Stock is counted by quantity only. Tracking can be enabled per product in the web ERP.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Txt(
          product.isSerialTracked
              ? 'Each unit carries its own serial — specific identification'
              : 'FIFO — the oldest batch ships first',
          size: 12,
          color: c.text2,
        ),
        const SizedBox(height: 8),
        AtlasCard(
          radius: 16,
          child: DividedColumn(
            children: [
              for (final batch in items)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Txt(batch.id, size: 12.5, mono: true, weight: semi),
                            const SizedBox(height: 2),
                            Txt('${batch.origin} · ${batch.expiry}', size: 12, color: c.text2),
                            if (batch.expiring) ...[
                              const SizedBox(height: 5),
                              const StatusBadge('Expires in 9 days', tone: Tone.warn),
                            ],
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Txt(formatNumber(batch.quantity), weight: semi),
                          const SizedBox(height: 2),
                          Txt(batch.bin, size: 11, mono: true, weight: medium, color: c.text2),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Movements extends StatelessWidget {
  const _Movements({required this.product, required this.site});

  final Product product;
  final Site site;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AtlasCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DividedColumn(
            children: [
              for (final movement in context.app.movementsOf(product, site))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(top: 5, right: 14),
                        decoration: BoxDecoration(
                          color: movement.quantity > 0 ? c.ok : c.danger,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Txt(movement.title, size: 13.5, weight: semi),
                            const SizedBox(height: 2),
                            Txt(movement.detail, size: 12, color: c.text2),
                          ],
                        ),
                      ),
                      Txt(formatSigned(movement.quantity),
                          weight: semi, color: movement.quantity > 0 ? c.okInk : c.text),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Txt('Ledger is append-only — corrections appear as reversing entries.', size: 11.5, color: c.text2),
        ],
      ),
    );
  }
}
