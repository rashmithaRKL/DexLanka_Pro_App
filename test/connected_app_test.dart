import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/session/connected_app.dart';
import 'package:dexlanka_pro/erp/features/pos/till_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class TestApi extends ErpApi {
  bool mfa = false;
  bool setup = false;
  bool temporary = false;
  final changes = <(String, String)>[];
  bool scoped = false;
  bool approved = false;
  bool signedOut = false;
  int reads = 0;
  String company = 'North';
  String query = '';
  String? approvalKey;
  Json get me => {
    'id': 'me',
    'role': 'ADMIN',
    'kind': 'TENANT',
    'name': 'Lake Owner',
    'email': 'tester@example.test',
    'mfaSetupRequired': setup,
    'mustChangePassword': temporary,
    'warehouseScoped': scoped,
    'tenant': {'id': 't', 'name': 'Lake Stores', 'currency': 'LKR'},
    'company': {'name': company, 'id': company},
    'companies': [
      for (final v in ['North', 'South']) {'name': v, 'id': v},
    ],
    'entitlements': {
      'modules': ['INVENTORY', 'POS', 'SALES_PROCUREMENT'],
    },
  };
  Json get po => {
    'id': '42',
    'number': 'PO-42',
    'supplier': 'Alpine',
    'status': approved ? 'APPROVED' : 'SUBMITTED',
    'created_by': 'someone',
    'submitted_by': 'someone',
    'total': 500,
    'company_id': company,
  };
  @override
  Future<Json> login(String email, String password) async => {
    'authenticated': true,
    'mfaRequired': mfa,
  };
  @override
  Future<Json> changePassword(String current, String next, String key) async {
    changes.add((current, next));
    if (current != 'temporary') throw const ErpError('Incorrect', 409);
    temporary = false;
    return {'status': 'CHANGED'};
  }

  @override
  Future<Json> verify(String code) async {
    if (code != '123456') throw const ErpError('Incorrect code', 409);
    return {'authenticated': true};
  }

  @override
  Future<Json> identity() async => me;
  @override
  Future<Json> switchTo(String scope, String id) async {
    company = id;
    return me;
  }

  @override
  Future<Json> state() async {
    reads++;
    return {
      'metrics': {'pending_qc': 5},
      'items': [
        {
          'sku': 'S1',
          'name': 'Rice',
          'available': 2,
          'reorder_level': 3,
          'uom': 'kg',
        },
      ],
    };
  }

  @override
  Future<Json> sales(String from, String to) async => {
    'days': [
      {'business_date': to, 'receipts': 1, 'net_sales': 400},
      {'business_date': to, 'receipts': 2, 'net_sales': -50},
    ],
  };
  @override
  Future<Json> orders({
    String search = '',
    String? before,
    String status = 'all',
  }) async => {
    'total': 1,
    'items': [po],
  };
  @override
  Future<Json> order(String id) async => {
    'order': po,
    'lines': [
      {
        'item': 'Beans',
        'quantity': 5,
        'unit': 'kg',
        'unit_cost': 100,
        'line_total': 500,
      },
    ],
  };
  @override
  Future<void> approve(String id, String key) async {
    approvalKey = key;
    approved = true;
  }

  @override
  Future<Json> lots({String search = '', String? before}) async {
    query = search;
    return {
      'items': [
        {
          'sku': 'S1',
          'item': 'Rice',
          'number': before ?? 'LOT-1',
          'quantity': 3,
          'reserved': 1,
          'available': 2,
          'uom': 'kg',
        },
      ],
      if (before == null) 'next': 'LOT-2',
    };
  }

  @override
  Future<void> logout() async {
    signedOut = true;
    close();
  }
}

class CashierApi extends TestApi {
  @override
  Json get me => {
    ...super.me,
    'role': 'CASHIER',
    'entitlements': {
      'modules': ['POS', 'INVENTORY', 'WORKFORCE'],
    },
  };
  @override
  Future<Json> state() async => {'purchases': <Json>[]};
}

