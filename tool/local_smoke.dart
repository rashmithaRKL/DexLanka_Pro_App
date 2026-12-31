// Only run against a disposable Java demo with sample accounts enabled.
import 'dart:convert';
import 'dart:io';
import 'package:dexlanka_pro/erp/core/api.dart';

void check(bool ok, String operation) {
  if (!ok) throw StateError(operation);
}

Future<void> main(List<String> args) async {
  final port = int.parse(args.first);
  final origin = 'http://127.0.0.1:$port';
  final client = HttpClient();
  final req = await client.getUrl(Uri.parse('$origin/api/auth/config'));
  req.followRedirects = false;
  final config =
      jsonDecode(await utf8.decoder.bind(await req.close()).join()) as Json;
  client.close();
  check(
    config['demo'] == true && config['publicDemo'] == false,
    'Local demo required',
  );
  final accounts = config.rows('demoAccounts');
  check(accounts.isNotEmpty, 'Enable sample accounts in the local demo');
  var approved = false;
  for (final account in accounts.where((a) => a['role'] != 'platform')) {
    final api = ErpApi(origin: origin);
    try {
      await api.login(account['email'], account['password']);
      final me = await api.identity();
      check(me['kind'] == 'TENANT', 'Identity');
      final state = await api.state();
      final views = BusinessView.values.where(Access(me).canBrowse);
      for (final view in views) {
        final page = await api.browse(view);
        final results = page.rows(view.collection);
        if (view.collection == 'sections') {
          for (final section in results) {
            section.rows('rows');
          }
        }
        if (view.paged && page['next'] != null) {
          (await api.browse(view, cursor: page['next'])).rows('items');
        }
      }
      stdout.writeln('Verified ${views.length} reports and directories');
      await detailChecks(api, views);
      for (final view in views.where((v) => v.open != null)) {
        (await api.browse(view, openOnly: true)).rows(view.collection);
      }
      final branches = Access(me).inventory
          ? (await api.branches()).rows('branches')
          : <Json>[];
      for (final view in views.where((v) => v.byBranch)) {
        for (final branch in branches) {
          if (branch['stock_warehouse_id'] is! String) continue;
          (await api.browse(view, branch: branch)).rows(view.collection);
        }
      }
      stdout.writeln('Open lists and ${branches.length} branches passed');
      if (args.contains('--review-demo') && account['role'] == 'admin') {
        await reviewDemo(api);
      }
      if (args.contains('--work-demo') && account['role'] == 'admin') {
        await workDemo(api);
      }
      if (args.contains('--staff-demo') && Access(me).myTime) {
        await staffDemo(api);
      }
      final lots = await api.lots();
      final orders = Access(me).orders
          ? await api.orders(status: 'SUBMITTED')
          : <String, dynamic>{'items': []};
      (await api.receipts()).rows('items');
      final policies = await api.policies();
      final end = DateTime.now().toUtc().add(
        const Duration(hours: 5, minutes: 30),
      );
      final report = await api.sales(
        end
            .subtract(const Duration(days: 6))
            .toIso8601String()
            .split('T')
            .first,
        end.toIso8601String().split('T').first,
      );
      stdout.writeln(
        '${account["role"]} • ${lots.rows("items").length} lots, ${orders.rows("items").length} pending orders, ${policies.rows("items").length} policies, ${report.rows("days").length} register days, ${state.object("metrics").length} metrics',
      );
      if (me.rows('companies').length > 1) {
        final other = me
            .rows('companies')
            .firstWhere((c) => c['id'] != me.object('company')['id']);
        check(
          (await api.switchTo(
                'company',
                other['id'],
              )).object('company')['id'] ==
              other['id'],
          'Switch',
        );
        await api.switchTo('company', me.object('company')['id']);
        stdout.writeln('Company switch passed');
      }
      final sale = (await api.receipts()).rows('items').firstOrNull;
      if (sale != null) {
        final receipt = await api.receipt(sale['id']);
        check(
          receipt.rows('lines').isNotEmpty &&
              receipt.rows('tenders').isNotEmpty,
          'Receipt',
        );
        stdout.writeln('Receipt detail passed');
      }
      if (args.contains('--approvals-demo') && account['role'] == 'admin') {
        await approvalsDemo(api, me);
      }
      if (args.contains('--stock-demo')) {
        await stockDemo(api, me, account['role']);
      }
      if (account['role'] == 'admin' && args.contains('--approve-demo-order')) {
        final id = orders.rows('items').first['id'];
        final detail = await api.order(id);
        check(
          detail.rows('lines').isNotEmpty &&
              detail.object('order')['status'] == 'SUBMITTED',
          'Review',
        );
        final key = commandKey();
        await api.approve(id, key);
        await api.approve(id, key);
        check(
          (await api.order(id)).object('order')['status'] == 'APPROVED',
          'Approval',
        );
        approved = true;
        stdout.writeln('Approval and idempotent replay passed');
      }
    } finally {
      await api.logout();
    }
  }
  if (args.contains('--approve-demo-order')) {
    check(approved, 'Demo admin required');
  }
}

