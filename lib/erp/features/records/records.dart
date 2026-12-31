import 'dart:async';
import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../utils/format.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../sales/receipt.dart';
import '../stock/scanner.dart';
import '../../core/device.dart';
import '../stock/entry.dart';
import '../stock/transfers.dart';

String _money(Json user, Json row, String key) {
  final amount = num.tryParse(row.label(key));
  if (amount == null || !amount.isFinite) return '—';
  return formatMoney(
    amount,
    currency: user.object('tenant').label('currency'),
    cents: true,
  );
}

class Records extends StatefulWidget {
  const Records({
    super.key,
    required this.section,
    required this.api,
    required this.user,
    required this.initialSearch,
    required this.pending,
  });
  final Section section;
  final ErpApi api;
  final Json user;
  final String initialSearch;
  final bool pending;
  @override
  State<Records> createState() => _RecordsState();
}

class _RecordsState extends State<Records> {
  late final search = TextEditingController(text: widget.initialSearch);
  late bool pending = widget.pending;
  final rows = <Json>[];
  Timer? debounce;
  int request = 0;
  bool loading = true;
  String? next, error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  void changed(String value) {
    debounce?.cancel();
    request++;
    setState(() {
      loading = true;
      rows.clear();
      error = null;
      next = null;
    });
    debounce = Timer(const Duration(milliseconds: 350), load);
  }

