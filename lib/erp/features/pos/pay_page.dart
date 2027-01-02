import 'dart:async';

import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/language.dart';
import '../../core/printing/network.dart';
import '../../core/printing/saved_printer.dart';
import '../printing/printer_page.dart';
import '../printing/receipt_slip.dart';
import 'cart.dart';
import 'till.dart';
import 'till_page.dart';

enum _How { cash, card, both }

/// Takes cash, a card payment from the bank's terminal, or both.
class PayPage extends StatefulWidget {
  const PayPage(this.till, {super.key});
  final Till till;
  @override
  State<PayPage> createState() => _PayPageState();
}

class _PayPageState extends State<PayPage> {
  Till get till => widget.till;
  final received = TextEditingController(), onCard = TextEditingController();
  final digits = TextEditingController(), approval = TextEditingController();
  late _How how = till.method('CASH') != null ? _How.cash : _How.card;
  late bool online = till.online;
  Json? quote;
  String? error;
  bool loading = false, paying = false;

  @override
  void initState() {
    super.initState();
    till.addListener(changed);
    // The till tells its page that it is busy, which must wait for this build.
    scheduleMicrotask(() {
      if (mounted) prepare();
    });
  }

  @override
  void dispose() {
    till.removeListener(changed);
    for (final field in [received, onCard, digits, approval]) {
      field.dispose();
    }
    super.dispose();
  }

  void changed() {
    if (!mounted || paying) return;
    // The ERP came back or went away, so the price comes from elsewhere now.
    if (till.online != online && !loading) {
      prepare();
    } else {
      setState(() {});
    }
  }

  Future<void> prepare() async {
    online = till.online;
    quote = null;
    if (!online) {
      error = till.offlineSaleProblem;
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final reply = await till.quote();
      if (cents(reply['total_amount']) == null) throw invalidReply;
      reply.rows('overrides');
      quote = reply;
    } on ErpError catch (e) {
      if (!till.online) {
        online = false;
        error = till.offlineSaleProblem;
      } else {
        error = e.message;
      }
    }
    if (mounted) setState(() => loading = false);
  }

  int? get total => online ? cents(quote?['total_amount']) : till.priced.total;
  List<Json> get needs => quote == null
      ? []
      : missingApprovals(quote!.rows('overrides'), till.cart.approvals);

  Future<void> approve() async {
    final given = await askApproval(context, till, needs.first);
    if (given != null && mounted) {
      setState(() => till.cart.approvals.add(given));
    }
  }

  int get cardPart => switch (how) {
    _How.cash => 0,
    _How.card => total ?? 0,
    _How.both => cents(onCard.text) ?? 0,
  };

  /// Cash still to pay. What was typed is what the customer handed over.
  int get cashDue => (total ?? 0) - cardPart;
  int? get cashGiven => how == _How.card
      ? 0
      : received.text.trim().isEmpty
      ? cashDue
      : cents(received.text);

  String? get problem {
    final due = total;
    if (due == null) return '';
    if (due == 0) return null;
    if (how == _How.both && (cardPart <= 0 || cardPart >= due)) {
      return 'Enter the part paid by card.';
    }
    if (how != _How.cash) {
      if (digits.text.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(digits.text)) {
        return 'Enter the last four digits of the card.';
      }
      if (!RegExp(r'^[A-Za-z0-9]{0,12}$').hasMatch(approval.text.trim())) {
        return 'The approval code has letters and digits only.';
      }
      if (!online && approval.text.trim().isEmpty) {
        return 'Enter the approval code from the card terminal.';
      }
    }
    if (how != _How.card) {
      final given = cashGiven;
      if (given == null) return 'Enter an amount like 1250.50';
      if (given < cashDue) {
        return 'Short by ${tillMoney(till.user, cashDue - given)}';
      }
    }
    return null;
  }

