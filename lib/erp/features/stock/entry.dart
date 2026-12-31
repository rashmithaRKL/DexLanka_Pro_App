import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../../core/device.dart';
import 'scanner.dart';

bool validExpiry(String value) {
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.toIso8601String().split('T').first == value;
}

/// Capture in the base unit. The ERP alone converts and posts the stock value.
class StockEntry extends StatefulWidget {
  const StockEntry(this.store, this.detail, {super.key, required this.count});
  final WorkStore store;
  final Json detail;
  final bool count;
  @override
  State<StockEntry> createState() => _StockEntryState();
}

class _StockEntryState extends State<StockEntry> {
  final note = TextEditingController();
  final quantities = <String, TextEditingController>{};
  final lots = <String, String>{}, expiry = <String, String>{};
  String? warehouse, error;
  final keys = CommandKeys();
  bool busy = false;
  late final count = widget.count;
  late final header = widget.detail.object(count ? 'count' : 'order');
  late final lines = widget.detail
      .rows('lines')
      .where((line) => count || line.number('outstanding') > 0)
      .toList();
  late final destinations = <String, String>{
    if (!count)
      for (final w in widget.detail.rows('warehouses'))
        w['id']: w.label('name'),
  };
  @override
  void dispose() {
    note.dispose();
    for (final controller in quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController field(Json row) =>
      quantities.putIfAbsent(row['id'], TextEditingController.new);
  Future<void> scan() async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => BarcodePage(widget.store.api)),
    );
    if (!mounted || result == null) return;
    final matches = lines
        .where((l) => l['item_id'] == result.object('item')['id'])
        .toList();
    if (matches.length != 1) {
      notifyUser(
        context,
        matches.isEmpty
            ? 'This item is not outstanding on the order.'
            : 'Multiple matching lines. Enter the quantity on the correct line.',
      );
      return;
    }
    final row = matches.single;
    final target = field(row);
    if (target.text.trim().isNotEmpty &&
        quantity(target.text, zero: true) == null) {
      notifyUser(context, 'Correct the existing quantity before scanning.');
      return;
    }
    final current = num.tryParse(target.text) ?? 0;
    final total = current + result.number('baseQuantity');
    if (total > row.number('outstanding') + 0.0000001) {
      notifyUser(context, 'Scanned quantity exceeds the outstanding quantity.');
      return;
    }
    target.text = total.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
    notifyUser(
      context,
      '${row.label("sku")}  ·  ${target.text} ${row.label("uom")}',
    );
  }

  Future<void> prepare() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.store.prepare(count, widget.detail);
      if (mounted) {
        notifyUser(
          context,
          'Blank form saved. Reopen it in Stock operations while signed in.',
        );
      }
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(bool now) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!count && (warehouse == null || note.text.trim().isEmpty)) {
        throw const ErpError(
          'Choose a receiving warehouse and enter a delivery note.',
        );
      }
      final list = <Json>[];
      final details = <String>[
        if (!count)
          '${destinations[warehouse]}  ·  ${note.text.trim()}'
        else
          header.label('warehouse'),
      ];
      for (final row in lines) {
        final id = row['id'];
        final raw = quantities[id]?.text.trim() ?? '';
        if (raw.isEmpty) continue;
        final q = quantity(raw, zero: count);
        if (q == null || (!count && num.parse(q) > row.number('outstanding'))) {
          throw ErpError('Check the quantity for ${row.label("sku")}.');
        }
        final date = expiry[id]?.trim() ?? '';
        final lot = lots[id]?.trim() ?? '';
        if (date.isNotEmpty && !validExpiry(date)) {
          throw const ErpError('Enter a valid date in YYYY-MM-DD format.');
        }
        if (count && row['entry_version'] == null) {
          throw const ErpError('Reload the count to get its latest version.');
        }
        list.add({
          'lineId': id,
          if (count) ...{
            'countedQty': q,
            'expectedVersion': row['entry_version'],
          } else ...{
            'quantity': q,
            'unit': row['uom'],
            if (lot.isNotEmpty) 'supplierLot': lot,
            if (date.isNotEmpty) 'expiryDate': date,
          },
        });
        details.add(
          [
            '${row.label("sku")} · ${row.label("item")} · $q ${row.label("uom")}',
            if (count) row.label('lot'),
            if (lot.isNotEmpty) lot,
            if (date.isNotEmpty) date,
          ].join(' · '),
        );
      }
      if (list.isEmpty || list.length > (count ? 500 : 100)) {
        throw ErpError('Enter quantities on 1 to ${count ? 500 : 100} lines.');
      }
      final Json body = count
          ? {'entries': list}
          : {
              'warehouseId': warehouse,
              'deliveryNote': note.text.trim(),
              'lines': list,
            };
      final title = header.label('number');
      final type = count ? 'count' : 'receipt';
      final company = widget.store.user.object('company').label('name');
      if (!await confirm(
        context,
        now ? 'Send $title?' : 'Save $title on this device?',
        [
          company,
          ...details,
          if (!count && now) 'The ERP will receive these goods for inspection.',
        ].join('\n'),
        now ? 'Send' : 'Save',
      )) {
        return;
      }
      if (!mounted) return;
      final job = await widget.store.save(
        type,
        header['id'],
        title,
        keys.forBody(type, body),
        body,
        details,
      );
      var message = 'Saved on this device. Open Stock operations to sync.';
      if (now) {
        try {
          message = await widget.store.send(job);
        } on ErpError catch (e) {
          message =
              'Saved locally. ${e.message} Check Saved work before retrying.';
        }
      }
      if (mounted) {
        Navigator.pop(context, true);
        notifyUser(context, message);
      }
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Words(count ? 'Count stock' : 'Receive goods'),
        actions: [
          IconButton(
            tooltip: tr('Save blank form for offline use'),
            onPressed: busy ? null : prepare,
            icon: const Icon(Icons.download_for_offline_outlined),
          ),
          if (!count && Access(widget.store.user).scan)
            IconButton(
              tooltip: tr('Scan delivery'),
              onPressed: busy ? null : scan,
              icon: const Icon(Icons.qr_code_scanner),
            ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: lines.length + 1,
            itemBuilder: (_, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt(header.label('number'), size: 22, weight: bold),
                    Txt(header.label(count ? 'warehouse' : 'supplier')),
                    const SizedBox(height: 8),
                    const Txt(
                      'Leave unchanged lines blank. Enter quantities in the unit shown.',
                    ),
                    if (!count) ...[
                      if (destinations.isEmpty)
                        const Words(
                          'No active receiving warehouse is available.',
                        ),
                      Picker(
                        'Receiving warehouse',
                        destinations,
                        warehouse,
                        (v) => setState(() => warehouse = v),
                      ),
                      TextField(
                        controller: note,
                        maxLength: 120,
                        decoration: InputDecoration(
                          labelText: tr('Delivery note'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                );
              }
              final row = lines[index - 1];
              final String id = row['id'];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DexCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Txt(row.label('item'), weight: bold),
                      Txt(
                        '${row.label("sku")}  ·  ${count ? row.label("lot") : "Open ${row.label("outstanding")} ${row.label("uom")}"}',
                      ),
                      TextField(
                        controller: field(row),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr(count ? 'Counted' : 'Received'),
                          suffixText: row.label('uom'),
                        ),
                      ),
                      if (!count) ...[
                        TextFormField(
                          initialValue: lots[id],
                          maxLength: 80,
                          onChanged: (s) => lots[id] = s,
                          decoration: InputDecoration(
                            labelText: tr('Supplier lot (optional)'),
                            counterText: '',
                          ),
                        ),
                        TextFormField(
                          initialValue: expiry[id],
                          onChanged: (s) => expiry[id] = s,
                          decoration: InputDecoration(
                            labelText: tr('Expiry (optional)'),
                            hintText: tr('YYYY-MM-DD'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null) Txt(error!, color: context.colors.dangerInk),
              if (busy && ModalRoute.isCurrentOf(context) == true)
                const LinearProgressIndicator(),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : () => save(false),
                      child: const Words('Save offline'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy ? null : () => save(true),
                      child: Words(count ? 'Send counts' : 'Receive'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
