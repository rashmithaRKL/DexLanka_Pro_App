// Local iOS simulator verification only. This entry point is never used by main.dart.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/device.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:dexlanka_pro/erp/features/approvals/approvals.dart';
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
  // "account:page", where page is approvals, receipt, mytime, attention, a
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
    if (page == 'receipt') {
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
