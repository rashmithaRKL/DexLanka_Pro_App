import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../utils/format.dart';
import '../widgets/basics.dart';
import 'shell.dart';

typedef _BranchResult = ({String name, String company, double revenue, double change, double margin});

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  bool _showMargin = false;

  static const List<_BranchResult> _branches = [
    (name: 'Dallas DC', company: 'Wholesale', revenue: 1124800, change: 9.8, margin: 21.4),
    (name: 'Houston DC', company: 'Wholesale', revenue: 678800, change: 3.0, margin: 22.9),
    (name: 'South Congress', company: 'Retail', revenue: 412000, change: 12.3, margin: 45.1),
    (name: 'Domain', company: 'Retail', revenue: 298000, change: 15.1, margin: 44.6),
    (name: 'Uptown', company: 'Retail', revenue: 187200, change: -14.2, margin: 40.2),
    (name: 'Monterrey plant', company: 'External', revenue: 141000, change: 4.4, margin: 23.3),
  ];

  static const _reports = [
    ('Profit & loss', 'Posted to Nov 15', AppIcons.receiptLong),
    ('Balance sheet', 'As of Oct 31 · closed', AppIcons.accountBalance),
    ('Inventory valuation', 'Weighted avg + FIFO', AppIcons.inventory2),
    ('Stock aging', '118 SKUs over 90 days', AppIcons.hourglassBottom),
    ('Sales by customer', 'Top 20 accounts', AppIcons.groups),
  ];

  double _valueOf(_BranchResult branch) => _showMargin ? branch.margin : branch.revenue;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final highest = _branches.map(_valueOf).reduce(math.max);
    return TabScroll(
      storageKey: 'insights',
      gap: 16,
      children: [
        const TabTitle('Insights', 'Branch comparison · Nov 1 – 15 · USD'),
        AtlasCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SlidingTabs(
                labels: const ['Revenue', 'Gross margin'],
                index: _showMargin ? 1 : 0,
                onChanged: (i) => setState(() => _showMargin = i == 1),
              ),
              for (final branch in _branches)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                text: branch.name,
                                children: [
                                  TextSpan(
                                    text: ' · ${branch.company}',
                                    style: TextStyle(color: c.text2, fontWeight: medium),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Txt.style(context, size: 13, weight: semi),
                            ),
                          ),
                          Txt(
                            _showMargin ? '${branch.margin.toStringAsFixed(1)}%' : formatCompactMoney(branch.revenue),
                            size: 13,
                            weight: semi,
                          ),
                          // The change is for revenue, so it is hidden in the margin view.
                          if (!_showMargin) ...[
                            const SizedBox(width: 5),
                            Txt(formatPercentChange(branch.change),
                                size: 12, weight: semi, color: branch.change >= 0 ? c.okInk : c.dangerInk),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      ProgressLine(
                        value: _valueOf(branch) / highest,
                        height: 8,
                        color: branch.change < 0 && !_showMargin ? c.danger : c.accent,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SectionHeader('Reports'),
        AtlasCard(
          child: DividedColumn(
            children: [
              for (final (title, detail, icon) in _reports)
                Tap(
                  onTap: () => context.readApp.showToast('$title opens in the web ERP · next pass',
                      icon: AppIcons.openInNew, tone: Tone.accent),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: c.accentInk),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Txt(title, size: 13.5, weight: semi),
                              Txt(detail, size: 12, color: c.text2),
                            ],
                          ),
                        ),
                        Icon(AppIcons.chevronRight, size: 18, color: c.text3),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