/// Returns or rejects one document of each kind that allows it and approves the rest.
Future<void> approvalsDemo(ErpApi api, Json me) async {
  final access = Access(me);
  for (final kind in ApprovalKind.values.where(access.canDecide)) {
    final rows = (await api.pending(kind)).rows('items');
    check(rows.isNotEmpty, 'Fresh demo required: ${kind.name}');
    final row = rows.first;
    check(access.mayDecide(kind, row, []), 'May decide ${kind.name}');
    final approve = const [
      ApprovalKind.payment,
      ApprovalKind.customerWriteOff,
      ApprovalKind.adjustment,
      ApprovalKind.production,
      ApprovalKind.leave,
    ].contains(kind);
    final key = commandKey();
    for (var replay = 0; replay < 2; replay++) {
      await api.decide(
        kind,
        row['id'],
        approve: approve,
        note: approve ? '' : 'Please correct this entry',
        key: key,
      );
    }
    check(
      (await api.pending(
        kind,
      )).rows('items').every((r) => r['id'] != row['id']),
      'Decided ${kind.name}',
    );
    stdout.writeln(
      '${kind.name}: ${approve ? "approved" : kind.declined}, replay passed',
    );
  }
}

Future<void> stockDemo(ErpApi api, Json me, String role) async {
  final settings = await api.assistantSettings();
  check(
    settings['enabled'] == true && settings['openRouter'] == false,
    'Require local answers',
  );
  final answer = await api.ask(
    'Which items are below their reorder point?',
    [],
    null,
  );
  check(answer.label('summary', '').isNotEmpty, 'Assistant');
  stdout.writeln('Ask ERP passed');
  if (role == 'admin') {
    final scan = await api.barcode('RM001-BAG25');
    check(
      scan.object('item')['id'] == 'hdpe' && scan.number('baseQuantity') == 25,
      'Barcode',
    );
    final open = await api.orders(status: 'open');
    final po = await api.order(open.rows('items').first['id']);
    final line = po
        .rows('lines')
        .firstWhere((l) => l.number('outstanding') >= 1);
    final payload = {
      'warehouseId': po.rows('warehouses').first['id'],
      'deliveryNote': 'mobile-${commandKey()}',
      'lines': [
        {'lineId': line['id'], 'unit': line['uom'], 'quantity': '1'},
      ],
    };
    final receiptKey = commandKey();
    final id = po.object('order')['id'];
    final grn = await api.receive(id, payload, receiptKey);
    check(
      grn['number'] != null &&
          (await api.receive(id, payload, receiptKey))['number'] ==
              grn['number'],
      'Receipt replay',
    );
    stdout.writeln('Barcode and receipt replay passed');
    final count = await api.count(
      (await api.counts()).rows('items').first['id'],
    );
    final row = count.rows('lines').first;
    final entry = {
      'entries': [
        {
          'lineId': row['id'],
          'countedQty': '1',
          'expectedVersion': row['entry_version'],
        },
      ],
    };
    final countKey = commandKey();
    final countId = count.object('count')['id'];
    await api.syncCount(countId, entry, countKey, me);
    check(
      (await api.syncCount(countId, entry, countKey, me))['id'] == countId,
      'count replay',
    );
    try {
      await api.syncCount(countId, entry, commandKey(), me);
      throw StateError('Stale count accepted');
    } on ErpError catch (e) {
      check(e.status == 409, 'Stale version rejected');
    }
    stdout.writeln('Count replay and conflict passed');
    final lot = (await api.lots())
        .rows('items')
        .firstWhere(
          (l) =>
              l['status'] == 'RELEASED' &&
              !l.label('sku').startsWith('TG-') &&
              l['open_count'] == null &&
              l.number('available') >= 1,
        );
    final warehouse = (await api.warehouses())
        .rows('items')
        .firstWhere(
          (w) => w['active'] == true && w['id'] != lot['warehouse_id'],
        );
    final draft = await api.createTransfer(false, {
      'fromWarehouseId': lot['warehouse_id'],
      'toWarehouseId': warehouse['id'],
      'lines': [
        {'lotId': lot['id'], 'quantity': '1'},
      ],
    }, commandKey());
    check(
      (await api.transfer(false, draft['id'])).rows('lines').length == 1,
      'Draft transfer',
    );
    check(
      (await api.move(
            false,
            draft['id'],
            'post',
            {},
            commandKey(),
          ))['status'] ==
          'POSTED',
      'Warehouse transfer',
    );
    stdout.writeln('Warehouse transfer passed');
  } else if (role == 'cakerbakers-owner') {
    final branches = (await api.branches())
        .rows('branches')
        .where((b) => b['active'] == true)
        .toList();
    final source = branches.firstWhere(
      (b) => b['kind'] == 'CENTRAL',
      orElse: () => branches.first,
    );
    final dest = branches.firstWhere((b) => b['id'] != source['id']);
    final stock = (await api.branchStock(source['id'])).rows('rows');
    final product = stock.firstWhere((item) => item.number('on_hand') >= 1);
    final draft = await api.createTransfer(true, {
      'fromBranchId': source['id'],
      'toBranchId': dest['id'],
      'lines': [
        {'itemId': product['item_id'], 'quantity': '1'},
      ],
    }, commandKey());
    final id = draft['id'];
    check(
      (await api.move(true, id, 'dispatch', {}, commandKey()))['status'] ==
          'DISPATCHED',
      'Dispatch',
    );
    final dispatched = await api.transfer(true, id);
    check(dispatched.object('can')['receive'] == true, 'Can receive');
    check(
      (await api.move(true, id, 'receive', {
            'lines': [],
          }, commandKey()))['status'] ==
          'RECEIVED',
      'Receipt',
    );
    stdout.writeln('Branch dispatch and receipt passed');
  }
}