Future<void> tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> signIn(WidgetTester tester, TestApi api) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  var created = false;
  await tester.pumpWidget(
    ConnectedApp(
      createClient: () {
        if (created) return TestApi();
        created = true;
        return api;
      },
    ),
  );
  await tester.enterText(find.byType(TextField).first, 'tester@example.test');
  await tester.enterText(find.byType(TextField).last, 'fake password');
  await tap(tester, 'Continue');
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('the phone may save the password before a code is asked', (
    tester,
  ) async {
    await signIn(tester, TestApi()..mfa = true);
    expect(
      tester.testTextInput.log.where(
        (call) =>
            call.method == 'TextInput.finishAutofillContext' &&
            call.arguments == true,
      ),
      hasLength(1),
    );
  });

  testWidgets(
    'MFA, sales totals, low stock drill down, pagination and logout',
    (tester) async {
      final api = TestApi()..mfa = true;
      await signIn(tester, api);
      expect(api.reads, 0);
      await tester.enterText(find.byType(TextField), 'bad');
      await tap(tester, 'Verify');
      expect(find.text('Incorrect code'), findsOneWidget);
      expect(api.reads, 0);
      await tester.enterText(find.byType(TextField), '123456');
      await tap(tester, 'Verify');
      expect(find.text('LKR 350.00'), findsOneWidget);
      await tester.ensureVisible(find.text('Rice'));
      await tester.pumpAndSettle();
      await tap(tester, 'Rice');
      expect(api.query, 'S1');
      await tap(tester, 'Load more');
      expect(find.textContaining('LOT-2'), findsOneWidget);
      await tap(tester, 'Account');
      await tester.scrollUntilVisible(
        find.text('Sign out'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, 'Sign out');
      expect(api.signedOut, isTrue);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('North'), findsNothing);
    },
  );
  testWidgets(
    'purchase review requires confirmation and reloads after approval',
    (tester) async {
      final api = TestApi();
      await signIn(tester, api);
      await tap(tester, 'Awaiting approval');
      await tap(tester, 'Alpine');
      expect(find.text('Beans'), findsOneWidget);
      await tap(tester, 'Approve order');
      await tap(tester, 'Cancel');
      expect(api.approved, isFalse);
      await tap(tester, 'Approve order');
      await tap(tester, 'Approve');
      expect(api.approvalKey, isNotEmpty);
      expect(find.text('APPROVED'), findsOneWidget);
    },
  );
  testWidgets('Back returns to Home before leaving the app', (tester) async {
    await signIn(tester, TestApi());
    await tap(tester, 'Stock');
    expect(find.text('Overview'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsOneWidget);
  });
  testWidgets(
    'scope changes replace the workspace and expiry clears a detail route',
    (tester) async {
      final api = TestApi();
      await signIn(tester, api);
      await tap(tester, 'Account');
      await tap(tester, 'South');
      expect(find.text('North'), findsNothing);
      expect(find.text('South'), findsOneWidget);
      await tap(tester, 'Orders');
      await tap(tester, 'Alpine');
      api.onExpired!();
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Alpine'), findsNothing);
    },
  );
  testWidgets('a temporary password is replaced before the workspace opens', (
    tester,
  ) async {
    final api = TestApi()..temporary = true;
    await signIn(tester, api);
    expect(find.text('Choose a new password'), findsOneWidget);
    Future<void> save(String current, String next, String again) async {
      for (final (i, text) in [current, next, again].indexed) {
        await tester.enterText(find.byType(TextField).at(i), text);
      }
      await tester.ensureVisible(find.text('Save password'));
      await tap(tester, 'Save password');
    }

    const good = 'a much longer password';
    await save('temporary', 'short', 'short');
    await save('temporary', good, 'another long password');
    expect(find.text('The two new passwords are different.'), findsOneWidget);
    expect(api.changes, isEmpty);
    await save('wrong', good, good);
    expect(find.text('Incorrect'), findsOneWidget);
    await save('temporary', good, good);
    expect(api.changes.last, ('temporary', good));
    expect(find.text('Overview'), findsOneWidget);
  });
  testWidgets('restricted warehouse accounts skip company-wide reads', (
    tester,
  ) async {
    final api = TestApi()..scoped = true;
    await signIn(tester, api);
    expect(api.reads, 0);
    expect(find.text('Stock lots'), findsOneWidget);
    expect(find.text('Orders'), findsNothing);
    expect(find.text('Sales'), findsNothing);
  });

  testWidgets('required enrollment never exposes the dashboard', (
    tester,
  ) async {
    final api = TestApi()..setup = true;
    await signIn(tester, api);
    expect(api.signedOut, isTrue);
    expect(api.reads, 0);
    expect(find.textContaining('verification setup'), findsOneWidget);
  });
  test('plan and role checks do not grant other-company or self approval', () {
    final api = TestApi();
    addTearDown(api.close);
    final user = api.me;
    final access = Access(user);
    expect(access.mayApprove(api.po, []), isTrue);
    for (final field in ['created_by', 'submitted_by', 'company_id']) {
      expect(access.mayApprove({...api.po, field: 'me'}, []), isFalse);
    }
    user['role'] = 'WAREHOUSE';
    expect(access.mayApprove(api.po, []), isFalse);
    expect(
      access.mayApprove(api.po, [
        {
          'documentType': 'PURCHASE_ORDER',
          'approverRoles': ['WAREHOUSE'],
        },
      ]),
      isTrue,
    );
    user['entitlements'] = {
      'modules': ['POS'],
    };
    expect(access.orders, isFalse);
    expect(access.receipts, isFalse);
    user['role'] = 'CASHIER';
    expect(access.receipts, isTrue);
    expect(access.reports, isFalse);
  });
  testWidgets('a cashier gets a Home without company figures', (tester) async {
    final api = CashierApi();
    await signIn(tester, api);
    // A cashier lands on the till, as on the web. Back leads to Home.
    expect(find.byType(TillPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Your sales receipts'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await tap(tester, 'Account');
    expect(find.text('My time and leave'), findsNothing);
  });

  test('finance reads till reports but not the pickup order monitor', () {
    Access as(String role) => Access({...TestApi().me, 'role': role});
    expect(as('FINANCE').canBrowse(BusinessView.tillSales), isTrue);
    expect(as('FINANCE').canBrowse(BusinessView.pickups), isFalse);
    expect(as('SALES').canBrowse(BusinessView.pickups), isTrue);
  });

  test('reject insecure remote and ambiguous API origins', () {
    for (final origin in [
      'http://erp.example',
      'https://user@erp.example',
      'https://erp.example/path',
    ]) {
      expect(() => ErpApi(origin: origin), throwsArgumentError);
    }
  });
}
