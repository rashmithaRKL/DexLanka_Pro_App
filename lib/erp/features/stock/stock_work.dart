import 'package:flutter/material.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/device.dart';
import 'entry.dart';
import 'transfers.dart';

class StockWork extends StatefulWidget {
  const StockWork(this.api, this.user, {super.key});
  final ErpApi api;
  final Json user;
  @override
  State<StockWork> createState() => _StockWorkState();
}

class _StockWorkState extends State<StockWork> {
  late final store = WorkStore(widget.api, widget.user);
  late final access = Access(widget.user);
  final keys = CommandKeys();
  int revision = 0;
  bool busy = false;
  String? error;

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          revision++;
        });
      }
    }
  }

  Future<void> saved(Json job) async {
    if (job['type'] == 'form') {
      final form = job.object('body');
      final count = form.containsKey('count');
      if (count ? !access.canCount : !access.canReceive) {
        throw const ErpError('You no longer have access to this form.');
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StockEntry(store, form, count: count),
        ),
      );
      return;
    }
    final receipt = job['type'] == 'receipt';
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(job.label('title')),
        content: SingleChildScrollView(
          child: Text(
            [
              widget.user.object('company').label('name'),
              ...job['lines'],
              receipt
                  ? 'Posting receives the goods for inspection.'
                  : 'Sync checks each line for changes before saving.',
            ].join('\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'remove'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'sync'),
            child: Text(receipt ? 'Post receipt' : 'Sync count'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'remove') {
      if (await confirm(
        context,
        'Discard saved work?',
        'Only the local copy will be removed. A completed ERP transaction stays posted.',
        'Discard',
      )) {
        await store.remove(job);
      }
    } else {
      final result = await store.send(job);
      if (mounted) notifyUser(context, result);
    }
  }

  Future<void> count(Json row) async {
    final data = await widget.api.count(row['id']);
    if (!mounted) return;
    if (data.object('count')['status'] != 'COUNTING') {
      throw const ErpError('This count is closed for entries.');
    }
    if (data.rows('lines').every((line) => line['counted_qty'] != null)) {
      final submit = await confirm(
        context,
        'Submit for review?',
        '${row.label("number")} has a quantity for every line. Submit to close entry, or go back to edit.',
        'Submit',
      );
      if (!mounted) return;
      if (submit) {
        final id = row['id'];
        if ((await store.list()).any((job) => job['id'] == id)) {
          throw const ErpError('Sync the saved entries before submitting.');
        }
        await widget.api.submitCount(id, keys.forBody('submit-$id', {}));
        if (mounted) notifyUser(context, 'Submitted for review');
        return;
      }
    }
    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => StockEntry(store, data, count: true)),
      );
    }
  }

  Future<void> start() async {
    final options = (await widget.api.warehouses())
        .rows('items')
        .where((w) => w['active'] == true);
    if (!mounted) return;
    final warehouse = await showDialog<Json>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose a warehouse'),
        children: [
          for (final w in options)
            ListTile(
              title: Text(w.label('name')),
              subtitle: Text('${w.label("lots")} lots'),
              onTap: () => Navigator.pop(ctx, w),
            ),
          if (options.isEmpty) const Text('No active warehouses.'),
        ],
      ),
    );
    if (!mounted || warehouse == null) return;
    if (!await confirm(
      context,
      'Start blind count?',
      warehouse.label('name'),
      'Start',
    )) {
      return;
    }
    final body = {'warehouseId': warehouse['id'], 'blind': true};
    final started = await widget.api.startCount(
      body,
      keys.forBody('start', body),
    );
    if (mounted) await count(started);
  }

  Widget group(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Txt(title, size: 18, weight: semi),
        const SizedBox(height: 8),
        AtlasCard(child: child),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Stock operations'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: busy ? null : () => setState(() => revision++),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (busy && ModalRoute.isCurrentOf(context) == true)
            const LinearProgressIndicator(),
          if (error != null)
            MaterialBanner(
              content: Text(error!),
              actions: [
                TextButton(
                  onPressed: () => setState(() => error = null),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(
            child: AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Txt(
                    widget.user.object('company').label('name'),
                    weight: bold,
                  ),
                  const SizedBox(height: 18),
                  if (access.canReceive || access.canCount)
                    group(
                      'Saved work',
                      LoadPanel<List<Json>>(
                        key: ValueKey('saved$revision'),
                        load: store.list,
                        render: (jobs, reload) => Column(
                          children: [
                            if (jobs.isEmpty)
                              const ListTile(
                                title: Text('No pending changes'),
                                subtitle: Text(
                                  'Save open receipts and counts here during a connection loss.',
                                ),
                              ),
                            for (final job in jobs)
                              ListTile(
                                leading: IconTile(
                                  job['type'] == 'form'
                                      ? Icons.description_outlined
                                      : Icons.cloud_upload_outlined,
                                ),
                                title: Text(job.label('title')),
                                subtitle: Text(
                                  '${job["type"] == "form"
                                      ? "Offline form"
                                      : job["type"] == "count"
                                      ? "Stock count"
                                      : "Goods receipt"} · ${job.label("saved").split("T").first}',
                                ),
                                trailing: job['type'] == 'form'
                                    ? IconButton(
                                        tooltip: 'Remove offline form',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () => run(() async {
                                          if (await confirm(
                                            context,
                                            'Remove this offline form?',
                                            job.label('title'),
                                            'Remove',
                                          )) {
                                            await store.remove(job);
                                          }
                                        }),
                                      )
                                    : const Icon(Icons.chevron_right),
                                onTap: () => run(() => saved(job)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (access.warehouseTransfers || access.branchTransfers)
                    group(
                      'Transfers',
                      Column(
                        children: [
                          if (access.warehouseTransfers)
                            const ListTile(
                              leading: IconTile(Icons.warehouse_outlined),
                              title: Text('Move a stock lot'),
                              subtitle: Text(
                                'Open Stock and choose Transfer on the source lot.',
                              ),
                            ),
                          for (final branch in [
                            if (access.branchTransfers) true,
                            if (access.warehouseTransfers) false,
                          ])
                            ListTile(
                              leading: const IconTile(Icons.swap_horiz),
                              title: Text(
                                branch
                                    ? 'Between branches'
                                    : 'Warehouse drafts',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => run(() async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        TransferList(widget.api, branch),
                                  ),
                                );
                              }),
                            ),
                        ],
                      ),
                    ),
                  if (access.canCount)
                    group(
                      'Cycle counts',
                      Column(
                        children: [
                          ListTile(
                            leading: const IconTile(Icons.add),
                            title: const Text('Start a blind count'),
                            onTap: () => run(start),
                          ),
                          LoadPanel<List<Json>>(
                            key: ValueKey('counts$revision'),
                            load: () async {
                              final all = <Json>[];
                              String? cursor;
                              do {
                                final page = await widget.api.counts(
                                  before: cursor,
                                );
                                all.addAll(page.rows('items'));
                                cursor = page.label('next', '');
                              } while (cursor.isNotEmpty);
                              return all;
                            },
                            render: (rows, _) => Column(
                              children: [
                                if (rows.isEmpty)
                                  const ListTile(
                                    title: Text('No counts in progress'),
                                  ),
                                for (final row in rows)
                                  ListTile(
                                    title: Text(row.label('number')),
                                    subtitle: Text(row.label('warehouse')),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => run(() => count(row)),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
