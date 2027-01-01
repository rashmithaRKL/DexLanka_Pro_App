import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/language.dart';
import '../../core/printing/commands.dart';
import '../../core/printing/network.dart';
import '../../core/printing/saved_printer.dart';
import 'printer_page.dart';

/// The printers of this phone and whether each one is connected now.
class PrintersPage extends StatefulWidget {
  const PrintersPage(
    this.company, {
    super.key,
    this.connected = isConnected,
    this.moved = findMoved,
  });
  final String company;
  final Future<bool> Function(Printer printer) connected;
  final Future<List<Printer>> Function(
    List<Printer> missing, {
    bool Function()? stop,
  })
  moved;
  @override
  State<PrintersPage> createState() => _PrintersPageState();
}

class _PrintersPageState extends State<PrintersPage>
    with WidgetsBindingObserver {
  List<Printer>? printers;

  /// By printer. One without an answer is still being checked.
  var states = <String, bool>{};
  DateTime? checkedAt;
  bool searching = false;
  String? error;

  /// A newer check, or leaving the page, ends the one before.
  int turn = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    check();
  }

  @override
  void dispose() {
    turn++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final page = ModalRoute.of(context);
    if (state == AppLifecycleState.resumed && (page?.isCurrent ?? true)) {
      check();
    }
  }

  Future<void> check() async {
    final mine = ++turn;
    bool old() => !mounted || mine != turn;
    final list = await savedPrinters();
    if (old()) return;
    setState(() {
      printers = list;
      states = {};
      searching = false;
      error = checkedAt = null;
    });
    if (list.isEmpty) return;
    try {
      await Future.wait([
        for (final printer in list)
          widget.connected(printer).then((ready) {
            if (!old()) setState(() => states[printer.id] = ready);
          }),
      ]);
      if (old()) return;
      setState(() => checkedAt = DateTime.now());
      final missing = [
        for (final printer in list)
          if (printer.mac != null && states[printer.id] == false) printer,
      ];
      if (missing.isEmpty) return;
      setState(() => searching = true);
      final back = await widget.moved(missing, stop: old);
      if (old()) return;
      final now = await savedPrinters();
      if (old()) return;
      setState(() {
        printers = now;
        for (final printer in back) {
          states[printer.id] = true;
        }
      });
    } on ErpError catch (e) {
      if (old()) return;
      setState(() {
        error = e.message;
        states = {for (final printer in list) printer.id: false};
      });
    } finally {
      if (!old()) setState(() => searching = false);
    }
  }

  Future<void> change(Future<void> Function() work) async {
    try {
      await work();
      final now = await savedPrinters();
      if (mounted) setState(() => printers = now);
    } on ErpError catch (e) {
      if (mounted) notifyUser(context, e.message);
    }
  }

  Future<void> setUp([Printer? printer]) async {
    // The set-up screen talks to printers itself.
    turn++;
    await Navigator.push<Printer>(
      context,
      MaterialPageRoute(
        builder: (_) => PrinterPage(widget.company, printer: printer),
      ),
    );
    if (mounted) await check();
  }

  Future<void> remove(Printer printer) async {
    if (await confirm(
      context,
      'Remove this printer',
      'This phone forgets the printer. You can find it again later.',
      'Remove',
    )) {
      await change(() => removePrinter(printer));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = printers;
    return Scaffold(
      appBar: AppBar(
        title: const Words('Printers'),
        actions: [
          if (list != null && list.isNotEmpty)
            IconButton(
              tooltip: tr('Check again'),
              onPressed: check,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: list == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (list.isEmpty)
                    Txt(
                      'No printer on this phone yet.',
                      color: context.colors.text2,
                    ),
                  for (final (i, printer) in list.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: card(printer, i == 0),
                    ),
                  if (searching) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 10),
                    Txt(
                      'Looking for the missing printer at another address. This takes up to a minute.',
                      color: context.colors.text2,
                    ),
                  ],
                  if (error != null)
                    Txt(error!, color: context.colors.dangerInk)
                  else if (checkedAt != null)
                    Txt(
                      'Checked at ${clockText(checkedAt!.toUtc().toIso8601String()).split(" ").last}',
                      color: context.colors.text2,
                      size: 12.5,
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: setUp,
                    icon: const Icon(Icons.add),
                    label: const Words('Add a printer'),
                  ),
                ],
              ),
      ),
    );
  }

  Widget card(Printer printer, bool first) => DexCard(
    child: Column(
      children: [
        ListTile(
          leading: const IconTile(Icons.print_outlined),
          title: Words(printer.title),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${printer.ip} · ${paperWidths[printer.width]}'),
                if (first) const Words('Prints receipts'),
                const SizedBox(height: 6),
                switch (states[printer.id]) {
                  null => const StatusBadge('Checking'),
                  true => const StatusBadge('Connected', tone: Tone.ok),
                  false => const StatusBadge(
                    'Not connected',
                    tone: Tone.danger,
                  ),
                },
              ],
            ),
          ),
          trailing: PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (!first)
                PopupMenuItem(
                  value: () => change(() => savePrinter(printer)),
                  child: const Words('Print receipts here'),
                ),
              PopupMenuItem(
                value: () => setUp(printer),
                child: const Words('Test or change'),
              ),
              PopupMenuItem(
                value: () => remove(printer),
                child: const Words('Remove'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
