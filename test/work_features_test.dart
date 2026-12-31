import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/approvals/approvals.dart';
import 'package:dexlanka_pro/erp/features/home/attention.dart';
import 'package:dexlanka_pro/erp/features/maintenance/plan.dart';
import 'package:dexlanka_pro/erp/features/maintenance/work_order.dart';
import 'package:dexlanka_pro/erp/features/production/shop_floor.dart';
import 'package:dexlanka_pro/erp/features/purchasing/draft_order.dart';
import 'package:dexlanka_pro/erp/features/quality/inspection.dart';
import 'package:dexlanka_pro/erp/features/reports/business.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi, tap;
import 'workspace_features_test.dart' show show;

class WorkApi extends TestApi {
  final sent = <(String, Json)>[];
  final keys = <String>[];
  ErpError? failure;
  String status = 'IN_PROGRESS';
  Json? seenBranch;
  bool? onlyOpen;

  Future<Json> _reply(String action, Json body, String key) async {
    keys.add(key);
    if (failure != null) throw failure!;
    sent.add((action, body));
    return {'id': 'x1', 'status': body['result'] ?? 'DONE'};
  }

  @override
  Future<Json> draftOrder(Json body, String key) => _reply('draft', body, key);
  @override
  Future<Json> inspect(String id, Json body, String key) =>
      _reply('inspect', body, key);
  @override
  Future<Json> repair(String id, String action, Json body, String key) =>
      _reply(action, body, key);
  @override
  Future<Json> technicians() async => {
    'items': [
      {'id': 't1', 'name': 'Kasun'},
    ],
  };
  @override
  Future<Json> spareParts() async => {
    'items': [
      {'id': 'p1', 'name': 'Seal', 'available': 3, 'uom': 'pcs'},
      {'id': 'p2', 'name': 'Motor', 'available': 0, 'uom': 'pcs'},
    ],
  };
  List<Json> listed = [];
  @override
  Future<Json> machines() async => {
    'items': [
      {'id': 'm1', 'code': 'IM-01', 'name': 'Moulder', 'status': 'RUNNING'},
    ],
  };
  @override
  Future<Json> plan(String id) async => {
    'plan': {
      'id': id,
      'number': 'PM-1',
      'machine': 'IM-01',
      'title': 'Monthly service',
      'checklist': ['Grease', 'Clean'],
      'interval_days': 30,
      'interval_hours': 250.5,
      'estimated_hours': 2,
      'priority': 'HIGH',
      'next_due_date': '2030-02-01',
      'active': true,
    },
  };
  @override
  Future<Json> savePlan(String? id, Json body, String key) =>
      _reply('plan/$id', body, key);
  @override
  Future<Json> correctDowntime(String id, Json body, String key) =>
      _reply('correct/$id', body, key);
  @override
  Future<Json> readMeter(String machineId, Json body, String key) async {
    await _reply('meter/$machineId', body, key);
    return {
      'machineId': machineId,
      'plansDue': ['PM-1'],
    };
  }

  @override
  Future<Json> generateWork(int days, String key) async {
    await _reply('generate', {'days': days}, key);
    return {
      'created': [<String, dynamic>{}],
    };
  }

  @override
  Future<Json> pending(ApprovalKind kind) async => {
    'items': [
      if (kind == ApprovalKind.production)
        {'id': 'o1', 'number': 'MO-1', 'created_by': me['id']},
    ],
  };
  @override
  Future<Json> policies() async => {'items': <Json>[]};
  @override
  Future<void> cancelDocument(ApprovalKind kind, String id, String key) =>
      _reply('${kind.name}/$id', const {}, key);

  @override
  Future<Json> operate(String id, String action, Json body, String key) =>
      _reply(action, body, key);

  @override
  Future<Json> inspection(String id) async => {
    'inspection': {'id': id, 'item': 'Bottle', 'status': 'PENDING'},
    'characteristics': [
      {
        'id': 'c1',
        'name': 'Weight',
        'kind': 'VARIABLE',
        'sample_size': 2,
        'lower_limit': 20,
        'upper_limit': 22,
      },
    ],
  };