  Future<void> finish() async {
    setState(() {
      paying = true;
      error = null;
    });
    final was = online;
    try {
      final due = total!;
      final sold = await till.pay(
        due,
        cash: due == 0 ? 0 : cashGiven!,
        card: due == 0 || how == _How.cash
            ? null
            : {
                'methodId': till.method('CARD')!['id'],
                'amount': money(cardPart),
                'cardLast4': digits.text.isEmpty ? null : digits.text,
                'approvalCode': approval.text.trim().isEmpty
                    ? null
                    : approval.text.trim(),
              },
      );
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => DonePage(till, sold)),
      );
      return;
    } on ErpError catch (e) {
      error = e.message;
      paying = false;
      if (mounted &&
          (was != till.online || e.data['code'] == 'PRICES_CHANGED')) {
        final why = e.message;
        await prepare();
        error ??= why;
      }
    }
    if (mounted) setState(() {});
  }

  Widget field(
    TextEditingController input,
    String label, {
    bool large = false,
    bool text = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TextField(
      controller: input,
      enabled: !paying,
      autocorrect: false,
      onChanged: (_) => setState(() {}),
      keyboardType: text
          ? TextInputType.visiblePassword
          : const TextInputType.numberWithOptions(decimal: true),
      style: TextStyle(fontSize: large ? 26 : 17, fontWeight: bold),
      decoration: InputDecoration(
        labelText: tr(label),
        border: const OutlineInputBorder(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors, due = total;
    final change = cashGiven == null ? 0 : cashGiven! + cardPart - (due ?? 0);
    final why = problem;
    final blocked = !online && till.offlineSaleProblem != null;
    return PopScope(
      canPop: !paying,
      child: Scaffold(
        appBar: AppBar(title: const Words('Payment')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.all(18),
                            children: [
                              Txt('To pay', color: c.text2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Txt(
                                  due == null ? '—' : tillMoney(till.user, due),
                                  size: 42,
                                  weight: bold,
                                ),
                              ),
                              if (!online)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Txt(
                                    'Offline sale. It is sent when the ERP answers.',
                                    color: c.warnInk,
                                  ),
                                ),
                              if (error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Txt(error!, color: c.dangerInk),
                                  ),
                                ),
                              if (due == null)
                                TextButton(
                                  onPressed: prepare,
                                  child: const Words('Retry'),
                                )
                              else if (!blocked) ...[
                                for (final need in needs.take(1))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: DexCard(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Txt(need.label('reason')),
                                          const SizedBox(height: 10),
                                          FilledButton.tonal(
                                            onPressed: approve,
                                            child: const Words(
                                              'Ask a supervisor',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 18),
                                if (due > 0) ...tenderFields(due, change),
                              ],
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (due != null && why != null && !blocked)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Txt(
                                    why,
                                    color: c.warnInk,
                                    align: TextAlign.center,
                                  ),
                                ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 62),
                                ),
                                onPressed:
                                    paying ||
                                        till.busy ||
                                        why != null ||
                                        blocked ||
                                        needs.isNotEmpty
                                    ? null
                                    : finish,
                                child: paying
                                    ? const SizedBox.square(
                                        dimension: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                        ),
                                      )
                                    : Text(
                                        tr('Finish sale'),
                                        style: const TextStyle(
                                          fontSize: 19,
                                          fontWeight: bold,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> tenderFields(int due, int change) => [
    SegmentedButton<_How>(
      segments: [
        if (till.method('CASH') != null)
          ButtonSegment(
            value: _How.cash,
            icon: const Icon(Icons.payments_outlined),
            label: Words(tr('Cash')),
          ),
        if (till.method('CARD') != null)
          ButtonSegment(
            value: _How.card,
            icon: const Icon(Icons.credit_card),
            label: Words(tr('Card')),
          ),
        if (till.method('CASH') != null && till.method('CARD') != null)
          const ButtonSegment(value: _How.both, label: Words('Both')),
      ],
      selected: {how},
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(minimumSize: const Size(0, 56)),
      onSelectionChanged: paying
          ? null
          : (value) => setState(() {
              how = value.single;
              received.clear();
            }),
    ),
    if (how != _How.cash) ...[
      if (how == _How.both) field(onCard, 'Paid by card', large: true),
      field(
        approval,
        online ? 'Approval code (optional)' : 'Approval code',
        text: true,
      ),
      field(digits, 'Last four digits (optional)'),
    ],
    if (how != _How.card) ...[
      field(received, 'Cash received', large: true),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, amount) in quickCash(cashDue).indexed)
            ActionChip(
              label: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(
                  i == 0 ? tr('Exact') : tillMoney(till.user, amount),
                  style: const TextStyle(fontSize: 15, fontWeight: semi),
                ),
              ),
              onPressed: paying
                  ? null
                  : () => setState(() => received.text = money(amount)),
            ),
        ],
      ),
      if (change > 0)
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: InfoPair('Change', tillMoney(till.user, change), strong: true),
        ),
    ],
  ];
}

/// The change to give and the receipt. Prints by itself when a printer is set up.
class DonePage extends StatefulWidget {
  const DonePage(this.till, this.sold, {super.key, this.printNow = true});
  final Till till;
  final Sold sold;
  final bool printNow;
  @override
  State<DonePage> createState() => _DonePageState();
}

class _DonePageState extends State<DonePage> {
  Till get till => widget.till;
  Sold get sold => widget.sold;
  bool printed = false, tried = false;
  String? state, error;
  String? key;

  @override
  void initState() {
    super.initState();
    if (sold.receipt != null && widget.printNow) {
      savedPrinter().then((printer) {
        if (printer != null && mounted) print(printer);
      });
    }
  }

  Future<void> print([Printer? printer]) async {
    printer ??= await savedPrinter();
    if (!mounted) return;
    printer ??= await Navigator.push<Printer>(
      context,
      MaterialPageRoute(
        builder: (_) => PrinterPage(till.user.object('tenant').label('name')),
      ),
    );
    if (printer == null || !mounted) return;
    // Printing goes on when the cashier starts the next sale.
    final messages = ScaffoldMessenger.of(context);
    setState(() {
      state = 'Printing';
      error = null;
    });
    try {
      printer = await locatePrinter(printer, () {
        if (mounted) setState(() => state = 'Looking for the printer');
      });
      var receipt = sold.receipt!;
      final id = receipt.object('sale')['id'];
      if (!sold.offline) {
        // The ERP counts each attempt and marks a second one as a reprint.
        receipt = await till.api.pos('sales/$id/print', {
          'action': 'PRINT',
        }, key ??= commandKey());
      }
      tried = true;
      key = null;
      await printRaster(
        printer,
        await receiptSlip(receipt, printer.width).raster(),
      );
      printed = true;
      if (!sold.offline) {
        unawaited(tell('PRINTED'));
      }
    } on ErpError catch (e) {
      error = e.message;
    }
    if (mounted) {
      setState(() => state = null);
    } else if (error case final why?) {
      final number = sold.receipt!.object('sale')['number'];
      messages.showSnackBar(
        SnackBar(content: Words('Receipt not printed: $number · $why')),
      );
      await till.check();
    }
  }

  /// The ERP asks again later when this does not arrive.
  Future<void> tell(String action) async {
    try {
      await till.api.pos('sales/${sold.receipt!.object("sale")["id"]}/print', {
        'action': action,
        if (action == 'NO_RECEIPT' && tried) 'reason': 'Printer problem',
      }, commandKey());
    } on ErpError {
      return;
    }
  }

  void next() {
    if (sold.receipt != null && !sold.offline && !printed && state == null) {
      unawaited(tell('NO_RECEIPT').then((_) => till.check()));
    } else if (till.online && till.data?['unprinted_receipt'] != null) {
      unawaited(till.check());
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sure = sold.receipt != null;
    final number = sold.receipt?.object('sale').label('number');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) next();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  Icon(
                    sure ? Icons.check_circle : Icons.hourglass_top,
                    size: 72,
                    color: sure ? c.ok : c.warn,
                  ),
                  const SizedBox(height: 12),
                  Txt(
                    sold.change > 0 ? 'Give change' : 'Paid',
                    size: 18,
                    color: c.text2,
                    align: TextAlign.center,
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Txt(
                      tillMoney(
                        till.user,
                        sold.change > 0 ? sold.change : sold.total,
                      ),
                      size: 52,
                      weight: bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Txt(
                    !sure
                        ? 'The ERP has not confirmed this payment yet. Do not take it again. The app finishes it when the ERP answers.'
                        : sold.offline
                        ? '$number · Saved on this device'
                        : number!,
                    color: sure ? c.text2 : c.warnInk,
                    align: TextAlign.center,
                    height: 1.4,
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Semantics(
                        liveRegion: true,
                        child: Txt(
                          error!,
                          color: c.dangerInk,
                          align: TextAlign.center,
                        ),
                      ),
                    ),
                  const SizedBox(height: 28),
                  if (sure)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 58),
                      ),
                      onPressed: state != null || (printed && !sold.offline)
                          ? null
                          : print,
                      icon: const Icon(Icons.print_outlined),
                      label: Words(
                        state ??
                            (printed
                                ? 'Receipt printed'
                                : tried
                                ? 'Print again'
                                : 'Print receipt'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 62),
                    ),
                    onPressed: next,
                    child: Text(
                      tr(
                        sure && !printed && state == null
                            ? 'Next sale, no receipt'
                            : 'Next sale',
                      ),
                      style: const TextStyle(fontSize: 19, fontWeight: bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
