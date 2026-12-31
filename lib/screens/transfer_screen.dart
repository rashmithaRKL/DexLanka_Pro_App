import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../navigation/app_navigator.dart';
import '../sheets/location_sheet.dart';
import '../state/app_state.dart';
import '../state/transfer.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import '../widgets/page_frame.dart';

/// New transfer form, then tracking for TR-1186.
class TransferScreen extends StatelessWidget {
  const TransferScreen({super.key, required this.backLabel});

  final String backLabel;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final transfer = app.transfer!;
    final isTracking = transfer.stage == TransferStage.tracking;
    return PageFrame(
      title: isTracking ? 'TR-1186' : 'New transfer',
      subtitle: 'DexLanka Pro Wholesale LLC',
      backLabel: backLabel,
      bottomBar: switch (transfer.stage) {
        TransferStage.form => DexButton(
            'Request transfer',
            height: 52,
            kind: app.canSubmitTransfer ? ButtonKind.primary : ButtonKind.disabled,
            onTap: app.submitTransfer,
          ),
        TransferStage.tracking when !transfer.isClosed => DexButton(
            '${transfer.nextActionLabel} · simulate warehouse',
            icon: AppIcons.playArrow,
            height: 52,
            onTap: app.advanceTransfer,
          ),
        _ => null,
      },
      children: switch (transfer.stage) {
        TransferStage.form => _form(context, transfer),
        TransferStage.sending => [
            MessageCard(
              leading: Spinner(size: 36, color: context.colors.accentInk),
              title: 'Checking availability…',
              body: 'Reserving stock at the source and applying the approval policy.',
            ),
          ],
        TransferStage.tracking => [
            _TrackingHero(transfer),
            _Timeline(transfer),
            if (transfer.hasVariance) _Variance(transfer),
            if (transfer.isClosed)
              Row(
                children: [
                  Expanded(
                    child: DexButton(
                      'View stock',
                      kind: ButtonKind.outline,
                      onTap: () =>
                          context.nav.openProduct(transfer.items.first.product.id, site: transfer.to, initialTab: 2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child:
                        DexButton('Done', kind: ButtonKind.ok, onTap: () => context.nav.goToTab(AppTab.operations)),
                  ),
                ],
              ),
          ],
      },
    );
  }

  List<Widget> _form(BuildContext context, Transfer transfer) {
    final c = context.colors;
    final app = context.app;
    final needsApproval = transfer.value > 5000;
    return [
      if (transfer.isDraftedByAi)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: c.aiTint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.ai),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.autoAwesome, size: 19, fill: 1, color: c.aiInk),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  const TextSpan(
                    text: 'Drafted by DexLanka Pro from the stockout forecast. ',
                    children: [
                      TextSpan(text: 'Nothing moves until you submit.', style: TextStyle(fontWeight: semi)),
                    ],
                  ),
                  style: Txt.style(context, size: 12.5, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      _Route(transfer),
      const IconLine(AppIcons.verified, 'Same legal entity · DexLanka Pro Wholesale LLC · internal transfer'),
      SectionHeader(
        'Items',
        trailing: LinkText('+ Add item', onTap: () {
          final decaf = productById('dec');
          if (transfer.itemFor(decaf.id) != null) {
            return app.showToast('Decaf Swiss Water is already on this transfer',
                icon: AppIcons.info, tone: Tone.accent);
          }
          app.updateTransfer((t) => t.items.add(TransferItem(decaf, 48)));
        }),
      ),
      if (transfer.items.isEmpty)
        const MessageCard(
          leading: SizedBox.shrink(),
          title: 'No items yet',
          body: 'Add at least one product to transfer.',
        ),
      for (final item in transfer.items) _ItemCard(item, key: ValueKey(item.product.id)),
      DexCard(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(child: Metric('Units', formatNumber(transfer.units))),
            Expanded(child: Metric('Value at cost', formatMoney(transfer.value, cents: true))),
            const SizedBox(width: 8),
            Expanded(child: Metric('Load', '${formatNumber(transfer.weightKg)} kg')),
          ],
        ),
      ),
      IconLine(
        needsApproval ? AppIcons.rule : AppIcons.checkCircle,
        needsApproval
            ? r'Over $5,000 needs approval. You approve this route, so it’s auto-approved and logged.'
            : r'Under $5,000 — no approval needed.',
        size: 12.5,
        iconColor: needsApproval ? c.warnInk : c.okInk,
      ),
    ];
  }
}

class _Route extends StatelessWidget {
  const _Route(this.transfer);