  @override
  Future<Json> workOrder(String id) async => {
    'order': {
      'id': id,
      'title': 'Oil change',
      'status': status,
      'requested_by': me['id'],
      'scheduled_start': '2030-01-02T02:30:00Z',
      'scheduled_end': '2030-01-02T05:00:00Z',
    },
    'checklist': [
      {'task': 'Drain oil', 'result': null, 'note': ''},
      {'task': 'Check belt', 'result': 'PASS', 'note': 'From the web'},
    ],
    'parts': [
      {
        'id': 'm1',
        'kind': 'ISSUE',
        'item': 'Seal',
        'lot': 'L1',
        'quantity': 2,
        'returnable': 1,
        'uom': 'pcs',
      },
    ],
    'labour': <Json>[],
  };

  @override
  Future<Json> operation(String id) async => {
    'order': {'number': 'MO-1', 'product': 'Preform'},
    'operation': {
      'id': id,
      'name': 'Mould',
      'seq': 10,
      'status': status,
      'activity': 'RUN',
      'good_qty': 0,
      'scrap_qty': 0,
    },
  };

  @override
  Future<Json> branches() async => {
    'branches': [
      for (final name in ['Nugegoda', 'Maharagama'])
        {'id': name, 'name': name, 'active': true},
    ],
  };

  @override
  Future<Json> browse(
    BusinessView view, {
    String search = '',
    String? cursor,
    String? from,
    String? to,
    Json? branch,
    bool openOnly = false,
  }) async {
    seenBranch = branch;
    onlyOpen = openOnly;
    return {view.collection: listed};
  }
}

Access factory(WorkApi api, [String role = 'ADMIN']) => Access({
  ...api.me,
  'role': role,
  'warehouseScoped': false,
  'entitlements': {
    'modules': ['MANUFACTURING', 'MAINTENANCE', 'QUALITY'],
  },
});

