import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/home/attention.dart';
import 'package:dexlanka_pro/erp/features/reports/business.dart';
import 'package:dexlanka_pro/erp/features/reports/detail.dart';
import 'package:dexlanka_pro/erp/features/sales/till_session.dart';
import 'package:dexlanka_pro/erp/features/staff/my_time.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi, tap;

class FeatureApi extends TestApi {
  final keys = <String>[];
  final reviews = <Json>[];
  final periods = <(String?, String?)>[];
  Json? entry;
  bool linked = true;
  ErpError? failure;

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
    periods.add((from, to));
    return {
      view.collection: [
        {'id': 'r1', 'number': 'SO-1', 'customer': 'Ceylon', 'name': 'Any'},
      ],
    };
  }

  @override
  Future<Json> detail(BusinessView view, String id) async =>
      view == BusinessView.sessions
      ? {
          'can_review': reviews.isEmpty,
          'session': {
            'id': id,
            'number': 'FRONT-1',
            'status': reviews.isEmpty ? 'REVIEW' : 'CLOSED',
            'cashier': 'Ishara',
            'expected_cash': 6184,
            'counted_cash': 5000,
            'variance': -1184,
          },
          'sales': {'completed': 3, 'voided': 0, 'total_amount': 900},
          'cash': {'cash_in': 0, 'cash_out': 0},
          'methods': [
            {'name': 'Cash', 'net': 900},
          ],
        }
      : {
          'order': {
            'id': id,
            'number': 'SO-1',
            'status': 'CONFIRMED',
            'customer': 'Ceylon',
            'total': 1200,
          },
          'lines': [
            {
              'product': 'Bottle',
              'quantity': 20,
              'unit': 'pcs',
              'line_total': 1200,
              'delivered': 5,
              'outstanding': 15,
              'uom': 'pcs',
            },
          ],
        };

  @override
  Future<void> reviewSession(String id, Json body, String key) async {
    keys.add(key);
    if (failure != null) throw failure!;
    reviews.add(body);
  }

  @override
  Future<Json> myWork() async => linked
      ? {
          'employee': {
            'id': 'e1',
            'name': 'Kasun Silva',
            'position': 'Operator',
            'department': 'Production',
            'balances': [
              {
                'leave_type_id': 'annual',
                'name': 'Annual leave',
                'remaining': 12,
                'allowance': 14,
              },
            ],
          },
          'open_entry': entry,
          'requests': [
            {
              'id': 'v1',
              'type_name': 'Annual leave',
              'days': 2,
              'status': 'PENDING',
            },
            {
              'id': 'v2',
              'type_name': 'Annual leave',
              'days': 1,
              'status': 'REJECTED',
            },
          ],
        }
      : {'employee': null};

  @override
  Future<Json> timesheet(String employeeId, String week) async => {
    'days': [],
    'totals': {
      'attended_minutes': 450,
      'overtime_minutes': 0,
      'open': entry != null,
    },
    'timesheet': null,
  };

  @override
  Future<Json> clockIn(String key) async {
    keys.add(key);
    if (failure != null) throw failure!;
    entry = {'id': 'c1', 'clock_in': '2026-12-31T03:00:00Z'};
    return {'id': 'c1'};
  }

  @override
  Future<Json> clockOut(String id, int breakMinutes, String key) async {
    keys.add(key);
    entry = null;
    return {'id': id};
  }
}