  Future<void> load({bool more = false}) async {
    debounce?.cancel();
    final id = ++request;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        rows.clear();
        next = null;
      }
    });
    try {
      final q = search.text;
      final page = await switch (widget.section) {
        Section.orders => widget.api.orders(
          search: q,
          status: pending ? 'SUBMITTED' : 'all',
          before: next,
        ),
        Section.receipts => widget.api.receipts(search: q, before: next),
        _ => widget.api.lots(search: q, before: next),
      };
      if (!mounted || id != request) return;
      final results = page.rows('items');
      final cursor = page.label('next', '');
      setState(() {
        rows.addAll(results);
        next = cursor.isEmpty ? null : cursor;
      });
    } on ErpError catch (e) {
      if (mounted && id == request) setState(() => error = e.message);
    } finally {
      if (mounted && id == request) setState(() => loading = false);
    }
  }

  Future<void> scan() async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => BarcodePage(widget.api)),
    );
    if (result == null || !mounted) return;
    final item = result.object('item');
    search.text = item.label('sku', '');
    notifyUser(
      context,
      '${item.label("name")} · ${result.label("baseQuantity")} ${result.label("baseUnit")} per scan',
    );
    await load();
  }

  Future<void> review(Json order) async {
    final approved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            PurchasePage(api: widget.api, user: widget.user, id: order['id']),
      ),
    );
    if (!mounted) return;
    if (approved == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Words('${order.label("number")} approved')),
      );
    }
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final (title, hint) = switch (widget.section) {
      Section.orders => ('Purchase orders', 'Order number or supplier'),
      Section.receipts => ('Sales receipts', 'Receipt number or customer'),
      _ => ('Stock lots', 'SKU, item or lot number'),
    };
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        itemCount: rows.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Txt(
                        title,
                        size: 26,
                        weight: bold,
                        tracking: -0.035,
                      ),
                    ),
                    if (widget.section == Section.inventory &&
                        Access(widget.user).scan)
                      IconButton(
                        tooltip: tr('Scan barcode'),
                        onPressed: scan,
                        icon: const Icon(Icons.qr_code_scanner),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: search,
                  onChanged: changed,
                  onSubmitted: (_) => load(),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr(hint),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr('Clear search'),
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              search.clear();
                              load();
                            },
                          ),
                    filled: true,
                    fillColor: context.colors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (widget.section == Section.orders)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Words('Awaiting approval'),
                      selected: pending,
                      onSelected: (value) {
                        pending = value;
                        load();
                      },
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            );
          }
          if (i <= rows.length) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: record(rows[i - 1]),
            );
          }
          if (loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (error != null) {
            return RetryCard(
              message: error!,
              retry: () => load(more: next != null),
            );
          }
          if (rows.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 42),
              child: Center(child: Txt('No matching records.')),
            );
          }
          if (next != null) {
            return OutlinedButton(
              onPressed: () => load(more: true),
              child: const Words('Load more'),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }

  Widget record(Json row) {
    final stock = widget.section == Section.inventory;
    final po = widget.section == Section.orders;
    final c = context.colors;
    final status = row.label('status');
    final tone = switch (status) {
      'RELEASED' || 'COMPLETED' || 'RECEIVED' || 'APPROVED' => Tone.ok,
      'SUBMITTED' || 'QUARANTINED' || 'PARTIAL' => Tone.warn,
      'CANCELLED' || 'VOIDED' || 'REJECTED' => Tone.danger,
      _ => Tone.neutral,
    };
    final number = row.label('number');
    final title = stock
        ? row.label('item')
        : po
        ? row.label('supplier', 'No supplier')
        : number;
    final subtitle = stock
        ? '${row.label("sku")}  ·  $number'
        : po
        ? '$number  ·  Due ${row.label("due_date")}'
        : '${row.label("business_date")}  ·  ${row.label("register_code")}';
    return DexCard(
      child: InkWell(
        onTap: stock || row['id'] is! String
            ? null
            : po
            ? () => review(row)
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      ReceiptPage(widget.api, widget.user, row['id']),
                ),
              ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Txt(title, size: 16, weight: semi)),
                  const SizedBox(width: 8),
                  StatusBadge(
                    status == 'SUBMITTED' ? 'PENDING' : status,
                    tone: tone,
                  ),
                  if (!stock) const Icon(Icons.chevron_right, size: 18),
                ],
              ),
              const SizedBox(height: 6),
              Txt(subtitle, size: 12.5, color: c.text2),
              const SizedBox(height: 12),
              if (stock) ...[
                Txt(row.label('warehouse'), weight: medium),
                const SizedBox(height: 6),
                Txt(
                  'On hand ${row.label("quantity")}  ·  Reserved ${row.label("reserved")}',
                  size: 13,
                  color: c.text2,
                ),
                const SizedBox(height: 6),
                Txt(
                  'Available ${row.label("available")} ${row.label("uom")}',
                  weight: bold,
                ),
                if (row['expiry_date'] != null)
                  Txt(
                    'Expires ${row.label("expiry_date")}',
                    size: 13,
                    color: c.text2,
                  ),
                if (Access(widget.user).warehouseTransfers &&
                    row['awaiting_inspection'] != true &&
                    (num.tryParse(row.label('available')) ?? 0) > 0)
                  TextButton.icon(
                    icon: const Icon(Icons.swap_horiz),
                    label: const Words('Transfer'),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NewTransfer(widget.api, lot: row),
                        ),
                      );
                      if (mounted) await load();
                    },
                  ),
              ] else ...[
                if (po)
                  Txt(row.label('items'), maxLines: 2, color: c.text2)
                else
                  Txt(
                    '${row.label("customer_name", "Walk-in")}  ·  ${row.label("methods").split(", ").map(tr).join(", ")}',
                    color: c.text2,
                  ),
                const SizedBox(height: 6),
                Txt(
                  _money(widget.user, row, po ? 'total' : 'total_amount'),
                  weight: bold,
                  size: 17,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One purchase order. Pops true once it is approved here.
class PurchasePage extends StatefulWidget {
  const PurchasePage({
    super.key,
    required this.api,
    required this.user,
    required this.id,
  });
  final ErpApi api;
  final Json user;
  final String id;
  @override
  State<PurchasePage> createState() => _PurchasePageState();
}

class _PurchasePageState extends State<PurchasePage> with Commands {
  late Future<Json> detail = read();
  final key = commandKey();
  List<Json> policies = [];

  Future<Json> read() async {
    final data = await widget.api.order(widget.id);
    final order = data.object('order');
    data.rows('lines');
    if (order['id'] != widget.id ||
        order['company_id'] != widget.user.object('company')['id']) {
      throw const ErpError('This order is outside the current company.');
    }
    if (order['status'] == 'SUBMITTED' && widget.user['role'] != 'ADMIN') {
      policies = (await widget.api.policies()).rows('items');
    }
    return data;
  }

  @override
  void reload() => setState(() {
    detail = read();
  });

  Future<void> submit(Json order) async {
    if (!await confirm(
      context,
      'Submit ${order.label("number")}?',
      '${order.label("supplier")}\n${_money(widget.user, order, "total")}\n\nAn approver reviews the order before goods can be received.',
      'Submit',
    )) {
      return;
    }
    final result = await send(
      'submit',
      {},
      (key) => widget.api.submitOrder(widget.id, key),
      null,
    );
    if (result != null && mounted) {
      notifyUser(
        context,
        result['status'] == 'APPROVED'
            ? 'Order approved by the approval policy'
            : 'Order submitted for approval',
      );
    }
  }

  Future<void> approve(Json order) async {
    if (posting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Words('Approve ${order.label("number")}?'),
        content: Words(
          '${widget.user.object("company").label("name")}\n${order.label("supplier")}\n${_money(widget.user, order, "total")}\n\nThis authorizes receiving goods against this purchase order.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Words('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Words('Approve'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      posting = true;
      error = null;
    });
    try {
      await widget.api.approve(widget.id, key);
      if (mounted) Navigator.of(context).pop(true);
    } on ErpError catch (e) {
      if (mounted) {
        setState(() {
          posting = false;
          error = e.status == null || e.status! >= 500
              ? 'Approval could not be confirmed. Check the order status before retrying.'
              : e.message;
          detail = read();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(title: const Words('Purchase order')),
      body: SafeArea(
        child: FutureBuilder<Json>(
          future: detail,
          builder: (context, result) {
            if (result.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (result.hasError) {
              return Center(
                child: RetryCard(
                  message: result.error.toString(),
                  retry: () => setState(() {
                    detail = read();
                  }),
                ),
              );
            }
            final order = result.data!.object('order');
            final lines = result.data!.rows('lines');
            final canApprove =
                lines.isNotEmpty &&
                Access(widget.user).mayApprove(order, policies);
            return ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Txt.eyebrow(
                  widget.user.object('company').label('name'),
                  color: context.colors.text2,
                ),
                const SizedBox(height: 8),
                Txt(order.label('number'), size: 23, weight: bold),
                const SizedBox(height: 8),
                Txt(order.label('supplier'), size: 18, weight: semi),
                const SizedBox(height: 8),
                Txt(
                  '${order.label("status")}  ·  Due ${order.label("due_date")}',
                ),
                const SizedBox(height: 8),
                if (order['submitted_by'] != null)
                  Txt('Submitted by ${order.label("submitted_by_name")}'),
                if (order['notes'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Txt(
                      order.label('notes'),
                      color: context.colors.text2,
                    ),
                  ),
                const SizedBox(height: 20),
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DexCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(line.label('item'), weight: semi),
                          const SizedBox(height: 6),
                          Txt(
                            '${line.label("sku")}  ·  ${line.label("quantity")} ${line.label("unit")} × ${_money(widget.user, line, "unit_cost")}',
                            color: context.colors.text2,
                          ),
                          const SizedBox(height: 6),
                          Txt(
                            _money(widget.user, line, 'line_total'),
                            weight: bold,
                          ),
                        ],
                      ),
                    ),
                  ),
                Txt(
                  'Total  ${_money(widget.user, order, "total")}',
                  size: 19,
                  weight: bold,
                ),
                const SizedBox(height: 16),
                if (error != null) Txt(error!, color: context.colors.dangerInk),
                if (Access(widget.user).canReceive &&
                    ['APPROVED', 'PARTIAL'].contains(order['status']))
                  FilledButton.icon(
                    icon: const Icon(Icons.move_to_inbox),
                    label: const Words('Receive goods'),
                    onPressed: () async {
                      final changed = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => StockEntry(
                            WorkStore(widget.api, widget.user),
                            result.data!,
                            count: false,
                          ),
                        ),
                      );
                      if (mounted && changed == true) {
                        setState(() {
                          detail = read();
                        });
                      }
                    },
                  ),
                if (order['status'] == 'DRAFT' && Access(widget.user).orders)
                  order['supplier_id'] == null
                      ? const Txt(
                          'Choose a supplier on the web before submitting this order.',
                        )
                      : FilledButton(
                          onPressed: posting || lines.isEmpty
                              ? null
                              : () => submit(order),
                          child: const Words('Submit for approval'),
                        ),
                if (canApprove)
                  FilledButton(
                    onPressed: posting ? null : () => approve(order),
                    child: Words(posting ? 'Submitting…' : 'Approve order'),
                  )
                else if (order['status'] == 'SUBMITTED')
                  const Txt(
                    'An eligible approver other than the creator or submitter must approve this order.',
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
