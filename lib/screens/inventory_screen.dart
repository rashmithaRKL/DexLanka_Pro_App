import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';
import 'scanner_screen.dart';
import 'shell.dart';

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  static const _filters = [
    (InventoryFilter.all, 'All'),
    (InventoryFilter.low, 'Low & out'),
    (InventoryFilter.expiring, 'Expiring'),
    (InventoryFilter.excess, 'Excess'),
    (InventoryFilter.serial, 'Serial'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final visible = app.visibleProducts;
    final value = visible.fold<double>(0, (sum, p) => sum + app.stockOf(p, app.site).onHand * p.cost);
    return TabScroll(
      storageKey: 'inventory',
      gap: 14,
      children: [
        TabTitle(
          'Inventory',
          'Atlas Wholesale · ${app.site.label}',
          trailing: Tap(
            label: 'Scan',
            onTap: () => context.nav.openScanner(mode: ScanMode.count),
            child: const IconTile(AppIcons.qrCodeScanner, size: 44, iconSize: 22, radius: 22),
          ),
        ),
        const _SearchField(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (final site in Site.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoicePill(
                    label: site.label,
                    icon: AppIcons.warehouse,
                    isSelected: app.site == site,
                    onTap: () => app.selectSite(site),
                  ),
                ),
              Container(width: 1, height: 22, margin: const EdgeInsets.only(left: 2, right: 8), color: c.line),
              for (final (filter, label) in _filters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoicePill(
                    label: label,
                    count: products.where((p) => app.matchesFilter(p, filter)).length,
                    isSelected: app.filter == filter,
                    onTap: () => app.setFilter(filter),
                  ),
                ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child:
                  Txt('${visible.length} ${visible.length == 1 ? 'product' : 'products'}', size: 12.5, color: c.text2),
            ),
            Txt('On-hand value ', size: 12.5, color: c.text2),
            Txt(formatCompactMoney(value), size: 12.5, weight: semi),
          ],
        ),
        if (visible.isEmpty)
          MessageCard(
            leading: const IconTile(AppIcons.searchOff, size: 52, iconSize: 26, radius: 26, tone: Tone.neutral),
            title: app.query.isEmpty ? 'No products in this filter' : 'No products match “${app.query}”',
            body: 'Try a SKU like ATL-ESP-1000, scan the barcode, or clear the filters.',
            action: AtlasButton('Clear search and filters',
                height: 42, expand: false, kind: ButtonKind.soft, onTap: app.clearInventoryFilters),
          )
        else ...[
          AtlasCard(child: DividedColumn(children: [for (final product in visible) _ProductRow(product)])),
          Row(
            children: [
              Container(width: 2, height: 10, color: c.text3),
              const SizedBox(width: 6),
              Expanded(
                child: Txt('Tick marks the reorder point · bars show on-hand vs. max', size: 11.5, color: c.text2),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField();

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final _controller = TextEditingController(text: context.readApp.query);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final query = context.app.query;
    if (query != _controller.text) _controller.text = query;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    return AtlasCard(
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        height: 46,
        child: Row(
          children: [
            Icon(AppIcons.search, size: 21, color: c.text3),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _controller,
                onChanged: app.setQuery,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                style: Txt.style(context, size: 15, color: c.text),
                decoration: InputDecoration.collapsed(
                  hintText: 'Search name, SKU or barcode',
                  hintStyle: Txt.style(context, size: 15, color: c.text3),
                ),
              ),
            ),
            if (app.query.isNotEmpty)
              Tap(
                label: 'Clear search',
                onTap: () => app.setQuery(''),
                child: SizedBox(width: 32, height: 46, child: Icon(AppIcons.cancel, size: 20, color: c.text3)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder thumbnail that grows into the photo on the product page.
class ProductImage extends StatelessWidget {
  const ProductImage(this.product, {super.key, required this.isLarge});

  final Product product;
  final bool isLarge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget image({required double radius, required double iconSize}) => ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stripes(
            first: c.subtle,
            second: c.bg,
            width: isLarge ? 8 : 6,
            child: Center(child: Icon(product.icon, size: iconSize, color: c.text2)),
          ),
        );
    return Hero(
      tag: 'product-${product.id}',
      flightShuttleBuilder: (_, animation, __, ___, ____) => AnimatedBuilder(
        animation: animation,
        builder: (_, __) => image(radius: 12 + 8 * animation.value, iconSize: 22 + 18 * animation.value),
      ),
      child: image(radius: isLarge ? 20 : 12, iconSize: isLarge ? 40 : 22),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final level = app.stockOf(product, app.site);
    final status = app.statusOf(product, app.site);
    return Tap(
      onTap: () => context.nav.openProduct(product.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            SizedBox.square(dimension: 48, child: ProductImage(product, isLarge: false)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Txt(product.name, weight: semi, maxLines: 1),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: product.sku,
                                    style: const TextStyle(
                                        fontFamily: 'JetBrainsMono', fontSize: 10.5, fontWeight: medium),
                                  ),
                                  TextSpan(text: ' · ${product.size}'),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Txt.style(context, size: 11.5, color: c.text2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusBadge(status.label, tone: status.tone),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: _StockBar(level: level, color: c.solid(status.tone))),
                      const SizedBox(width: 10),
                      Txt(formatNumber(level.available), size: 12, weight: semi),
                      Txt(' avail · ${formatNumber(level.onHand)} on hand', size: 12, color: c.text2),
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
}

class _StockBar extends StatelessWidget {
  const _StockBar({required this.level, required this.color});

  final StockLevel level;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 11,
        child: Stack(
          alignment: Alignment.center,
          children: [
            ProgressLine(value: level.onHand / level.max, height: 5, color: color),
            Align(
              alignment: Alignment(level.reorderPoint / level.max * 2 - 1, 0),
              child: Container(width: 2, height: 11, color: context.colors.text3),
            ),
          ],
        ),
      );
}