/// Opens one record of each kind and repeats the dated reports for the past week.
Future<void> detailChecks(ErpApi api, Iterable<BusinessView> views) async {
  final today = colomboNow();
  final from = today.subtract(const Duration(days: 6));
  String day(DateTime at) => at.toIso8601String().split('T').first;
  for (final view in views) {
    if (view.period != Period.none) {
      final page = await api.browse(view, from: day(from), to: day(today));
      page.rows(view.collection);
      if (view.period == Period.range && page['from'] != null) {
        check(page['from'] == day(from), 'Dates ${view.name}');
      }
    }
    if (view.detailPath != null) {
      final row = (await api.browse(view)).rows('items').firstOrNull;
      if (row == null) continue;
      final data = await api.detail(view, row['id']);
      final header = switch (view) {
        BusinessView.sessions => 'session',
        BusinessView.products => 'item',
        BusinessView.sales || BusinessView.production => 'order',
        _ => 'partner',
      };
      check(data.object(header)['id'] == row['id'], 'Detail ${view.name}');
    }
  }
  stdout.writeln('Dated reports and record details passed');
}

DateTime colomboNow() =>
    DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));

/// Clocks the sample account in and out, then requests and cancels leave.
Future<void> staffDemo(ErpApi api) async {
  final me = await api.myWork();
  check(me['open_entry'] == null, 'Fresh demo required: clock');
  final inKey = commandKey();
  final started = await api.clockIn(inKey);
  check((await api.clockIn(inKey))['id'] == started['id'], 'Clock-in replay');
  final entry = (await api.myWork()).object('open_entry');
  check(
    entry['id'] == started['id'] && entry['clock_in'] is String,
    'Open entry',
  );
  await api.clockOut(entry['id'], 0, commandKey());
  check((await api.myWork())['open_entry'] == null, 'Clocked out');
  final employee = me.object('employee');
  final balance = employee.rows('balances').first;
  final year = colomboNow().year + 1;
  final leave = await api.requestLeave({
    'leaveTypeId': balance['leave_type_id'],
    'startDate': '$year-03-01',
    'endDate': '$year-03-05',
    'startHalf': false,
    'endHalf': false,
    'reason': 'Mobile check',
  }, commandKey());
  final request = (await api.myWork())
      .rows('requests')
      .firstWhere((row) => row['id'] == leave['id']);
  check(request['status'] == 'PENDING', 'Leave waiting');
  await api.cancelLeave(leave['id'], commandKey());
  final now = colomboNow();
  final monday = now.subtract(Duration(days: now.weekday - 1));
  final sheet = await api.timesheet(
    employee['id'],
    monday.toIso8601String().split('T').first,
  );
  check(sheet.rows('days').length == 7, 'Timesheet');
  stdout.writeln('Clock, timesheet and leave passed');
}

