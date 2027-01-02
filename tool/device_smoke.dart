// Local iOS simulator verification only. This entry point is never used by main.dart.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/device.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:dexlanka_pro/erp/core/printing/finder.dart';
import 'package:dexlanka_pro/erp/core/printing/network.dart';
import 'package:dexlanka_pro/erp/core/printing/saved_printer.dart';
import 'package:dexlanka_pro/erp/features/approvals/approvals.dart';
import 'package:dexlanka_pro/erp/features/pos/pay_page.dart';
import 'package:dexlanka_pro/erp/features/pos/till.dart';
import 'package:dexlanka_pro/erp/features/pos/till_page.dart';
import 'package:dexlanka_pro/erp/features/printing/printer_page.dart';
import 'package:dexlanka_pro/erp/features/printing/printers.dart';
import 'package:dexlanka_pro/erp/features/printing/receipt_slip.dart';
import 'package:dexlanka_pro/erp/features/home/attention.dart';
import 'package:dexlanka_pro/erp/features/home/workspace.dart';
import 'package:dexlanka_pro/erp/features/reports/business.dart';
import 'package:dexlanka_pro/erp/features/reports/detail.dart';
import 'package:dexlanka_pro/erp/features/sales/receipt.dart';
import 'package:dexlanka_pro/erp/features/sales/till_session.dart';
import 'package:dexlanka_pro/erp/features/staff/my_time.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode) throw StateError('Only for a local simulator.');
  runApp(
    MaterialApp(
      theme: buildAppTheme(DexColors.light),
      home: const DeviceCheck(),
    ),
  );
}

class DeviceCheck extends StatefulWidget {
  const DeviceCheck({super.key});
  @override
  State<DeviceCheck> createState() => _DeviceCheckState();
}

class _DeviceCheckState extends State<DeviceCheck> {
  final api = ErpApi(origin: 'http://127.0.0.1:18742');
  late final result = verify();
  String step = 'Local test server';

  // Build with --dart-define=DEXLANKA_QA_FILE=<path on this Mac>. The file holds
  // "account:page", where page is approvals, receipt, mytime, attention, printers, printer,
  // till, cart (two products in the sale), wide (the same on a tablet), offline (waits
  // until the server is stopped, then sells once and starts another sale), pay, done (a finished cash sale),
  // print (needs tool/fake_printer.dart on this Mac), a
  // BusinessView name, or detail-<BusinessView name>.
  static const qaFile = String.fromEnvironment('DEXLANKA_QA_FILE');
  late final choice = qaFile.isEmpty
      ? const ['admin']
      : File(qaFile).readAsStringSync().trim().split(':');
  late final account = choice.first;
  late final page = choice.length > 1 ? choice[1] : null;
  String? receipt;
  BusinessView? detail;
  var found = <Notice>[];

  Widget screen(Json me) => switch (page) {
    null => Workspace(
      api: api,
      user: me,
      signOut: () => api.logout(),
      changeScope: (_, _) {},
    ),
    'approvals' => ApprovalsPage(api, Access(me)),
    'receipt' => ReceiptPage(api, me, receipt!),
    'mytime' => MyTimePage(api),
    'printers' => PrintersPage(me.object('tenant').label('name')),
    'printer' => PrinterPage(me.object('tenant').label('name')),
    'print' => PrintCheck(api, receipt!),
    'till' => TillPage(api, me),
    'cart' ||
    'wide' ||
    'pay' ||
    'done' ||
    'offline' => TillCheck(api, me, page!),
    'attention' => AttentionPage(api, Access(me), found),
    final name when name.startsWith('detail-') =>
      detail == BusinessView.sessions
          ? TillSessionPage(api, me, receipt!)
          : DetailPage(api, me, detail!, receipt!),
    final name => BusinessPage(
      api,
      Access(me),
      BusinessView.values.byName(name),
    ),
  };

