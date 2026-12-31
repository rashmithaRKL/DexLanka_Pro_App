import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/receiving.dart';
import '../../theme/app_icons.dart';
import '../../theme/atlas_theme.dart';
import '../../widgets/basics.dart';

/// One purchase order line: collapsed summary, or open for counting.
class ReceiptLineCard extends StatelessWidget {
  const ReceiptLineCard(this.line, {super.key});

  final ReceivedLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final order = line.order;
    final isOpen = app.receiving!.openLineId == order.productId && !line.isVerified;
    final matches = line.difference == 0;
    return AtlasCard(
      radius: 16,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Tap(
              onTap: () => app.updateReceiving((r) {
                line.isVerified = false;
                r.openLineId = order.productId;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    Icon(
                      !line.isVerified
                          ? AppIcons.radioButtonUnchecked
                          : matches
                              ? AppIcons.checkCircle
                              : AppIcons.error,
                      size: 24,
                      fill: 1,
                      color: !line.isVerified ? c.lineStrong : (matches ? c.ok : c.warn),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(order.name, weight: semi, maxLines: 1),
                          const SizedBox(height: 2),
                          Txt(
                            !line.isVerified
                                ? 'Expected ${order.expected} · tap to verify'
                                : matches
                                    ? '${line.quantity} of ${order.expected} received'
                                    : '${line.quantity} of ${order.expected} · ${line.reason}',
                            size: 12,
                            color: c.text2,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Txt(order.sku, size: 10.5, mono: true, weight: medium, color: c.text3),
                  ],
                ),
              ),
            ),
            if (isOpen) _counter(context),
          ],
        ),
      ),
    );
  }

  Widget _counter(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final order = line.order;
    void setQuantity(int value) => app.updateReceiving((_) {
          line
            ..quantity = value
            ..reason = null;
        });
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Txt('${order.pack} · expected ${order.expected}', size: 12, color: c.text2),
          const SizedBox(height: 12),
          QuantityStepper(
            value: line.quantity,
            caption: 'received',
            onDecrease: () => setQuantity(math.max(0, line.quantity - order.step)),
            onIncrease: () => setQuantity(math.min(order.expected * 2, line.quantity + order.step)),
          ),
          if (line.difference != 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: c.warnTint, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconLine(
                    AppIcons.error,
                    '${line.difference < 0 ? 'Short' : 'Over'} by ${line.difference.abs()} — what happened?',
                    size: 13,
                    weight: semi,
                    color: c.warnInk,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final reason in line.reasonOptions)
                        ChoicePill(
                          label: reason,
                          isSelected: line.reason == reason,
                          onTap: () => app.updateReceiving((_) => line.reason = reason),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          AtlasButton(
            'Confirm line',
            kind: line.canConfirm ? ButtonKind.primary : ButtonKind.disabled,
            onTap: () {
              if (!line.canConfirm) {
                return app.showToast('Choose a reason for the difference first',
                    icon: AppIcons.error, tone: Tone.danger);
              }
              app.updateReceiving((r) {
                line.isVerified = true;
                final next = r.lines.where((other) => !other.isVerified).firstOrNull;
                r.openLineId = next?.order.productId;
              });
            },
          ),
        ],
      ),
    );
  }
}
