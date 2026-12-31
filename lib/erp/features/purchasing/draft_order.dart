import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Turns one supplier group of the reorder suggestions into a draft order.
/// Pops the new order's id.
class DraftOrderPage extends StatefulWidget {
  const DraftOrderPage(this.api, this.user, this.group, this.asOf, {super.key});
  final ErpApi api;
  final Json user, group;
  final String asOf;
  @override
  State<DraftOrderPage> createState() => _DraftOrderPageState();
}

class _DraftOrderPageState extends State<DraftOrderPage> with Commands {
  late final lines = widget.group.rows('lines');
  late final amounts = [
    for (final line in lines)
      TextEditingController(text: line.label('suggested_purchase_quantity')),
  ];
  late final chosen = List.filled(lines.length, true);
  late DateTime due = latest();

  DateTime latest() {
    final now = colomboTime();
    final today = DateTime(now.year, now.month, now.day);
    return [
      today,
      for (final line in lines)
        ?DateTime.tryParse(line.label('expected_date', '')),
    ].reduce((a, b) => a.isAfter(b) ? a : b);
  }

  @override
  void dispose() {
    for (final amount in amounts) {
      amount.dispose();
    }
    super.dispose();
  }

  /// The suggestions stay as they were read; only the message changes.
  @override
  void reload() => setState(() {});

  Json? body() {
    // The same item can be short in several warehouses. An order has it once.
    final merged = <(String, String?), (num, Json)>{};
    for (final (i, line) in lines.indexed) {
      if (!chosen[i]) continue;
      final amount = quantity(amounts[i].text);
      if (amount == null || line['item_id'] is! String) return null;
      final id = (line.label('item_id'), line['purchase_unit'] as String?);
      final before = merged[id];
      merged[id] = (num.parse(amount) + (before?.$1 ?? 0), before?.$2 ?? line);
    }
    if (merged.isEmpty || merged.length > 100) return null;
    return {
      'supplierId': widget.group['supplier_id'],
      'dueDate': isoDay(due),
      'notes': 'From reorder suggestions ${widget.asOf}',
      'lines': [
        for (final MapEntry(:key, value: (total, line)) in merged.entries)
          {
            'itemId': key.$1,
            'quantity': num.parse(total.toStringAsFixed(6)),
            'unit': key.$2,
            'unitCost': line['po_unit_cost'] ?? 0,
            'expectedDate': line['expected_date'],
          },
      ],
    };
  }

  num get total => [
    for (final (i, line) in lines.indexed)
      if (chosen[i])
        (num.tryParse(amounts[i].text) ?? 0) *
            (num.tryParse('${line["po_unit_cost"]}') ?? 0),
  ].fold(0, (sum, value) => sum + value);

  Future<void> create() async {
    final order = body();
    if (order == null) {
      return setState(() => error = 'Enter a quantity for each chosen item.');
    }
    final result = await send(
      'draft',
      order,
      (key) => widget.api.draftOrder(order, key),
      null,
    );
    if (result != null && mounted) Navigator.pop(context, result['id']);
  }

  Future<void> pickDue() async {
    final now = colomboTime();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDate: due,
    );
    if (picked != null && mounted) setState(() => due = picked);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(title: const Words('New purchase order')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Txt(
              widget.group.label('supplier', 'No supplier set'),
              size: 22,
              weight: bold,
            ),
            if (widget.group['supplier_id'] == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Txt(
                  'You can save this draft now. Choose its supplier on the web before submitting it.',
                ),
              ),
            const SizedBox(height: 16),
            for (final (i, line) in lines.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DexCard(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 16),
                  child: Column(
                    children: [
                      CheckboxListTile(
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: Words(line.label('name')),
                        subtitle: Words(
                          '${line.label("available")} ${line.label("uom", "")} available, reorder at ${line.label("reorder_point")}',
                        ),
                        value: chosen[i],
                        onChanged: posting
                            ? null
                            : (value) => setState(() => chosen[i] = value!),
                      ),
                      if (chosen[i])
                        Row(
                          children: [
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: amounts[i],
                                enabled: !posting,
                                onChanged: (_) => setState(() {}),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: tr('Quantity'),
                                  suffixText: line.label('purchase_unit', ''),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Txt(
                              '× ${moneyText(widget.user, line, "po_unit_cost")}',
                              weight: semi,
                            ),
                          ],
                        ),
                      if (line.label('link_warning', '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8, left: 12),
                          child: Txt(
                            line.label('link_warning'),
                            color: context.colors.warnInk,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: posting ? null : pickDue,
              icon: const Icon(Icons.date_range),
              label: Words('Due ${isoDay(due)}'),
            ),
            const SizedBox(height: 12),
            InfoPair(
              'Estimated total',
              moneyText(widget.user, {'total': total}, 'total'),
              strong: true,
            ),
            errorLine,
            const SizedBox(height: 8),
            FilledButton(
              onPressed: posting || !chosen.contains(true) ? null : create,
              child: Words(posting ? 'Submitting…' : 'Create draft order'),
            ),
          ],
        ),
      ),
    ),
  );
}
