import 'package:flutter/material.dart';

import '../data/models.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/basics.dart';

/// Choose the source or destination warehouse of the current transfer.
void showLocationSheet(BuildContext context, {required bool isDestination}) =>
    showAppSheet<void>(context, builder: (_) => _LocationSheet(isDestination: isDestination));

class _LocationSheet extends StatelessWidget {
  const _LocationSheet({required this.isDestination});

  final bool isDestination;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final transfer = app.transfer!;
    final current = isDestination ? transfer.to : transfer.from;

    Widget row(String name, String detail, {required VoidCallback onTap, Widget? trailing}) => Tap(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Icon(AppIcons.warehouse, size: 20, color: c.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Txt(name, weight: semi), Txt(detail, size: 12, color: c.text2)],
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
        );

    return SheetBody(
      children: [
        Txt(isDestination ? 'Send to' : 'Send from', size: 18, weight: semi),
        const SizedBox(height: 4),
        DividedColumn(
          children: [
            for (final site in Site.values)
              row(
                site.label,
                'DexLanka Pro Wholesale',
                trailing: site == current ? Icon(AppIcons.check, size: 22, color: c.accentInk) : null,
                onTap: () {
                  // There are two warehouses, so the other side is always the opposite one.
                  app.updateTransfer((t) {
                    t
                      ..from = isDestination ? site.other : site
                      ..to = isDestination ? site : site.other;
                  });
                  Navigator.of(context).pop();
                },
              ),
            row(
              'Uptown store',
              'DexLanka Pro Retail · different company',
              trailing: const StatusBadge('Intercompany', tone: Tone.warn),
              onTap: () => app.showToast(
                'Uptown belongs to DexLanka Pro Retail — that’s an intercompany sale, not a transfer',
                icon: AppIcons.info,
                tone: Tone.warn,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
