import 'package:flutter/material.dart';

import '../../../theme/atlas_theme.dart';
import '../../../utils/format.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';

/// Read-only copy of a till receipt. Refunds and voids stay on the till.
class ReceiptPage extends StatelessWidget {
  const ReceiptPage(this.api, this.user, this.id, {super.key});
  final ErpApi api;
  final Json user;
  final String id;

  Future<Json> read() async {
    final data = await api.receipt(id);
    if (data.object('sale')['id'] != id) throw invalidReply;
    for (final list in ['lines', 'tenders', 'returns']) {
      data.rows(list);
    }
    return data;
  }

  String money(Json row, String field) {
    final amount = num.tryParse(row.label(field));
    if (amount == null || !amount.isFinite) return '—';
    return formatMoney(
      amount,
      currency: user.object('tenant').label('currency'),
      cents: true,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sales receipt')),
    body: SafeArea(
      child: LoadPanel<Json>(
        load: read,
        render: (data, reload) => details(context, data),
      ),
    ),
  );

  Widget details(BuildContext context, Json data) {
    final sale = data.object('sale');
    final returns = data.rows('returns');
    final c = context.colors;
    final status = sale.label('status');
    bool nonZero(String field) => (num.tryParse(sale.label(field)) ?? 0) != 0;
    Widget pair(String title, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Txt(title, color: strong ? null : c.text2)),
          const SizedBox(width: 10),
          Txt(value, weight: strong ? bold : semi, size: strong ? 17 : 14),
        ],
      ),
    );
    Widget section(String title, List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Txt.eyebrow(title, color: c.text2),
          const SizedBox(height: 10),
          AtlasCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(children: rows),
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Expanded(child: Txt(sale.label('number'), size: 23, weight: bold)),
            StatusBadge(
              status,
              tone: status == 'COMPLETED'
                  ? Tone.ok
                  : status == 'VOIDED'
                  ? Tone.danger
                  : Tone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Txt(sale.label('customer_name', 'Walk-in customer'), weight: semi),
        const SizedBox(height: 6),
        Txt(
          '${sale.label("business_date")}  ·  ${sale.label("register_name")}  ·  ${sale.label("cashier")}',
          color: c.text2,
          size: 13,
        ),
        section('Items', [
          for (final line in data.rows('lines'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Txt(line.label('description'), weight: medium),
                        const SizedBox(height: 4),
                        Txt(
                          '${line.label("quantity")} ${line.label("unit", "")} × ${money(line, "unit_price")}',
                          size: 12.5,
                          color: c.text2,
                        ),
                        if ((num.tryParse(line.label('returned_quantity')) ??
                                0) >
                            0)
                          Txt(
                            '${line.label("returned_quantity")} returned',
                            size: 12.5,
                            color: c.warnInk,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Txt(money(line, 'gross_amount'), weight: semi),
                ],
              ),
            ),
        ]),
        section('Total', [
          if (nonZero('discount_total'))
            pair('Discount', money(sale, 'discount_total')),
          if (nonZero('tax_amount')) pair('Tax', money(sale, 'tax_amount')),
          pair('Total', money(sale, 'total_amount'), strong: true),
        ]),
        section('Paid with', [
          for (final tender in data.rows('tenders'))
            pair(tender.label('name'), money(tender, 'amount')),
          if (nonZero('change_amount'))
            pair('Change given', money(sale, 'change_amount')),
        ]),
        if (returns.isNotEmpty)
          section('Returns', [
            for (final item in returns)
              pair(item.label('number'), money(item, 'total_amount')),
          ]),
        if (status == 'VOIDED')
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Txt(
              'Voided by ${sale.label("voided_by_name")}',
              color: c.dangerInk,
            ),
          ),
      ],
    );
  }
}
