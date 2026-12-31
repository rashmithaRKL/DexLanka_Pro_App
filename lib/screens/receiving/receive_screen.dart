import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../navigation/app_navigator.dart';
import '../../state/app_state.dart';
import '../../state/receiving.dart';
import '../../theme/app_icons.dart';
import '../../theme/atlas_theme.dart';
import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../widgets/effects.dart';
import '../../widgets/page_frame.dart';
import 'receipt_line_card.dart';

/// Receive PO-24118: verify lines, post (online or offline), then put away.
class ReceiveScreen extends StatelessWidget {
  const ReceiveScreen({super.key, required this.backLabel});

  final String backLabel;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final receiving = app.receiving!;
    final isVerifying = receiving.stage == ReceivingStage.verify;
    return PageFrame(
      title: 'Receive PO-24118',
      subtitle: 'Kettleworks Ltd. · Dock 2',
      backLabel: backLabel,
      bottomBar: !isVerifying
          ? null
          : AtlasButton(
              '${receiving.isOffline ? 'Save on this device' : 'Post receipt'} · ${receiving.verifiedCount}/${receiving.lines.length}',
              height: 52,
              kind: receiving.allVerified ? ButtonKind.primary : ButtonKind.disabled,
              onTap: app.postReceipt,
            ),
      children: [
        // Once a receipt is saved locally, it reconnects through "Reconnect and sync".
        _ConnectionBanner(receiving, canToggle: isVerifying),
        switch (receiving.stage) {
          ReceivingStage.verify => _VerifyLines(receiving),
          ReceivingStage.posting => MessageCard(
              leading: Spinner(size: 36, color: context.colors.accentInk),
              title: 'Posting receipt…',
              body: 'Updating stock, matching PO-24118 and writing the journal in one transaction.',
            ),
          ReceivingStage.done => _Receipt(receiving),
          ReceivingStage.putAway => _PutAway(receiving),
        },
      ],
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner(this.receiving, {required this.canToggle});

  final Receiving receiving;
  final bool canToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isOffline = receiving.isOffline;
    return Tap(
      onTap: canToggle ? () => context.readApp.updateReceiving((r) => r.isOffline = !r.isOffline) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: isOffline ? c.warnTint : c.surface,
          borderRadius: BorderRadius.circular(12),
          boxShadow: isOffline ? null : c.cardShadow,
        ),
        child: Row(
          children: [
            if (isOffline)
              Icon(AppIcons.cloudOff, size: 18, color: c.warnInk)
            else
              Container(width: 8, height: 8, decoration: BoxDecoration(color: c.ok, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
              child: Txt(
                isOffline
                    ? 'Offline · saved on this device until you reconnect'
                    : 'Online · changes post to the server immediately',
                size: 12.5,
                weight: medium,
                color: isOffline ? c.warnInk : c.text,
              ),
            ),
            if (canToggle) ...[
              const SizedBox(width: 10),
              Txt(isOffline ? 'Reconnect' : 'Go offline', size: 12, weight: semi, color: c.accentInk),
            ],
          ],
        ),
      ),
    );
  }
}

class _VerifyLines extends StatelessWidget {
  const _VerifyLines(this.receiving);

  final Receiving receiving;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Txt('${receiving.verifiedCount} of ${receiving.lines.length} lines verified', weight: semi),
            ),
            Txt('Expected Nov 16 · on time', size: 12, color: c.text2),
          ],
        ),
        const SizedBox(height: 8),
        ProgressLine(value: receiving.verifiedCount / receiving.lines.length, color: c.ok),
        for (final line in receiving.lines) ...[const SizedBox(height: 14), ReceiptLineCard(line)],
      ],
    );
  }
}

class _Receipt extends StatelessWidget {
  const _Receipt(this.receiving);