  Future<Json> verify() async {
    final client = HttpClient();
    final request = await client.getUrl(api.server.resolve('/api/auth/config'));
    request.followRedirects = false;
    final config =
        jsonDecode(await utf8.decoder.bind(await request.close()).join())
            as Json;
    client.close();
    if (config['demo'] != true || config['publicDemo'] != false) {
      throw StateError(step);
    }
    step = 'Demo account';
    final sample = config
        .rows('demoAccounts')
        .firstWhere((item) => item['role'] == account);
    await api.login(sample['email'], sample['password']);
    final me = await api.identity();
    step = 'Native secure storage';
    final store = WorkStore(api, me);
    final key = commandKey();
    final job = await store.save(
      'probe',
      'probe',
      'Device storage check',
      key,
      {},
      [],
    );
    if (!(await store.list()).any((j) => j['key'] == key)) {
      throw StateError(step);
    }
    await store.remove(job);
    if ((await store.list()).any((j) => j['key'] == key)) {
      throw StateError(step);
    }
    if (page == 'attention') found = notices(await api.state(), 'ADMIN');
    if (page?.startsWith('detail-') ?? false) {
      detail = BusinessView.values.byName(page!.substring(7));
      receipt = (await api.browse(detail!)).rows('items').first['id'];
    }
    if (const ['receipt', 'print'].contains(page)) {
      receipt = (await api.receipts()).rows('items').first['id'];
    }
    if (account != 'admin') return me;
    step = 'ERP barcode';
    final item = await api.barcode('RM001-BAG25');
    if (item['baseQuantity'] != 25) throw StateError(step);
    return me;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: result,
    builder: (_, state) {
      if (state.hasError) {
        return Scaffold(
          body: Center(
            child: Text('Failed at $step · ${state.error.runtimeType}'),
          ),
        );
      }
      if (!state.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return Banner(
        message: 'LOCAL QA',
        location: BannerLocation.topEnd,
        child: screen(state.data!),
      );
    },
  );
}

/// Finds the pretend printer of tool/fake_printer.dart on this Mac and prints a copy of
/// a receipt and the test slip on it.
class PrintCheck extends StatelessWidget {
  const PrintCheck(this.api, this.sale, {super.key});
  final ErpApi api;
  final String sale;

  Future<String> run() async {
    final own = await wifiAddress();
    final found = await PrinterFinder(
      hosts: [own.address],
      from: own,
    ).find().last;
    final printer = found.single;
    await savePrinter(printer);
    final located = await locatePrinter((await savedPrinter())!, () {});
    final key = commandKey();
    await api.reprint(sale, 'Check', key);
    final copy = await api.reprint(sale, 'Check', key);
    for (final language in ['EN', 'SI', 'TA']) {
      copy.object('sale')['receipt_language'] = language;
      await printRaster(
        located,
        await receiptSlip(copy, located.width).raster(),
      );
    }
    await printRaster(
      located,
      await testSlip('Family Cakes', 384, '58 mm').raster(),
    );
    await removePrinter(printer);
    return 'PRINTED on ${printer.name} ${printer.mac} ${printer.language?.name}, '
        'copies ${copy.object("sale")["print_count"]}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: FutureBuilder(
        future: run(),
        builder: (_, state) =>
            Text('${state.error ?? state.data ?? "Printing"}'),
      ),
    ),
  );
}

/// The till with a sale in it, at one step of the payment.
class TillCheck extends StatefulWidget {
  const TillCheck(this.api, this.me, this.step, {super.key});
  final ErpApi api;
  final Json me;
  final String step;
  @override
  State<TillCheck> createState() => _TillCheckState();
}

class _TillCheckState extends State<TillCheck> {
  late final till = Till(widget.api, widget.me);
  Sold? sold;
  late final ready = prepare();

  Future<void> prepare() async {
    await till.start();
    while (widget.step == 'offline' && till.online) {
      await Future<void>.delayed(const Duration(seconds: 2));
      await till.check();
    }
    final rows = till.pack!
        .rows('items')
        .where(
          (row) =>
              row['availability'] == 'AVAILABLE' && row['open_price'] != true,
        );
    for (final row in rows.take(2)) {
      await till.add(row);
    }
    if (widget.step == 'offline') {
      await till.pay(till.priced.total, cash: till.priced.total);
      await till.add(rows.first);
    }
    if (widget.step == 'done') {
      sold = await till.pay(till.priced.total, cash: till.priced.total + 5000);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: ready,
    builder: (_, state) => state.connectionState != ConnectionState.done
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : state.hasError
        ? Scaffold(body: Center(child: Text('${state.error}')))
        : switch (widget.step) {
            'pay' => PayPage(till),
            'wide' => FittedBox(
              child: SizedBox(
                width: 1000,
                height: 700,
                child: MediaQuery(
                  data: const MediaQueryData(size: Size(1000, 700)),
                  child: TillPage(widget.api, widget.me, till: till),
                ),
              ),
            ),
            'done' => DonePage(till, sold!),
            _ => TillPage(widget.api, widget.me, till: till),
          },
  );
}
