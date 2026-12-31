import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/reports/business.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'connected_app_test.dart' show TestApi, signIn, tap;

class DirectoryFixture extends TestApi {
  int calls = 0;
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
    calls++;
    if (view == BusinessView.branches) {
      return {
        'totals': {'net_sales': 100, 'branch_margin': 25},
        'branches': [
          {'name': 'North', 'net_sales': 75, 'branch_margin': 5},
          {'name': 'South', 'net_sales': 25, 'branch_margin': 20},
        ],
      };
    }
    if (view == BusinessView.profit) {
      return {
        'totals': {
          'net_profit': {'amount': -10},
        },
        'sections': [
          {
            'title': 'Expenses',
            'total': 125,
            'rows': [
              {'name': 'Fuel', 'amount': 125},
            ],
          },
        ],
      };
    }
    return {
      'items': [
        {'name': search.isNotEmpty ? search : cursor ?? 'First'},
      ],
      'next': cursor == null && search.isEmpty ? 'Second' : '',
    };
  }
}

void main() {
  testWidgets('an empty cursor ends the list', (tester) async {
    final api = DirectoryFixture();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: BusinessPage(api, Access(api.me), BusinessView.sessions),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Next');
    expect(find.text('Page 2'), findsOneWidget);
    final next = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Next'),
    );
    expect(next.onPressed, isNull);
    expect(find.byType(TextField), findsNothing);
    api.close();
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('company reports sort by the selected measure', (tester) async {
    final api = DirectoryFixture();
    await signIn(tester, api);
    await tap(tester, 'Account');
    await tester.ensureVisible(find.text('Reports and directories'));
    await tester.pumpAndSettle();
    await tap(tester, 'Reports and directories');
    expect(find.text('Balance sheet'), findsNothing);
    await tap(tester, 'Branch performance');
    expect(find.text('LKR 100.00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('North').last).dy,
      lessThan(tester.getTopLeft(find.text('South')).dy),
    );
    await tap(tester, 'Margin');
    expect(find.text('LKR 20.00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('South')).dy,
      lessThan(tester.getTopLeft(find.text('North').last).dy),
    );
    expect(api.calls, 1);
    api.close();
  });

  testWidgets('customer search starts from the first page', (tester) async {
    final api = DirectoryFixture();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: BusinessPage(api, Access(api.me), BusinessView.customers),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Next');
    expect(find.text('Second'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Alba');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Alba'), findsNWidgets(2));
    expect(find.text('Previous'), findsNothing);
    api.close();
  });

  testWidgets(
    'statements require finance and show signed totals with drill down',
    (tester) async {
      final api = DirectoryFixture();
      final me = api.me;
      expect(Access(me).canBrowse(BusinessView.profit), isFalse);
      me.object('entitlements')['modules'] = ['FINANCE'];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(DexColors.light),
          home: BusinessPage(api, Access(me), BusinessView.profit),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('−LKR 10.00'), findsOneWidget);
      await tap(tester, 'Expenses');
      expect(find.text('Fuel'), findsOneWidget);
      api.close();
    },
  );

  testWidgets(
    'warehouse restrictions block company-wide reads even on a direct route',
    (tester) async {
      final api = DirectoryFixture()..scoped = true;
      final access = Access(api.me);
      expect(BusinessView.values.where(access.canBrowse), isEmpty);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(DexColors.light),
          home: BusinessPage(api, access, BusinessView.products),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.calls, 0);
      expect(find.textContaining('unavailable'), findsOneWidget);
      api.close();
    },
  );
}