  final Receiving receiving;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final isSynced = receiving.sync == SyncStatus.synced;
    final value = formatMoney(receiving.value, cents: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MessageCard(
          leading: IconTile(
            isSynced ? AppIcons.taskAlt : AppIcons.smartphone,
            size: 56,
            iconSize: 28,
            radius: 28,
            tone: isSynced ? Tone.ok : Tone.warn,
          ),
          title: isSynced ? 'Receipt posted' : 'Saved on this device',
          body: isSynced ? 'GRN-77131 · PO-24118 · Kettleworks Ltd.' : 'Local draft L-0042 · not on the server yet',
          action: switch (receiving.sync) {
            SyncStatus.syncing => const StatusPill('Syncing · server validating quantities',
                icon: AppIcons.syncArrows, tone: Tone.accent, isSpinning: true),
            SyncStatus.synced =>
              const StatusPill('Synced · confirmed by server', icon: AppIcons.cloudDone, tone: Tone.ok),
            _ => Column(
                children: [
                  const StatusPill('Pending sync · stock not updated yet', icon: AppIcons.schedule, tone: Tone.warn),
                  const SizedBox(height: 10),
                  AtlasButton('Reconnect and sync',
                      icon: AppIcons.syncArrows, height: 44, expand: false, onTap: app.syncReceipt),
                ],
              ),
          },
        ),
        const SizedBox(height: 12),
        AtlasCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pair(context, 'Units received', formatNumber(receiving.units)),
              const SizedBox(height: 10),
              _pair(context, 'Inventory value', value),
              const SizedBox(height: 10),
              if (receiving.discrepancies.isEmpty)
                _pair(context, 'Discrepancies', 'None', color: c.okInk)
              else
                for (final line in receiving.discrepancies)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: c.warnTint, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        Expanded(child: Txt(line.order.name, size: 12.5, weight: semi, maxLines: 1)),
                        const SizedBox(width: 10),
                        Txt('${formatSigned(line.difference)} · ${line.reason ?? ''}',
                            size: 12.5, weight: semi, color: c.warnInk),
                      ],
                    ),
                  ),
              const SizedBox(height: 10),
              Container(height: 1, color: c.line),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Txt.eyebrow('Journal · Atlas Wholesale', size: 10.5, color: c.text2)),
                  StatusBadge(isSynced ? 'Posted' : 'Posts after sync', tone: isSynced ? Tone.ok : Tone.warn),
                ],
              ),
              const SizedBox(height: 8),
              JournalLine(side: 'Dr', account: 'Inventory · finished goods', amount: value),
              const SizedBox(height: 6),
              JournalLine(side: 'Cr', account: 'Goods received not invoiced', amount: value),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AtlasButton(
          'Start put-away · ${receiving.lines.length} lines',
          icon: AppIcons.shelves,
          height: 52,
          onTap: () => app.updateReceiving((r) => r.stage = ReceivingStage.putAway),
        ),
      ],
    );
  }

  Widget _pair(BuildContext context, String label, String value, {Color? color}) => Row(
        children: [
          Expanded(child: Txt(label, size: 13, color: context.colors.text2)),
          Txt(value, weight: semi, color: color),
        ],
      );
}

class _PutAway extends StatelessWidget {
  const _PutAway(this.receiving);

  final Receiving receiving;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Put away',
          trailing: Txt('${receiving.storedLineIds.length} of ${receiving.lines.length} · suggested bins',
              size: 12.5, color: c.text2),
        ),
        const SizedBox(height: 12),
        AtlasCard(
          child: DividedColumn(
            children: [
              for (final line in receiving.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Txt(line.order.name, size: 13.5, weight: semi),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Txt('${line.quantity} units → ', size: 12, color: c.text2),
                                Txt(line.order.bin, size: 12, mono: true, weight: semi),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (receiving.storedLineIds.contains(line.order.productId))
                        Row(
                          children: [
                            Icon(AppIcons.checkCircle, size: 20, fill: 1, color: c.okInk),
                            const SizedBox(width: 4),
                            Txt('Stored', size: 12.5, weight: semi, color: c.okInk),
                          ],
                        )
                      else
                        AtlasButton(
                          'Scan bin',
                          icon: AppIcons.qrCodeScanner,
                          height: 40,
                          expand: false,
                          kind: ButtonKind.soft,
                          onTap: () => app.updateReceiving((r) => r.storedLineIds.add(line.order.productId)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (receiving.allStored) ...[
          const SizedBox(height: 12),
          Appear(
            child: AtlasButton(
              receiving.sync == SyncStatus.local ? 'Sync and finish · back to Dallas DC' : 'Finish · back to Dallas DC',
              icon: AppIcons.doneAll,
              height: 52,
              kind: ButtonKind.ok,
              onTap: () {
                if (receiving.sync == SyncStatus.local) {
                  app.syncReceipt();
                } else {
                  app.showToast('Put-away complete · stock is available to sell', icon: AppIcons.inventory2);
                }
                context.nav.openWarehouse(Site.dallas);
              },
            ),
          ),
        ],
      ],
    );
  }
}
