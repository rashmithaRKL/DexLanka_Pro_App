import 'package:atlas_erp/erp/core/api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi, signIn, tap;

class ApprovalsApi extends TestApi {
  final decided = <(ApprovalKind, String, bool, String)>[];
  final keys = <String>[];
  ErpError? failure;
  ApprovalKind? broken;
  bool own = false;

  @override
  Json get me => {
    ...super.me,
    'entitlements': {
      'modules': ['INVENTORY', 'POS', 'FINANCE', 'WORKFORCE'],
    },
  };

  @override
  Future<Json> pending(ApprovalKind kind) async {
    if (kind == broken) throw const ErpError('List unavailable', 500);
    final open = !decided.any((d) => d.$1 == kind);
    return {
      'items': [
        if (kind == ApprovalKind.payment && open)
          {
            'id': 'p1',
            'number': 'PAY-1',
            'supplier': 'EcoPack',
            'amount': 87910,
            'method': 'CHEQUE',
            'payment_date': '2026-12-31',
            'created_by': own ? 'me' : 'other',
            'company_id': 'North',
          },
        if (kind == ApprovalKind.leave && open)
          {
            'id': 'l1',
            'name': 'Kasun',
            'type_name': 'Annual leave',
            'days': 1.5,
            'start_date': '2027-01-07',
            'end_date': '2027-01-08',
            'can_decide': true,
          },
      ],
    };
  }

  @override
  Future<void> decide(
    ApprovalKind kind,
    String id, {
    required bool approve,
    required String note,
    required String key,
  }) async {
    keys.add(key);
    if (failure != null) throw failure!;
    decided.add((kind, id, approve, note));
  }

  @override
  Future<Json> receipts({String search = '', String? before}) async => {
    'items': [
      {
        'id': 's1',
        'number': 'FC-10',
        'status': 'COMPLETED',
        'total_amount': 1440,
      },
    ],
  };

  @override
  Future<Json> receipt(String id) async => {
    'sale': {
      'id': id,
      'number': 'FC-10',
      'status': 'COMPLETED',
      'total_amount': 1440,
      'tax_amount': 0,
    },
    'lines': [
      {
        'description': 'Sandwich loaf',
        'quantity': 2,
        'unit': 'pcs',
        'unit_price': 720,
        'gross_amount': 1440,
        'returned_quantity': 1,
      },
    ],
    'tenders': [
      {'name': 'LankaQR', 'amount': 1440},
    ],
    'returns': [],
  };
}

Future<void> open(WidgetTester tester, ApprovalsApi api) async {
  await signIn(tester, api);
  await tester.ensureVisible(find.text('Payments, write-offs and staff'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('approve asks first, then the document leaves the list', (
    tester,
  ) async {
    final api = ApprovalsApi();
    await open(tester, api);
    expect(find.text('2 waiting for a decision'), findsOneWidget);
    await tap(tester, 'Payments, write-offs and staff');
    expect(find.text('LKR 87,910.00'), findsOneWidget);
    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('posts this to the ledger'), findsOneWidget);
    await tap(tester, 'Go back');
    expect(api.keys, isEmpty);
    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();
    await tap(tester, 'Approve');
    expect(api.decided, [(ApprovalKind.payment, 'p1', true, '')]);
    expect(find.text('LKR 87,910.00'), findsNothing);
  });

  testWidgets('declining needs a reason and an unsure retry keeps its key', (
    tester,
  ) async {
    final api = ApprovalsApi()..failure = const ErpError('Timed out');
    await open(tester, api);
    await tap(tester, 'Payments, write-offs and staff');
    Future<void> reject() async {
      await tester.scrollUntilVisible(
        find.text('Reject'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Reject');
      await tester.enterText(find.byType(TextField), 'No');
      await tester.pump();
      await tap(tester, 'Reject');
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Peak season');
      await tester.pump();
      await tap(tester, 'Reject');
    }

    await reject();
    expect(find.textContaining('could not be confirmed'), findsOneWidget);
    api.failure = null;
    await reject();
    expect(api.keys, hasLength(2));
    expect(api.keys.toSet(), hasLength(1));
    expect(api.decided, [(ApprovalKind.leave, 'l1', false, 'Peak season')]);
  });

  testWidgets('own documents have no buttons and a failed list is reported', (
    tester,
  ) async {
    final api = ApprovalsApi()
      ..own = true
      ..broken = ApprovalKind.customerWriteOff;
    await open(tester, api);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await tap(tester, 'Payments, write-offs and staff');
    expect(find.textContaining('different authorized person'), findsOneWidget);
    expect(find.text('List unavailable'), findsOneWidget);
  });

  testWidgets('a receipt opens with its lines and payments', (tester) async {
    await signIn(tester, ApprovalsApi());
    await tap(tester, 'Sales');
    await tap(tester, 'FC-10');
    expect(find.text('Sandwich loaf'), findsOneWidget);
    expect(find.text('1 returned'), findsOneWidget);
    expect(find.text('LankaQR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('decisions follow plan, role, policy and independence', () {
    final api = ApprovalsApi();
    addTearDown(api.close);
    final user = api.me;
    final access = Access(user);
    const pay = ApprovalKind.payment;
    final row = {'created_by': 'other', 'company_id': 'North'};
    expect(access.mayDecide(pay, row, []), isTrue);
    for (final field in ['created_by', 'submitted_by', 'updated_by']) {
      expect(access.mayDecide(pay, {...row, field: 'me'}, []), isFalse);
    }
    expect(access.mayDecide(pay, {...row, 'company_id': 'x'}, []), isFalse);
    expect(access.mayDecide(ApprovalKind.leave, row, []), isFalse);
    user['role'] = 'FINANCE';
    expect(access.canDecide(ApprovalKind.leave), isFalse);
    expect(access.mayDecide(pay, row, []), isFalse);
    expect(
      access.mayDecide(pay, row, [
        {
          'documentType': 'SUPPLIER_PAYMENT',
          'approverRoles': ['FINANCE'],
        },
      ]),
      isTrue,
    );
    user['role'] = 'HR';
    expect(access.canDecide(pay), isFalse);
    expect(access.canDecide(ApprovalKind.timesheet), isTrue);
    user['role'] = 'CASHIER';
    expect(ApprovalKind.values.any(access.canDecide), isFalse);
    expect(access.canBrowse(BusinessView.sessions), isFalse);
  });
}