  final Transfer transfer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget row(String label, String value, IconData icon, Tone tone, {required bool isDestination}) => Tap(
          onTap: () => showLocationSheet(context, isDestination: isDestination),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                IconTile(icon, size: 34, iconSize: 18, radius: 10, tone: tone),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Txt(label, size: 11, color: c.text2), Txt(value, size: 15, weight: semi)],
                  ),
                ),
                Icon(AppIcons.expandMore, size: 20, color: c.text3),
              ],
            ),
          ),
        );
    return DexCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          DividedColumn(
            children: [
              row('From', transfer.from.label, AppIcons.northEast, Tone.neutral, isDestination: false),
              row('To', transfer.to.label, AppIcons.southWest, Tone.accent, isDestination: true),
            ],
          ),
          Positioned(
            right: 32,
            child: Tap(
              label: 'Swap warehouses',
              onTap: () => context.readApp.updateTransfer((t) {
                final from = t.from;
                t
                  ..from = t.to
                  ..to = from;
              }),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.line),
                  boxShadow: c.floatShadow,
                ),
                child: Icon(AppIcons.swapVert, size: 20, color: c.accentInk),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(this.item, {super.key});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final from = app.transfer!.from;
    final level = app.stockOf(item.product, from);
    final left = level.available - item.quantity;
    final error = app.transferError(item);
    final (icon, message, tone) = error != null
        ? (AppIcons.error, error, Tone.danger)
        : left < level.reorderPoint
            ? (AppIcons.warning, '${from.label} drops below its reorder point (${level.reorderPoint})', Tone.warn)
            : (AppIcons.checkCircle, '${from.label} keeps ${formatNumber(left)} available', Tone.ok);
    void change(int delta) => app.updateTransfer((_) => item.quantity = math.max(0, item.quantity + delta));
    return DexCard(
      radius: 16,
      outline: error == null ? null : c.danger,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt('${item.product.name} · ${item.product.size}', weight: semi),
                    const SizedBox(height: 2),
                    Txt('${formatNumber(level.available)} available at source · cases of ${Transfer.caseSize}',
                        size: 12, color: c.text2),
                  ],
                ),
              ),
              Tap(
                label: 'Remove ${item.product.name}',
                onTap: () => app.updateTransfer((t) => t.items.remove(item)),
                child: SizedBox(width: 32, height: 32, child: Icon(AppIcons.close, size: 20, color: c.text3)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          QuantityStepper(
            value: item.quantity,
            unit: item.product.unit,
            height: 50,
            onDecrease: () => change(-Transfer.caseSize),
            onIncrease: () => change(Transfer.caseSize),
          ),
          const SizedBox(height: 10),
          IconLine(icon, message, size: 12.5, weight: semi, color: c.inkOf(tone)),
        ],
      ),
    );
  }
}

class _TrackingHero extends StatelessWidget {
  const _TrackingHero(this.transfer);

  final Transfer transfer;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.colors.hero, borderRadius: BorderRadius.circular(20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt.eyebrow('Transfer · TR-1186', weight: semi, color: const Color(0xFFA9B4C9)),
            const SizedBox(height: 6),
            Txt('${transfer.from.label} → ${transfer.to.label}',
                size: 20, weight: semi, tracking: -0.02, color: Colors.white),
            const SizedBox(height: 6),
            Txt(
              '${formatNumber(transfer.units)} units · ${formatMoney(transfer.value, cents: true)} · ${formatNumber(transfer.weightKg)} kg',
              size: 12.5,
              color: const Color(0xFFA9B4C9),
            ),
          ],
        ),
      );
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.transfer);

  final Transfer transfer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final steps = transfer.steps;
    return DexCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        children: [
          for (final (i, step) in steps.indexed)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: i <= transfer.step
                              ? c.ok
                              : i == transfer.step + 1
                                  ? c.accent
                                  : c.lineStrong,
                          shape: BoxShape.circle,
                        ),
                        child: i <= transfer.step ? const Icon(AppIcons.check, size: 15, color: Colors.white) : null,
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            color: i < transfer.step ? c.ok : c.line,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(step.title, weight: semi, color: i <= transfer.step ? c.text : c.text2),
                          const SizedBox(height: 2),
                          Txt(i <= transfer.step ? step.detail : 'Waiting', size: 12, color: c.text2),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Variance extends StatelessWidget {
  const _Variance(this.transfer);

  final Transfer transfer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final amount = formatMoney(transfer.varianceValue, cents: true);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.warnTint, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconLine(AppIcons.rule, 'Received ${transfer.espressoReceipt}', size: 13.5, weight: semi, color: c.warnInk),
          const SizedBox(height: 8),
          JournalLine(side: 'Dr', account: 'Inventory shrinkage · in transit', amount: amount),
          const SizedBox(height: 6),
          JournalLine(side: 'Cr', account: 'Inventory in transit', amount: amount),
        ],
      ),
    );
  }
}
