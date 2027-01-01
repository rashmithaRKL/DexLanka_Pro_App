import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/language.dart';
import '../../core/printing/commands.dart';
import '../../core/printing/network.dart';
import '../../core/printing/saved_printer.dart';
import 'printer_page.dart';
import 'receipt_slip.dart';

/// Prints a copy of a receipt. The ERP counts and audits every copy, as on the web.
class PrintReceiptButton extends StatefulWidget {
  const PrintReceiptButton(
    this.api,
    this.user,
    this.sale, {
    super.key,
    this.send = printRaster,
  });
  final ErpApi api;
  final Json user, sale;
  final Future<void> Function(Printer printer, Raster picture) send;
  @override
  State<PrintReceiptButton> createState() => _PrintReceiptButtonState();
}

class _PrintReceiptButtonState extends State<PrintReceiptButton> {
  String? state;

  /// The key and reason of a copy the ERP recorded but the printer did not take.
  (String, String)? pending;

  Future<void> print() async {
    final messages = ScaffoldMessenger.of(context);
    void say(String text) =>
        messages.showSnackBar(SnackBar(content: Words(text)));
    Printer? printer = await savedPrinter();
    if (!mounted) return;
    printer ??= await Navigator.push<Printer>(
      context,
      MaterialPageRoute(
        builder: (_) => PrinterPage(widget.user.object('tenant').label('name')),
      ),
    );
    if (printer == null || !mounted) return;
    if (pending == null) {
      final answer = await askFor(
        context,
        'Print a copy',
        'The receipt is marked COPY and recorded in the ERP.',
        const [Ask('Reason (optional)', max: 200)],
        'Print',
      );
      if (answer == null || !mounted) return;
      pending = (commandKey(), answer.single);
    }
    setState(() => state = 'Connecting to the printer');
    try {
      printer = await locatePrinter(printer, () {
        if (mounted) setState(() => state = 'Looking for the printer');
      });
      if (mounted) setState(() => state = 'Printing');
      final (key, reason) = pending!;
      final copy = await widget.api.reprint(widget.sale['id'], reason, key);
      await widget.send(
        printer,
        await receiptSlip(copy, printer.width).raster(),
      );
      pending = null;
      say('Sent to the printer');
    } on ErpError catch (e) {
      say(e.message);
    } finally {
      if (mounted) setState(() => state = null);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: FilledButton.icon(
      onPressed: state == null ? print : null,
      icon: const Icon(Icons.print_outlined),
      label: Words(state ?? 'Print a copy'),
    ),
  );
}