/// Needs a sample shift that was closed with a cash difference.
Future<void> reviewDemo(ErpApi api) async {
  final waiting = (await api.browse(
    BusinessView.sessions,
  )).rows('items').firstWhere((row) => row['status'] == 'REVIEW');
  final report = await api.detail(BusinessView.sessions, waiting['id']);
  check(report['can_review'] == true, 'May review');
  final key = commandKey();
  final body = {'note': 'Counted again on the phone', 'recountedCash': '10.50'};
  await api.reviewSession(waiting['id'], body, key);
  await api.reviewSession(waiting['id'], body, key);
  final session = (await api.detail(
    BusinessView.sessions,
    waiting['id'],
  )).object('session');
  check(
    session['status'] == 'CLOSED' && session.number('counted_cash') == 10.5,
    'Reviewed',
  );
  stdout.writeln('Till review and replay passed');
}

/// Purchase draft, inspection, maintenance, downtime and one shop-floor operation.
Future<void> workDemo(ErpApi api) async {
  final reorder = await api.browse(BusinessView.reorder);
  if (reorder.rows('groups').isEmpty) {
    stdout.writeln('SKIPPED draft order: nothing to reorder');
  } else {
    await draftDemo(api, reorder.rows('groups').first.rows('lines').first);
  }
  final lots = (await api.browse(
    BusinessView.inspections,
  )).rows('items').where((row) => row['status'] == 'PENDING').toList();
  for (final planned in [false, true]) {
    final lot = lots
        .where((row) => (row['plan_id'] != null) == planned)
        .firstOrNull;
    if (lot == null) {
      stdout.writeln('SKIPPED inspection, with a plan: $planned');
      continue;
    }
    final plan = await api.inspection(lot['id']);
    final readings = [
      for (final item in plan.rows('characteristics'))
        {
          'characteristicId': item['id'],
          if (item['kind'] == 'VARIABLE')
            'values': List.filled(
              item['sample_size'],
              ((item['lower_limit'] + item['upper_limit']) * 500).round() /
                  1000,
            )
          else
            'nonconforming': 0,
        },
    ];
    check(readings.isNotEmpty == planned, 'Inspection plan');
    final result = await api.inspect(lot['id'], {
      'result': 'PASSED',
      'notes': 'Smoke',
      if (planned) 'measurements': readings,
    }, commandKey());
    check(result['status'] == 'PASSED', 'Inspection');
  }

  final machine = (await api.machines())
      .rows('items')
      .firstWhere(
        (row) => row['status'] == 'IDLE' && row['open_downtime_id'] == null,
      )['id'];
  final work = await api.requestRepair({
    'machineId': machine,
    'title': 'Smoke repair',
    'description': '',
    'priority': 'NORMAL',
    'breakdown': false,
  }, commandKey());
  try {
    await api.repair(work['id'], 'approve', {}, commandKey());
    throw StateError('A requester approved their own maintenance work');
  } on ErpError catch (e) {
    check(e.status == 409 || e.status == 400 || e.status == 422, 'Approval');
  }
  await api.repair(work['id'], 'cancel', {'reason': 'Smoke'}, commandKey());

  final repairs = (await api.browse(BusinessView.maintenance)).rows('items');
  final open = repairs.firstWhere(
    (row) => row['status'] == 'IN_PROGRESS',
  )['id'];
  for (final (action, body) in <(String, Json)>[
    (
      'progress',
      {'findings': 'Oil dirty', 'actions': '', 'checklist': <Json>[]},
    ),
    ('labour', {'hours': 0.5, 'notes': 'Smoke'}),
    (
      'complete',
      {'findings': 'Oil dirty', 'actions': 'Replaced', 'checklist': <Json>[]},
    ),
  ]) {
    await api.repair(open, action, body, commandKey());
  }
  check(
    (await api.workOrder(open)).object('order')['status'] == 'COMPLETED',
    'Maintenance work',
  );
  final stop = await api.reportDowntime({
    'machineId': machine,
    'reason': 'NO_OPERATOR',
    'notes': 'Smoke',
  }, commandKey());
  final closed = await api.closeDowntime(stop['id'], {
    'notes': 'Back',
  }, commandKey());
  check(closed['status'] == 'CLOSED', 'Downtime');

  await plansDemo(api, machine, closed['id']);

  // A free work center with a ready operation, planned there or as an alternate.
  for (final center in (await api.workCenters()).rows('items')) {
    if (center['status'] != 'IDLE') continue;
    final ready = (await api.workQueue(
      center['id'],
    )).rows('items').where((row) => row['status'] == 'READY').firstOrNull;
    if (ready == null) continue;
    final id = ready['id'] as String;
    await api.operate(id, 'start', {
      'machineId': center['id'],
      'overrideReason': 'Smoke',
    }, commandKey());
    final running = (await api.operation(id)).object('operation');
    if (running['activity'] == 'SETUP') {
      await api.operate(id, 'setup-done', {}, commandKey());
    }
    await api.operate(id, 'pause', {'reason': 'Smoke'}, commandKey());
    await api.operate(id, 'resume', {'overrideReason': 'Smoke'}, commandKey());
    final key = commandKey();
    final part = {'goodQty': 10, 'scrapQty': 1, 'notes': 'Smoke scrap'};
    await api.operate(id, 'report', part, key);
    await api.operate(id, 'report', part, key);
    final reported = (await api.operation(id)).object('operation');
    check(reported['good_qty'] == 10, 'Report replay');
    final done = await api.operate(id, 'finish', {
      'goodQty': 0,
      'scrapQty': 0,
      'notes': '',
    }, commandKey());
    check(done['status'] == 'DONE', 'Operation');
    final planned = repairs.firstWhere(
      (row) => row['status'] == 'SCHEDULED',
    )['id'];
    try {
      await api.repair(planned, 'start', {}, commandKey());
      await api.repair(planned, 'progress', {
        'checklist': [
          {'index': 0, 'result': 'PASS'},
        ],
      }, commandKey());
      check(
        (await api.workOrder(planned)).rows('checklist').first['result'] ==
            'PASS',
        'Checklist',
      );
    } on ErpError catch (e) {
      stdout.writeln('Scheduled work was not started: ${e.message}');
    }
    stdout.writeln('Orders, quality, maintenance and shop floor passed');
    return;
  }
  throw StateError('No free work center with a ready operation');
}

