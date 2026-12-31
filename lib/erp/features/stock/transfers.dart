import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import 'scanner.dart';

String routeLabel(Json row, bool branch) => branch
    ? '${row.label("from_branch_name")} → ${row.label("to_branch_name")}'
    : '${row.label("from_warehouse")} → ${row.label("to_warehouse")}';

class TransferList extends StatelessWidget {
  const TransferList(this.api, this.branch, {super.key});
  final ErpApi api;
  final bool branch;

  Future<List<Json>> load() async {
    final rows = <Json>[];
    String? before;
    do {
      final reply = await api.transfers(branch, before: before);
      rows.addAll(reply.rows(branch ? 'transfers' : 'items'));
      before = reply.label('next', '');
    } while (!branch && before.isNotEmpty);
    return rows;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Words(branch ? 'Branch transfers' : 'Warehouse drafts'),
    ),
    body: SafeArea(
      child: LoadPanel<List<Json>>(
        load: load,
        render: (rows, reload) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (branch)
              FilledButton.icon(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => NewTransfer(api)),
                  );
                  reload();
                },
                icon: const Icon(Icons.add),
                label: const Words('New branch transfer'),
              ),
            Row(
              children: [
                const Expanded(
                  child: Txt('Open transfers', size: 18, weight: bold),
                ),
                IconButton(
                  tooltip: tr('Refresh'),
                  onPressed: reload,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (rows.isEmpty) const Txt('No open transfers.'),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DexCard(
                  child: ListTile(
                    title: Words(row.label('number')),
                    subtitle: Words(routeLabel(row, branch)),
                    trailing: StatusBadge(row.label('status')),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              TransferDetail(api, branch, row['id']),
                        ),
                      );
                      reload();
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class NewTransfer extends StatefulWidget {
  const NewTransfer(this.api, {super.key, this.lot});
  final ErpApi api;
  final Json? lot;
  @override
  State<NewTransfer> createState() => _NewTransferState();
}

class _NewTransferState extends State<NewTransfer> {
  late final branch = widget.lot == null;
  late String? from = widget.lot?['warehouse_id'];
  String? to, item, error;
  final qty = TextEditingController(), notes = TextEditingController();
  final keys = CommandKeys();
  bool busy = false;
  List<Json> stock = [];
  bool loading = false;
  @override
  void dispose() {
    qty.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<List<Json>> locations() async {
    final data = branch
        ? await widget.api.branches()
        : await widget.api.warehouses();
    return data
        .rows(branch ? 'branches' : 'items')
        .where((w) => w['active'] == true)
        .toList();
  }

  Future<void> source(String? id) async {
    if (id == null) return;
    setState(() {
      from = id;
      to = null;
      item = null;
      loading = true;
      stock = [];
      error = null;
    });
    try {
      final data = await widget.api.branchStock(id);
      if (mounted && id == from) {
        setState(
          () => stock = data
              .rows('rows')
              .where((r) => r['branch_id'] == id && r.number('on_hand') > 0)
              .toList(),
        );
      }
    } on ErpError catch (e) {
      if (mounted && id == from) setState(() => error = e.message);
    } finally {
      if (mounted && id == from) setState(() => loading = false);
    }
  }

  Future<void> create() async {
    if (busy) return;
    final amount = quantity(qty.text);
    if (from == null ||
        to == null ||
        from == to ||
        amount == null ||
        (branch && item == null)) {
      setState(
        () => error =
            'Choose a source, destination, product and positive quantity.',
      );
      return;
    }
    final limit = branch
        ? stock.firstWhere((r) => r['item_id'] == item).number('on_hand')
        : widget.lot!.number('available');
    if (num.parse(amount) > limit) {
      setState(() => error = 'The quantity exceeds the displayed stock.');
      return;
    }
    final body = <String, dynamic>{
      if (branch) ...{
        'fromBranchId': from,
        'toBranchId': to,
      } else ...{
        'fromWarehouseId': from,
        'toWarehouseId': to,
      },
      'notes': notes.text.trim(),
      'lines': [
        {
          'quantity': amount,
          if (branch) 'itemId': item else 'lotId': widget.lot!['id'],
        },
      ],
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final draft = await widget.api.createTransfer(
        branch,
        body,
        keys.forBody('draft', body),
      );
      if (draft['status'] != 'DRAFT' || draft['id'] is! String) {
        throw invalidReply;
      }
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => TransferDetail(widget.api, branch, draft['id']),
          ),
        );
      }
    } on ErpError catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: Words(branch ? 'Send to a branch' : 'Move stock')),
      body: SafeArea(
        child: LoadPanel<List<Json>>(
          load: locations,
          render: (places, reload) {
            if (branch && places.length < 2) {
              return const Center(
                child: Words('Two active branches are required.'),
              );
            }
            final options = {
              for (final w in places) w.label('id'): w.label('name'),
            };
            final lot = widget.lot;
            return AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (lot != null)
                    DexCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(lot.label('item'), weight: bold, size: 18),
                          Txt(
                            '${lot.label("warehouse")} · ${lot.label("number")}',
                          ),
                          Txt(
                            'Available ${lot.label("available")} ${lot.label("uom")}',
                          ),
                        ],
                      ),
                    )
                  else
                    Picker('From branch', options, from, source),
                  Picker(
                    'Destination',
                    {...options}..remove(from),
                    to,
                    (v) => setState(() => to = v),
                  ),
                  if (loading) const LinearProgressIndicator(),
                  if (branch && from != null && !loading)
                    if (stock.isEmpty)
                      const Txt('No stock available at this branch.')
                    else
                      Picker(
                        'Product',
                        {
                          for (final p in stock)
                            p.label(
                              'item_id',
                            ): '${p.label("sku")} · ${p.label("name")} · ${p.label("on_hand")} ${p.label("uom")}',
                        },
                        item,
                        (v) => setState(() => item = v),
                      ),
                  TextField(
                    controller: qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: tr('Quantity')),
                  ),
                  TextField(
                    controller: notes,
                    maxLength: 400,
                    decoration: InputDecoration(
                      labelText: tr('Notes (optional)'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Txt(
                    'A draft leaves stock unchanged. Review it before moving goods.',
                  ),
                  if (error != null)
                    Txt(error!, color: context.colors.dangerInk),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy || loading ? null : create,
                    child: const Words('Create draft'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

class TransferDetail extends StatefulWidget {
  const TransferDetail(this.api, this.branch, this.id, {super.key});
  final ErpApi api;
  final bool branch;
  final String id;
  @override
  State<TransferDetail> createState() => _TransferDetailState();
}

class _TransferDetailState extends State<TransferDetail> {
  final keys = CommandKeys();
  final serialInputs = <String, TextEditingController>{};
  final differences = <String, Json>{};
  final cancelReason = TextEditingController();
  bool busy = false;
  String? error;
  int revision = 0;
  bool edited = false;

  @override
  void dispose() {
    for (final text in serialInputs.values) {
      text.dispose();
    }
    cancelReason.dispose();
    super.dispose();
  }

  Future<Json> load() async {
    final data = await widget.api.transfer(widget.branch, widget.id);
    if (widget.branch) return data;
    final header = data.object('transfer');
    final tracked = header['status'] == 'DRAFT'
        ? (await widget.api.serials(
            widget.id,
          )).rows('lines').where((l) => l['serial_tracked'] == true)
        : <Json>[];
    if (!mounted) throw const ErpError('Transfer closed.');
    for (final row in tracked) {
      serialInputs.putIfAbsent(
        row['line_id'],
        () => TextEditingController(text: (row['serials'] as List).join('\n')),
      );
    }
    return {
      ...header,
      'lines': data.rows('lines'),
      'tracked': tracked.toList(),
    };
  }

  Future<void> scan(String id) async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => BarcodePage(widget.api, serial: true)),
    );
    if (mounted && result != null) {
      setState(() => edited = true);
      final field = serialInputs[id]!;
      field.text = [
        if (field.text.isNotEmpty) field.text,
        result['serial'],
      ].join('\n');
    }
  }

  Future<void> act(Json row, String action, String label) async {
    if (busy) return;
    final body = <String, dynamic>{};
    final lines = row.rows('lines');
    var note = routeLabel(row, widget.branch);
    if (action != 'cancel') {
      for (final line in lines) {
        note +=
            '\n${line.label("sku")} · ${line.label("quantity")} ${line.label("uom")}';
      }
    }
    if (action == 'cancel' && widget.branch) {
      if (cancelReason.text.trim().length < 5) {
        setState(
          () => error =
              'Enter a cancellation reason of at least five characters.',
        );
        return;
      }
      body['reason'] = cancelReason.text.trim();
      note += '\n${body["reason"]}';
    }
    if (action == 'serials') {
      final assignments = <Json>[];
      for (final line in row.rows('tracked')) {
        final id = line['line_id'];
        final codes = serialInputs[id]!.text
            .split('\n')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (codes.length != line.number('quantity') ||
            codes.toSet().length != codes.length) {
          setState(
            () => error =
                'Enter ${line.label("quantity")} distinct serials for ${line.label("sku")}.',
          );
          return;
        }
        assignments.add({'lineId': id, 'serials': codes});
      }
      body['lines'] = assignments;
      note += '\nThis reserves the listed units for this draft.';
    }
    if (action == 'receive') {
      final entries = <Json>[];
      for (final line in lines) {
        final id = line['id'];
        final change = differences[id];
        if (change == null) continue;
        final short = quantity(change.label('shortQuantity', '0'), zero: true);
        final damaged = quantity(change.label('damaged', '0'), zero: true);
        final reason = change.label('reason', '');
        if (short == null || damaged == null) {
          setState(() => error = 'Check the shortage and damage quantities.');
          return;
        }
        final loss = num.parse(short) + num.parse(damaged);
        if (loss == 0) continue;
        final good = (line.number('dispatched_quantity') - loss)
            .toStringAsFixed(6);
        if (num.parse(good) < 0 || reason.length < 3) {
          setState(
            () =>
                error = 'Check the quantities and give a reason for each loss.',
          );
          return;
        }
        entries.add({
          'lineId': id,
          'shortQuantity': short,
          'damaged': damaged,
          'received': good,
          'reason': reason,
        });
        note +=
            '\n${line.label("sku")} · $short short, $damaged damaged · $reason';
      }
      body['lines'] = entries;
      note += entries.isEmpty
          ? '\nConfirm all quantities arrived in good condition.'
          : '\nThe ERP will write off the listed losses. All other units will be received.';
    }
    if (!await confirm(
          context,
          '$label ${row.label("number")}?',
          note,
          label,
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final key = keys.forBody(action, body);
      if (action == 'serials') {
        await widget.api.assignSerials(widget.id, body, key);
        if (mounted) {
          setState(() {
            edited = false;
            revision++;
          });
        }
      } else {
        final reply = await widget.api.move(
          widget.branch,
          widget.id,
          action,
          body,
          key,
        );
        if (reply['status'] == null) throw invalidReply;
        if (mounted) {
          Navigator.pop(context);
          notifyUser(
            context,
            '${row.label("number")} · ${reply.label("status")}',
          );
        }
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
      appBar: AppBar(title: const Words('Transfer review')),
      body: SafeArea(
        child: LoadPanel<Json>(
          key: ValueKey(revision),
          load: load,
          render: (row, reload) {
            final draft = row['status'] == 'DRAFT';
            final branch = widget.branch;
            final can = branch
                ? row.object('can')
                : <String, dynamic>{'cancel': draft, 'post': draft};
            final tracked = branch ? <Json>[] : row.rows('tracked');
            final missing = tracked.any(
              (line) =>
                  (line['serials'] as List).length != line.number('quantity'),
            );
            return AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Txt(row.label('number'), size: 22, weight: bold),
                  Txt(routeLabel(row, branch), weight: semi),
                  Txt(row.label('status')),
                  if (row['notes'] != null) Words(row.label('notes', '')),
                  for (final line in row.rows('lines'))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: DexCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Txt(
                              line.label(branch ? 'name' : 'item'),
                              weight: semi,
                            ),
                            Txt(
                              '${line.label("sku")} · ${line.label("quantity")} ${line.label("uom")}',
                            ),
                            if (!branch) Txt('Lot ${line.label("source_lot")}'),
                            if (can['receive'] == true) ...[
                              Txt(
                                'Sent ${line.label("dispatched_quantity")} · Leave blank if received in full.',
                              ),
                              for (final entry in {
                                'shortQuantity': 'Short',
                                'damaged': 'Damaged',
                                'reason': 'Reason for loss',
                              }.entries)
                                TextFormField(
                                  initialValue:
                                      differences[line['id']]?[entry.key],
                                  decoration: InputDecoration(
                                    labelText: tr(entry.value),
                                  ),
                                  keyboardType: entry.key == 'reason'
                                      ? TextInputType.text
                                      : const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                  onChanged: (v) =>
                                      (differences[line['id']] ??=
                                              {})[entry.key] =
                                          v.trim().isEmpty &&
                                              entry.key != 'reason'
                                          ? '0'
                                          : v.trim(),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  for (final line in tracked)
                    TextField(
                      controller: serialInputs[line['line_id']],
                      onChanged: (_) => setState(() => edited = true),
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: tr(
                          '${line.label("sku")} · One serial per line',
                        ),
                        suffixIcon: IconButton(
                          tooltip: tr('Scan serial'),
                          icon: const Icon(Icons.qr_code_scanner),
                          onPressed: () => scan(line['line_id']),
                        ),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  if (error != null)
                    Txt(error!, color: context.colors.dangerInk),
                  if (tracked.isNotEmpty)
                    OutlinedButton(
                      onPressed: () => act(row, 'serials', 'Assign serials'),
                      child: const Words('Assign serials'),
                    ),
                  if (can['post'] == true)
                    FilledButton(
                      onPressed: missing || edited
                          ? null
                          : () => act(row, 'post', 'Post transfer'),
                      child: const Words('Post transfer'),
                    ),
                  if (can['dispatch'] == true)
                    FilledButton(
                      onPressed: () => act(row, 'dispatch', 'Dispatch'),
                      child: const Words('Dispatch'),
                    ),
                  if (can['receive'] == true)
                    FilledButton(
                      onPressed: () => act(row, 'receive', 'Receive transfer'),
                      child: const Words('Receive transfer'),
                    ),
                  if (can['cancel'] == true) ...[
                    if (branch)
                      TextField(
                        controller: cancelReason,
                        maxLength: 400,
                        decoration: InputDecoration(
                          labelText: tr('Reason if cancelling'),
                        ),
                      ),
                    TextButton(
                      onPressed: () => act(row, 'cancel', 'Cancel draft'),
                      child: const Words('Cancel draft'),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