Future<void> type(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

/// The dialog's button, over a page button with the same words.
Future<void> accept(WidgetTester tester, String text) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, text),
    ),
  );
  await tester.pumpAndSettle();
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 6000);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a draft order merges an item short in two warehouses', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi()..failure = const ErpError('Timed out');
    Json line(String key, num amount) => {
      'key': key,
      'item_id': 'flour',
      'name': 'Flour $key',
      'suggested_purchase_quantity': amount,
      'purchase_unit': 'kg',
      'po_unit_cost': 100,
    };
    await show(
      tester,
      DraftOrderPage(api, api.me, {
        'supplier_id': 's1',
        'supplier': 'Mill',
        'lines': [line('A', 5), line('B', 7.5)],
      }, '2026-12-31'),
    );
    await tap(tester, 'Create draft order');
    expect(find.textContaining('could not be confirmed'), findsOneWidget);
    api.failure = null;
    await tap(tester, 'Create draft order');
    // The retry of an unsure command carries the same key.
    expect(api.keys.toSet(), hasLength(1));
    final lines = api.sent.single.$2['lines'] as List;
    expect(lines.single['quantity'], 12.5);
    expect(api.sent.single.$2['supplierId'], 's1');
  });

  testWidgets('an inspection needs every reading and a note', (tester) async {
    final api = WorkApi();
    await show(tester, InspectionPage(api, 'i1'));
    await tap(tester, 'Pass');
    expect(find.text('Enter every reading of the plan.'), findsOneWidget);
    await type(tester, '1', '21');
    await type(tester, '2', '23.5');
    expect(find.textContaining('Outside the limits'), findsOneWidget);
    await type(tester, 'Explanation', 'Scale drift');
    await type(tester, 'Notes (required)', 'Checked');
    await tap(tester, 'Pass');
    await accept(tester, 'Pass');
    final body = api.sent.single.$2;
    expect(body['result'], 'PASSED');
    expect(body['measurements'], [
      {
        'characteristicId': 'c1',
        'values': [21, 23.5],
        'note': 'Scale drift',
      },
    ]);
  });

  testWidgets('work completes only with findings and every result', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi();
    await show(tester, WorkOrderPage(api, factory(api), 'w1'));
    await type(tester, 'What you found', 'Dirty oil');
    await tap(tester, 'Complete work');
    expect(
      find.text('Record a result for every checklist item.'),
      findsOneWidget,
    );
    expect(api.sent, isEmpty);
    await tap(tester, 'Drain oil');
    await tester.tap(find.text('Passed').last);
    await tester.pumpAndSettle();
    await tap(tester, 'Complete work');
    await accept(tester, 'Complete');
    expect(api.sent.single.$1, 'complete');
    expect(api.sent.single.$2['checklist'], [
      {'index': 0, 'result': 'PASS', 'note': ''},
    ]);
  });

  testWidgets('saved progress leaves other checklist notes alone', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi();
    await show(tester, WorkOrderPage(api, factory(api), 'w1'));
    await tap(tester, 'Save progress');
    expect(api.sent.single.$2['checklist'], isEmpty);
    expect(find.text('From the web'), findsOneWidget);
  });

  testWidgets('a planner schedules and a technician moves spare parts', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi()..status = 'APPROVED';
    await show(tester, WorkOrderPage(api, factory(api), 'w1'));
    await tap(tester, 'Schedule work');
    // Shown in the ERP's time zone.
    expect(find.textContaining('2030-01-02 08:00'), findsWidgets);
    await tester.tap(find.text('Technician'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kasun').last);
    await tester.pumpAndSettle();
    await accept(tester, 'Save schedule');
    expect(api.sent.last.$1, 'schedule');
    expect(api.sent.last.$2, {
      'scheduledStart': '2030-01-02T02:30:00Z',
      'scheduledEnd': '2030-01-02T05:00:00Z',
      'assigneeId': 't1',
    });

    await tap(tester, 'Issue a spare part');
    await tester.tap(find.text('Spare part'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Motor'), findsNothing);
    await tester.tap(find.textContaining('Seal (3').last);
    await tester.pumpAndSettle();
    await type(tester, 'Quantity', '2');
    await accept(tester, 'Issue part');
    expect(api.sent.last.$1, 'parts');
    expect(api.sent.last.$2, {'itemId': 'p1', 'quantity': 2, 'notes': ''});

    await tap(tester, 'Return unused parts');
    await accept(tester, 'Return');
    expect(api.sent.last.$1, 'parts/m1/return');
    expect(api.sent.last.$2, {'quantity': 1, 'notes': ''});
  });

  testWidgets('a planner adds a maintenance plan and changes one', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi();
    await show(tester, PlanPage(api));
    await tap(tester, 'Save plan');
    expect(find.text('Choose a machine.'), findsOneWidget);
    expect(api.sent, isEmpty);
    await tester.pumpWidget(const SizedBox());

    await show(tester, PlanPage(api, id: 'p1'));
    await type(tester, 'Checklist', 'Grease\n\n Clean filter ');
    await tap(tester, 'Active');
    await tap(tester, 'Save plan');
    expect(api.sent.single.$1, 'plan/p1');
    expect(api.sent.single.$2, {
      'title': 'Monthly service',
      'description': '',
      'checklist': ['Grease', 'Clean filter'],
      'intervalDays': 30,
      'intervalHours': 250.5,
      'estimatedHours': 2,
      'nextDueDate': '2030-02-01',
      'priority': 'HIGH',
      'active': false,
    });
  });

  testWidgets('due plans become work orders', (tester) async {
    final api = WorkApi();
    await show(tester, BusinessPage(api, factory(api), BusinessView.plans));
    expect(api.onlyOpen, isTrue);
    await tester.tap(find.byTooltip('Create due work'));
    await tester.pumpAndSettle();
    await accept(tester, 'Create work');
    expect(api.sent.single.$2, {'days': 7});
    expect(find.text('Work orders created: 1'), findsOneWidget);
  });

  testWidgets('a planner corrects closed downtime, others cannot', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi()
      ..listed = [
        {
          'id': 'd1',
          'number': 'DT-1',
          'machine': 'IM-01',
          'status': 'CLOSED',
          'reason': 'BREAKDOWN',
          'planned': false,
          'started_at': '2026-12-01T02:00:00Z',
          'ended_at': '2026-12-01T03:00:00Z',
        },
      ];
    await show(tester, BusinessPage(api, factory(api), BusinessView.downtime));
    await tap(tester, 'DT-1');
    await tap(tester, 'Correct downtime');
    await accept(tester, 'Save correction');
    expect(find.textContaining('Fill in'), findsOneWidget);
    await type(tester, 'Why it is corrected', 'Wrong machine stop');
    await accept(tester, 'Save correction');
    expect(api.sent.single.$1, 'correct/d1');
    expect(api.sent.single.$2, {
      'reason': 'BREAKDOWN',
      'planned': false,
      'startedAt': '2026-12-01T02:00:00Z',
      'endedAt': '2026-12-01T03:00:00Z',
      'withdraw': false,
      'correctionReason': 'Wrong machine stop',
    });

    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      BusinessPage(api, factory(api, 'OPERATOR'), BusinessView.downtime),
    );
    await tap(tester, 'DT-1');
    expect(find.text('Correct downtime'), findsNothing);
  });

  testWidgets('a meter reading says which service it makes due', (
    tester,
  ) async {
    final api = WorkApi()
      ..listed = [
        {'id': 'm1', 'code': 'IM-01', 'name': 'Moulder', 'status': 'RUNNING'},
      ];
    await show(
      tester,
      BusinessPage(api, factory(api, 'OPERATOR'), BusinessView.machines),
    );
    await tap(tester, 'Moulder');
    await tap(tester, 'Record meter reading');
    await type(tester, 'Run hours', '1250.5');
    await accept(tester, 'Save reading');
    expect(api.sent.single.$1, 'meter/m1');
    expect(api.sent.single.$2, {'reading': 1250.5, 'notes': ''});
    expect(find.textContaining('PM-1'), findsOneWidget);
  });

  testWidgets('the creator may cancel a waiting order but not approve it', (
    tester,
  ) async {
    tall(tester);
    final api = WorkApi();
    await show(tester, ApprovalsPage(api, factory(api, 'PLANNER')));
    expect(find.text('Approve'), findsNothing);
    await tap(tester, 'Cancel this manufacturing order');
    await accept(tester, 'Cancel it');
    expect(api.sent.single.$1, 'production/o1');
  });

  testWidgets('a requester cannot approve their own maintenance work', (
    tester,
  ) async {
    final api = WorkApi()..status = 'REQUESTED';
    await show(tester, WorkOrderPage(api, factory(api), 'w1'));
    expect(find.text('Approve work'), findsNothing);
    expect(find.textContaining('Another planner'), findsOneWidget);
  });

  testWidgets('scrap needs a reason and a viewer gets no actions', (
    tester,
  ) async {
    final api = WorkApi();
    await show(tester, OperationPage(api, factory(api), 'o1', machineId: 'm1'));
    await tap(tester, 'Report quantity');
    await type(tester, 'Scrap quantity', '2');
    await accept(tester, 'Report');
    expect(find.text('Give a reason for the scrap.'), findsOneWidget);
    await type(tester, 'Notes (required for scrap)', 'Short shot');
    await accept(tester, 'Report');
    expect(api.sent.single.$2, {
      'goodQty': 0,
      'scrapQty': 2,
      'notes': 'Short shot',
    });
    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      OperationPage(api, factory(api, 'VIEWER'), 'o1', machineId: 'm1'),
    );
    expect(find.text('Report quantity'), findsNothing);
  });

  testWidgets('till sales can be narrowed to one branch', (tester) async {
    final api = WorkApi();
    await show(
      tester,
      BusinessPage(api, Access(api.me), BusinessView.tillSales),
    );
    await tap(tester, 'All branches');
    await tester.tap(find.text('Maharagama').last);
    await tester.pumpAndSettle();
    expect(api.seenBranch?['id'], 'Maharagama');
  });

  testWidgets('inspections start with the open ones', (tester) async {
    final api = WorkApi();
    await show(
      tester,
      BusinessPage(api, factory(api), BusinessView.inspections),
    );
    expect(api.onlyOpen, isTrue);
    await tap(tester, 'All');
    expect(api.onlyOpen, isFalse);
  });

  test('later alert groups follow their own rules', () {
    final state = <String, dynamic>{
      'licence': {'state': 'VALID', 'expiringSoon': true},
      'period_close': {'closed': false, 'blocking': 1, 'required_open': 2},
      'purchases': [
        {'status': 'APPROVED', 'due_date': '2020-01-01'},
        {'status': 'RECEIVED', 'due_date': '2020-01-01'},
      ],
      'waste': {
        'leftovers': {'due': true, 'lots': 4},
      },
      'shop_servers': [
        {'status': 'PAIRED', 'connectivity': 'OFFLINE'},
        {'status': 'REVOKED', 'connectivity': 'OFFLINE'},
      ],
    };
    List<(String, int)> found(String role) => [
      for (final n in notices(state, role)) (n.title, n.count),
    ];
    expect(found('ADMIN'), [
      ('Licence expires soon', 1),
      ('Shop servers offline', 1),
      ('Items blocking the period close', 3),
      ('Leftover lots to record', 4),
      ('Supplier deliveries late', 1),
    ]);
    expect(
      found('FINANCE').map((n) => n.$1),
      isNot(contains('Leftover lots to record')),
    );
  });
}
