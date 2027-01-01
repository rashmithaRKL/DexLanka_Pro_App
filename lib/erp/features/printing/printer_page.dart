import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/language.dart';
import '../../core/printing/commands.dart';
import '../../core/printing/finder.dart';
import '../../core/printing/network.dart';
import '../../core/printing/saved_printer.dart';
import 'receipt_slip.dart';

/// Finds and sets up the receipt printer. Pops the printer once a test came out well.
class PrinterPage extends StatefulWidget {
  const PrinterPage(this.company, {super.key, this.printer, this.search});
  final String company;

  /// A saved printer to test or change. Without one the search starts.
  final Printer? printer;
  final Stream<List<Printer>> Function()? search;
  @override
  State<PrinterPage> createState() => _PrinterPageState();
}

class _PrinterPageState extends State<PrinterPage> {
  List<Printer> found = [];
  late Printer? chosen = widget.printer;
  StreamSubscription<List<Printer>>? search;
  bool searched = false, busy = false, tested = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (chosen == null) find();
  }

  @override
  void dispose() {
    search?.cancel();
    super.dispose();
  }

  void find() {
    search?.cancel();
    setState(() {
      found = [];
      chosen = error = null;
      searched = tested = false;
    });
    search = (widget.search ?? PrinterFinder().find)().listen(
      (list) => setState(() => found = list),
      onError: (Object e) => setState(
        () => error = e is ErpError
            ? e.message
            : 'The search stopped. Try again.',
      ),
      onDone: () => setState(() {
        search = null;
        searched = true;
      }),
    );
    setState(() {});
  }

  Future<void> run(Future<void> Function() work) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose(Printer printer) async {
    await search?.cancel();
    search = null;
    setState(() {
      chosen = printer;
      tested = false;
    });
    if (printer.language != null) return;
    await run(() async {
      final language = await askLanguage(printer, from: await wifiAddress());
      if (!mounted || chosen != printer) return;
      final known = language ?? PrinterLanguage.escpos;
      setState(
        () => chosen = printer.copyWith(language: known, width: known.width),
      );
    });
  }

  Future<void> test() => run(() async {
    final printer = chosen!;
    final slip = testSlip(
      widget.company,
      printer.width,
      paperWidths[printer.width]!,
    );
    await printRaster(printer, await slip.raster());
    if (mounted) setState(() => tested = true);
  });

  Future<void> keep() => run(() async {
    final printer = chosen!;
    widget.printer?.id == printer.id
        ? await updatePrinter(printer)
        : await savePrinter(printer);
    if (mounted) Navigator.pop(context, printer);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Receipt printer')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (chosen != null) ...setUp(chosen!) else ...list(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Txt(error!, color: context.colors.dangerInk),
            ),
        ],
      ),
    ),
  );

  List<Widget> list() => [
    Txt(
      'Turn the printer on and connect this phone to the same Wi-Fi. No driver is needed.',
      color: context.colors.text2,
    ),
    const SizedBox(height: 14),
    if (search != null) ...[
      const LinearProgressIndicator(),
      const SizedBox(height: 10),
      const Txt('Looking for printers. This takes up to a minute.'),
      const SizedBox(height: 14),
    ],
    for (final printer in found)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DexCard(
          child: ListTile(
            leading: const IconTile(Icons.print_outlined),
            title: Words(printer.title),
            subtitle: Text([printer.ip, ?printer.mac].join('\n')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => choose(printer),
          ),
        ),
      ),
    if (searched && found.isEmpty && error == null)
      const Txt(
        'No printer found. Check that it is on and has a network cable or Wi-Fi. USB and Bluetooth printers are not supported.',
      ),
    if (searched && found.isEmpty && Platform.isIOS)
      const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Txt(
          'On iPhone, also allow Local Network for DexLanka Pro in Settings.',
        ),
      ),
    if (search == null)
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: OutlinedButton.icon(
          onPressed: find,
          icon: const Icon(Icons.refresh),
          label: const Words('Search again'),
        ),
      ),
  ];

  List<Widget> setUp(Printer printer) => [
    DexCard(
      child: ListTile(
        leading: const IconTile(Icons.print_outlined),
        title: Words(printer.title),
        subtitle: Text(printer.ip),
      ),
    ),
    const SizedBox(height: 12),
    if (printer.language == null)
      const Txt('Asking the printer what it is.')
    else ...[
      Picker(
        'Printer type',
        {
          for (final language in PrinterLanguage.values)
            language.name: language.label,
        },
        printer.language!.name,
        (name) => setState(() {
          final language = PrinterLanguage.values.byName(name!);
          chosen = printer.copyWith(language: language, width: language.width);
          tested = false;
        }),
      ),
      Picker(
        'Paper width',
        {
          for (final MapEntry(:key, :value) in paperWidths.entries)
            '$key': value,
        },
        '${printer.width}',
        (width) => setState(() {
          chosen = printer.copyWith(width: int.parse(width!));
          tested = false;
        }),
      ),
    ],
    if (busy)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(),
      ),
    const SizedBox(height: 8),
    if (tested) ...[
      const Txt('Did the test print correctly?', weight: semi),
      const SizedBox(height: 6),
      Txt(
        'Strange letters: choose the older receipt printer, or another type. Nothing printed: choose narrower paper.',
        color: context.colors.text2,
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: busy ? null : keep,
        child: const Words('Yes, use this printer'),
      ),
      const SizedBox(height: 8),
    ],
    OutlinedButton(
      onPressed: busy || printer.language == null ? null : test,
      child: Words(tested ? 'Print the test again' : 'Print a test'),
    ),
    TextButton(
      onPressed: busy ? null : find,
      child: const Words('Find another printer'),
    ),
  ];
}