Future<void> show(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    MaterialApp(theme: buildAppTheme(DexColors.light), home: page),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('whole quantities lose the trailing zero', () {
    expect({'q': 2000.0}.label('q'), '2000');
    expect({'q': 1.5}.label('q'), '1.5');
  });
  test('notices follow the snapshot and skip hidden sections', () {
    expect(notices({'metrics': <String, dynamic>{}}, 'ADMIN'), isEmpty);
    final found = notices({
      'metrics': {'overdue': 2, 'pending_qc': 0},
      'backups': {'backup_overdue': true, 'last_failed': true},
      'mrp': [
        {'shortage': 5},
        {'shortage': 0},
      ],
      'waste': {
        'expiring': {'lots': 5, 'expired_lots': 2},
      },
      'pos': null,
    }, 'ADMIN');
    expect(found.map((n) => (n.title, n.count)), [
      ('Backup overdue', 1),
      ('Overdue manufacturing orders', 2),
      ('Lots past expiry', 2),
      ('Lots near expiry', 3),
      ('Materials running short', 1),
    ]);
  });

  testWidgets('a notice opens its list only when the role may see it', (
    tester,
  ) async {
    final api = FeatureApi();
    final found = notices({
      'metrics': {'overdue': 2},
      'pos': {'review_sessions': 1},
    }, 'ADMIN');
    await show(tester, AttentionPage(api, Access(api.me), found));
    // The sample plan has the till but no factory.
    await tap(tester, 'Overdue manufacturing orders');
    expect(find.byType(BusinessPage), findsNothing);
    await tap(tester, 'Till shifts to review');
    expect(find.byType(BusinessPage), findsOneWidget);
  });

  testWidgets('chosen dates are sent and can be cleared', (tester) async {
    final api = FeatureApi();
    await show(
      tester,
      BusinessPage(api, Access(api.me), BusinessView.tillSales),
    );
    expect(api.periods.last, (null, null));
    await tap(tester, 'Choose dates');
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '12/01/2025');
    await tester.enterText(find.byType(TextField).last, '12/07/2025');
    await tap(tester, 'OK');
    expect(api.periods.last, ('2025-12-01', '2025-12-07'));
    await tester.tap(find.byTooltip('Clear dates'));
    await tester.pumpAndSettle();
    expect(api.periods.last, (null, null));
  });

  testWidgets('a sales order opens with its lines', (tester) async {
    final api = FeatureApi();
    await show(tester, DetailPage(api, api.me, BusinessView.sales, 'r1'));
    expect(find.text('SO-1'), findsOneWidget);
    expect(find.textContaining('15 pcs to go'), findsOneWidget);
  });

  testWidgets('a till review needs a note and keeps its key when unsure', (
    tester,
  ) async {
    final api = FeatureApi()..failure = const ErpError('down', 503);
    await show(tester, TillSessionPage(api, api.me, 's1'));
    Future<void> send() async {
      await tester.scrollUntilVisible(
        find.text('Review cash difference'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Review cash difference');
      final close = find.widgetWithText(FilledButton, 'Close shift');
      expect(tester.widget<FilledButton>(close).onPressed, isNull);
      await tester.enterText(find.byType(TextField).first, '6184.00');
      await tester.enterText(find.byType(TextField).last, 'Counted again');
      await tester.pumpAndSettle();
      await tap(tester, 'Close shift');
    }

    await send();
    expect(find.textContaining('could not be confirmed'), findsOneWidget);
    api.failure = null;
    await send();
    expect(api.keys.toSet(), hasLength(1));
    expect(api.reviews.single, {
      'note': 'Counted again',
      'recountedCash': '6184.00',
    });
    expect(find.text('Review cash difference'), findsNothing);
  });

  testWidgets('clock in retries one command and a new shift gets a new one', (
    tester,
  ) async {
    final api = FeatureApi()..failure = const ErpError('down', 503);
    await show(tester, MyTimePage(api));
    Future<void> press(String label) async {
      await tap(tester, label);
      await tester.tap(find.widgetWithText(FilledButton, label).last);
      await tester.pumpAndSettle();
    }

    await press('Clock in');
    api.failure = null;
    await press('Clock in');
    expect(api.keys.toSet(), hasLength(1));
    expect(find.textContaining('Clocked in since'), findsOneWidget);
    await press('Clock out');
    await press('Clock in');
    expect(api.keys.toSet(), hasLength(3));
  });

  testWidgets('only open leave can be cancelled', (tester) async {
    await show(tester, MyTimePage(FeatureApi()));
    await tester.scrollUntilVisible(
      find.text('LEAVE REQUESTS'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
  });

  testWidgets('an unlinked account is told what to do', (tester) async {
    await show(tester, MyTimePage(FeatureApi()..linked = false));
    expect(find.textContaining('not linked to an employee'), findsOneWidget);
  });
}
