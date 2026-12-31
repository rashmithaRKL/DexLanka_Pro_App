import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/basics.dart';

class TransactionsSection extends StatefulWidget {
  const TransactionsSection({super.key});

  @override
  State<TransactionsSection> createState() => _TransactionsSectionState();
}

class _TransactionsSectionState extends State<TransactionsSection> {
  String? _openId;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('Recent transactions', trailing: Txt('Tap for journal', size: 12, color: context.colors.text2)),
          const SizedBox(height: 10),
          DexCard(
            child: DividedColumn(
              children: [
                for (final transaction in context.app.recentTransactions)
                  _TransactionRow(
                    transaction,
                    isOpen: transaction.id == _openId,
                    onTap: () => setState(() => _openId = _openId == transaction.id ? null : transaction.id),
                  ),
              ],
            ),
          ),
        ],
      );
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow(this.transaction, {required this.isOpen, required this.onTap});

  final LedgerTransaction transaction;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final amount = transaction.amount;
    final isIncome = (amount ?? 0) > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                IconTile(
                  transaction.icon,
                  tone: switch (transaction.flow) {
                    MoneyFlow.incoming => Tone.ok,
                    MoneyFlow.transfer => Tone.accent,
                    MoneyFlow.outgoing => Tone.neutral,
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Txt(transaction.party, size: 13.5, weight: semi, maxLines: 1),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: transaction.id,
                              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 10.5, fontWeight: medium),
                            ),
                            TextSpan(text: ' · ${transaction.what} · ${transaction.when}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.style(context, size: 11.5, color: c.text2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Txt(
                      amount == null
                          ? transaction.quantity!
                          : '${isIncome ? '+' : ''}${formatMoney(amount, currency: transaction.currency, cents: true)}',
                      size: 13.5,
                      weight: semi,
                      color: isIncome ? c.okInk : c.text,
                    ),
                    const SizedBox(height: 3),
                    StatusBadge(
                      transaction.status,
                      size: 10,
                      tone: switch (transaction.status) {
                        'Posted' => Tone.neutral,
                        'In transit' => Tone.accent,
                        _ => Tone.warn,
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: isOpen ? _journal(context) : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _journal(BuildContext context) {
    final c = context.colors;
    final hasJournal = transaction.journal.isNotEmpty;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Txt.eyebrow(
            hasJournal
                ? 'Journal · ${transaction.currency == 'MXN' ? 'MXN · DexLanka Pro Manufactura' : 'USD'}'
                : 'Accounting impact',
            size: 10,
            color: c.text2,
          ),
          const SizedBox(height: 6),
          for (final entry in transaction.journal)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: JournalLine(
                side: entry.side,
                account: entry.account,
                amount: formatNumber(entry.amount, decimals: 2),
              ),
            ),
          Txt(transaction.note ?? 'Balanced · posted by system rule', size: 11, height: 1.4, color: c.text2),
        ],
      ),
    );
  }
}
