import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

typedef _Line = ({String title, String value, String? note});

/// Read-only record of a sales order, manufacturing order, product or partner.
class DetailPage extends StatelessWidget {
  const DetailPage(this.api, this.user, this.view, this.id, {super.key});
  final ErpApi api;
  final Json user;
  final BusinessView view;
  final String id;

  String get header => switch (view) {
    BusinessView.sales || BusinessView.production => 'order',
    BusinessView.products => 'item',
    _ => 'partner',
  };

  Future<Json> read() async {
    final data = await api.detail(view, id);
    if (data.object(header)['id'] != id) throw invalidReply;
    return data;
  }

  /// Lists a role may not see are left out by the ERP.
  List<Json> rows(Json data, String name) =>
      data[name] == null ? const [] : data.rows(name);

  String money(Json row, String field) => moneyText(user, row, field);
  String amount(Json row, String field, [String unit = 'uom']) =>
      '${row.label(field)} ${row.label(unit, "")}'.trim();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Words(view.title)),
    body: SafeArea(
      child: LoadPanel<Json>(
        load: read,
        render: (data, reload) {
          try {
            return details(context, data);
          } on ErpError catch (e) {
            return RetryCard(message: e.message, retry: reload);
          }
        },
      ),
    ),
  );

  Widget details(BuildContext context, Json data) {
    final record = data.object(header);
    final c = context.colors;
    final status = record.label(
      'status',
      record['active'] == false ? 'INACTIVE' : 'ACTIVE',
    );
    Widget? section(String title, Iterable<_Line> lines) => lines.isEmpty
        ? null
        : InfoSection(title, [
            for (final line in lines) ...[
              InfoPair(line.title, line.value),
              if (line.note != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Txt(line.note!, size: 12.5, color: c.text2),
                ),
            ],
          ]);
    Widget? facts(String title, Map<String, String> values) => section(title, [
      for (final entry in values.entries)
        if (entry.value != '—' && entry.value.isNotEmpty)
          (title: entry.key, value: entry.value, note: null),
    ]);
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Expanded(
              child: Txt(
                record.label('number', record.label('name')),
                size: 22,
                weight: bold,
              ),
            ),
            const SizedBox(width: 10),
            StatusBadge(status.replaceAll('_', ' ')),
          ],
        ),
        ...switch (view) {
          BusinessView.sales => [
            facts('Order', {
              'Customer': record.label('customer'),
              'Phone': record.label('customer_phone'),
              'Due': record.label('due_date'),
              'Customer reference': record.label('customer_reference'),
              'Deliver to': record.label('shipping_address'),
              'Notes': record.label('notes'),
              'Total': money(record, 'total'),
            }),
            section('Items', [
              for (final line in rows(data, 'lines'))
                (
                  title: line.label('product'),
                  value: money(line, 'line_total'),
                  note:
                      '${amount(line, "quantity", "unit")} ordered, ${amount(line, "delivered")} delivered, ${amount(line, "outstanding")} to go',
                ),
            ]),
            section('Deliveries', [
              for (final row in rows(data, 'deliveries'))
                (
                  title: row.label('reference'),
                  value: amount(row, 'quantity'),
                  note:
                      '${row.label("product")} · ${clockText(row.label("created_at"))}',
                ),
            ]),
          ],
          BusinessView.production => [
            facts('Order', {
              'Product': record.label('product'),
              'Due': record.label('due_date'),
              'Priority': record.label('priority'),
              'Planned': amount(record, 'quantity'),
              'Good': amount(record, 'good_qty'),
              'Scrap': amount(record, 'scrap_qty'),
              'Estimated cost': money(record, 'estimated_cost'),
              'Material cost': money(record, 'material_cost'),
              'Conversion cost': money(record, 'conversion_cost'),
            }),
            section('Materials', [
              for (final row in rows(data, 'materials'))
                (
                  title: row.label('name'),
                  value: amount(row, 'required_qty'),
                  note: '${amount(row, "issued_qty")} issued',
                ),
            ]),
            section('History', [
              for (final row in rows(data, 'events').take(20))
                (
                  title: row.label('action').replaceAll('_', ' '),
                  value: clockText(row.label('created_at')),
                  note: '${row.label("actor")}: ${row.label("detail")}',
                ),
            ]),
          ],
          BusinessView.products => [
            facts('Product', {
              'SKU': record.label('sku'),
              'Type': record.label('type').replaceAll('_', ' '),
              'Category': record.label('category'),
              'Brand': record.label('brand'),
              'On hand': amount(record, 'on_hand'),
              'Reserved': amount(record, 'reserved'),
              'Available': amount(record, 'available'),
              'Reorder at': amount(record, 'reorder_point'),
              'Standard cost': money(record, 'standard_cost'),
              'Stock value': money(record, 'stock_value'),
              'Main supplier': record.label('primary_supplier'),
              'Lead time': record['lead_time_days'] == null
                  ? '—'
                  : '${record.label("lead_time_days")} days',
            }),
            if (data['stock'] is Json) ...[
              section('Warehouses', [
                for (final row in rows(data.object('stock'), 'warehouses'))
                  (
                    title: row.label('warehouse'),
                    value: '${row.label("available")} available',
                    note:
                        '${row.label("on_hand")} on hand, ${row.label("quarantine")} in quarantine',
                  ),
              ]),
              section('Lots', [
                for (final row in rows(data.object('stock'), 'lots').take(20))
                  (
                    title: row.label('number'),
                    value: row.label('status'),
                    note: row.label('warehouse'),
                  ),
              ]),
            ],
            section('Barcodes', [
              for (final row in rows(data, 'barcodes'))
                (
                  title: row.label('unit', record.label('uom')),
                  value: row.label('barcode', row.label('code')),
                  note: null,
                ),
            ]),
          ],
          _ => [
            facts('Contact', {
              'Phone': record.label('phone'),
              'Email': record.label('email'),
              'Billing address': record.label('billing_address'),
              'Delivery address': record.label('shipping_address'),
              'Payment terms': record['payment_days'] == null
                  ? '—'
                  : '${record.label("payment_days")} days',
              'Credit limit': money(record, 'credit_limit'),
              'Open balance': money(record, 'open_balance'),
            }),
            section('Recent orders', [
              for (final row in rows(data, 'documents'))
                (
                  title: row.label('number'),
                  value: money(row, 'total'),
                  note:
                      '${row.label("status").replaceAll("_", " ")} · due ${row.label("due_date")}',
                ),
            ]),
          ],
        }.nonNulls,
      ],
    );
  }
}
