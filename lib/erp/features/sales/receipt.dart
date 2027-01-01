import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../printing/print_receipt.dart';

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

  String money(Json row, String field) => moneyText(user, row, field);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Sales receipt')),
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
        InfoSection('Items', [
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
        InfoSection('Total', [
          if (nonZero('discount_total'))
            InfoPair('Discount', money(sale, 'discount_total')),
          if (nonZero('tax_amount')) InfoPair('Tax', money(sale, 'tax_amount')),
          InfoPair('Total', money(sale, 'total_amount'), strong: true),
        ]),
        InfoSection('Paid with', [
          for (final tender in data.rows('tenders'))
            InfoPair(tender.label('name'), money(tender, 'amount')),
          if (nonZero('change_amount'))
            InfoPair('Change given', money(sale, 'change_amount')),
        ]),
        if (returns.isNotEmpty)
          InfoSection('Returns', [
            for (final item in returns)
              InfoPair(item.label('number'), money(item, 'total_amount')),
          ]),
        if (status == 'VOIDED')
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Txt(
              'Voided by ${sale.label("voided_by_name")}',
              color: c.dangerInk,
            ),
          ),
        if (Access(user).canReprint) PrintReceiptButton(api, user, sale),
      ],
    );
  }
}