Future<void> plansDemo(ErpApi api, String machine, String stop) async {
  final corrected = await api.correctDowntime(stop, {
    'reason': 'CHANGEOVER',
    'startedAt': '2026-01-05T08:00:00+05:30',
    'endedAt': '2026-01-05T09:00:00+05:30',
    'withdraw': false,
    'correctionReason': 'Smoke correction',
  }, commandKey());
  check(corrected['corrects_id'] == stop, 'Downtime correction');

  final today = DateTime.now()
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .split('T')
      .first;
  final plan = {
    'title': 'Smoke plan',
    'description': '',
    'checklist': ['Grease', 'Clean'],
    'intervalDays': 30,
    'intervalHours': 100,
    'nextDueDate': today,
    'priority': 'NORMAL',
  };
  final key = commandKey();
  final saved = await api.savePlan(null, {'machineId': machine, ...plan}, key);
  final again = await api.savePlan(null, {'machineId': machine, ...plan}, key);
  check(saved['id'] == again['id'], 'Plan replay');
  final id = saved['id'] as String;
  final read = (await api.plan(id)).object('plan');
  check((read['checklist'] as List).length == 2, 'Plan checklist');
  final reading = await api.readMeter(machine, {
    'reading': 900000,
    'notes': 'Smoke',
  }, commandKey());
  check(reading['plansDue'] is List, 'Meter reading');
  try {
    await api.readMeter(machine, {'reading': 1, 'notes': ''}, commandKey());
    throw StateError('The run-hour meter went backwards');
  } on ErpError catch (e) {
    check(e.status == 409, 'Meter order');
  }
  final made = (await api.generateWork(0, commandKey())).rows('created');
  check(made.isNotEmpty, 'Generated work');
  check(
    (await api.plan(id)).rows('orders').isNotEmpty,
    'Work order of the plan',
  );
  await api.savePlan(id, {...plan, 'active': false}, commandKey());
  final shown = (await api.browse(
    BusinessView.plans,
    openOnly: true,
  )).rows('items');
  check(shown.every((row) => row['id'] != id), 'Inactive plan');

  for (final kind in [ApprovalKind.adjustment, ApprovalKind.production]) {
    final waiting = (await api.pending(kind)).rows('items');
    check(waiting.isNotEmpty, 'A waiting ${kind.singular}');
    final target = waiting.first['id'] as String;
    await api.cancelDocument(kind, target, commandKey());
    final left = (await api.pending(kind)).rows('items');
    check(left.every((row) => row['id'] != target), 'Cancel ${kind.singular}');
  }
  stdout.writeln('Plans, meters, corrections and cancelling passed');
}

Future<void> draftDemo(ErpApi api, Json line) async {
  final draft = {
    'supplierId': (await api.browse(
      BusinessView.suppliers,
    )).rows('items').first['id'],
    'dueDate': line['expected_date'],
    'notes': 'Smoke',
    'lines': [
      {
        'itemId': line['item_id'],
        'quantity': line['suggested_purchase_quantity'],
        'unit': line['purchase_unit'],
        'unitCost': line['po_unit_cost'],
        'expectedDate': line['expected_date'],
      },
    ],
  };
  final key = commandKey();
  final order = await api.draftOrder(draft, key);
  check(
    (await api.draftOrder(draft, key))['id'] == order['id'],
    'Draft order replay',
  );
  await api.submitOrder(order['id'], commandKey());
  check(
    (await api.order(order['id'])).object('order')['status'] != 'DRAFT',
    'Submit order',
  );
}
