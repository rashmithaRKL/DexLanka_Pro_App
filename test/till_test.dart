import 'dart:io';

import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/language.dart';
import 'package:dexlanka_pro/erp/features/pos/cart.dart';
import 'package:dexlanka_pro/erp/features/pos/till.dart';
import 'package:dexlanka_pro/erp/features/pos/till_page.dart';
import 'package:dexlanka_pro/erp/features/pos/till_store.dart';
import 'package:dexlanka_pro/erp/features/session/connected_app.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi;

/// An ERP with one till. [down] gives no answer; [lost] records a sale and then gives none.
class TillApi extends TestApi {
  bool down = false, lost = false;
  final paid = <String, Json>{};
  final received = <String, Json>{};
  final voids = <Json>[];
  ErpError? refusal;

  void _reach([bool sent = false]) {
    if (down) throw ErpError('No answer', null, const {}, sent);
  }

  final session = {
    'id': 'shift',
    'number': 'F-S1',
    'cashier': 'Lake Owner',
    'business_date': '2027-01-02',
  };

  @override
  Future<Json> till([String? register]) async {
    _reach();
    return {
      'registers': [
        {'id': 'r1', 'name': 'Front', 'warehouse_name': 'Shop'},
      ],
      'own_session_register_id': 'r1',
      'register': {'id': 'r1', 'name': 'Front'},
      'session': session,
      'session_is_mine': true,
      'session_stale': false,
      'methods': methods,
      'quick_keys': <Json>[],
      'parked': <Json>[],
      'unprinted_receipt': null,
    };
  }

  final methods = [
    {'id': 'cash', 'name': 'Cash', 'type': 'CASH'},
    {'id': 'card', 'name': 'Card', 'type': 'CARD'},
  ];

  @override
  Future<Json> tillPack(String register, String device) async {
    _reach();
    return {
      'version': 'v1',
      'expires_at': DateTime.now()
          .add(const Duration(hours: 24))
          .toUtc()
          .toIso8601String(),
      'business_date': '2027-01-02',
      'register': {
        'id': 'r1',
        'name': 'Front',
        'code': 'F',
        'prices_include_tax': true,
        'max_discount_pct': 10,
      },
      'session': session,
      'methods': methods,
      'units': <Json>[],
      'block': {
        'id': 'b1',
        'first_no': 1,
        'last_no': 200,
        'last_used_no': null,
        'prefix': 'FC-O-',
      },
      'items': [
        item('tea', 'Ceylon tea', 320.5, barcode: '4790001'),
        item('bun', 'Fish bun', 90),
      ],
    };
  }

  static Json item(String id, String name, num price, {String? barcode}) => {
    'item_id': id,
    'sku': id.toUpperCase(),
    'name': name,
    'unit': 'pcs',
    'unit_price': price,
    'category': 'Shop',
    'availability': 'AVAILABLE',
    'barcodes': [
      if (barcode != null) {'barcode': barcode, 'unit': 'pcs'},
    ],
  };

  @override
  Future<Json> quote(String register, Json cart) async {
    _reach();
    return {'total_amount': totalOf(cart), 'overrides': <Json>[]};
  }

  num totalOf(Json cart) => cart
      .rows('lines')
      .fold(
        0,
        (sum, line) =>
            sum +
            num.parse(line['quantity']) *
                (line['itemId'] == 'tea' ? 320.5 : 90),
      );

  @override
  Future<Json> pos(String path, Json body, String key) async {
    _reach();
    if (path == 'voids') voids.add(body);
    if (path == 'offline/sales') {
      received[key] = body;
      return {'status': 'POSTED', 'review_status': 'NONE'};
    }
    if (path == 'sales') {
      if (refusal case final no?) throw no;
      final receipt = paid[key] ??= {
        'sale': {'id': key, 'number': 'FC-${paid.length + 1}', ...body},
      };
      if (lost) {
        lost = false;
        down = true;
        throw const ErpError('No answer');
      }
      return receipt;
    }
    return {'id': 'x'};
  }

  @override
  Future<bool> answers() async => !down;
}

Json row(String id, num price, {String tax = '', num rate = 0}) => {
  ...TillApi.item(id, id, price),
  'tax_code': tax,
  'tax_rate': rate,
};

void main() {
  late Directory folder;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('till_test');
  });
  tearDown(() {
    language = 'en';
    folder.deleteSync(recursive: true);
  });
  TillStore storeOf(ErpApi api, Json user) =>
      TillStore(api, user, folder: () async => folder);

  Json packOf(List<Json> items, {bool inclusive = true, String? rounding}) => {
    'register': {'prices_include_tax': inclusive},
    'items': items,
    'rounding': rounding,
  };

  test('amounts are exact', () {
    expect(cents('1,250.5'), 125050);
    expect(cents(0.1 + 0.2), 30);
    for (final bad in ['', '-1', '1.005', 'x', null]) {
      expect(cents(bad), null);
    }
    expect(money(5), '0.05');
    expect(amountOf(micros('0.450')!), '0.45');
    expect(quickCash(36050), [36050, 40000, 50000, 100000, 500000]);
  });

  test('a discount and tax are spread like the ERP does', () {
    final items = [
      row('a', 10.03, tax: 'VAT', rate: 18),
      row('b', 3.33, tax: 'VAT', rate: 18),
    ];
    final cart = Cart(discount: 333)
      ..add(items[0], quantity: 3 * unit)
      ..add(items[1]);
    final each = Priced(cart, packOf(items, inclusive: false), DateTime(2027));
    expect((each.subtotal, each.discount), (3342, 111));
    expect(each.amounts.fold(0, (a, b) => a + b), 3231);
    expect(each.total, 3231 + each.tax);
    final once = Priced(
      cart,
      packOf(items, inclusive: false, rounding: 'PER_DOCUMENT'),
      DateTime(2027),
    );
    expect(once.tax, 582);
    expect(Priced(cart, packOf(items), DateTime(2027)).total, 3231);
  });

  test('day-old units come before the evening markdown', () {
    final bun = row('bun', 100);
    final pack = packOf([bun])
      ..['markdowns'] = {
        'evening': [
          {
            'item_id': 'bun',
            'uom': 'pcs',
            'percent': 30,
            'starts_at': '18:00',
            'ends_at': '21:30',
          },
        ],
        'day_old': [
          {
            'item_id': 'bun',
            'uom': 'pcs',
            'percent': 50,
            'quantity': 2,
            'starts_at': null,
            'ends_at': null,
          },
        ],
      };
    final cart = Cart()..add(bun, quantity: 3 * unit);
    // 19:00 in Colombo, then noon.
    final evening = DateTime.utc(2027, 1, 2, 13, 30);
    final noon = DateTime.utc(2027, 1, 2, 6, 30);
    expect(Priced(cart, pack, evening).markdowns, [13000]);
    expect(Priced(cart, pack, noon).markdowns, [10000]);
  });

  test('an approval covers one need', () {
    final need = {'action': 'DISCOUNT', 'subject': 's', 'amount': 12.5};
    final given = {...need, 'amount': '12.50', 'id': 'o1'};
    expect(missingApprovals([need], [given]), isEmpty);
    expect(missingApprovals([need, need], [given]), hasLength(1));
  });

  test(
    'a sale without an answer is finished once, and selling goes on',
    () async {
      final api = TillApi(),
          till = Till(api, api.me, store: storeOf(api, api.me));
      await till.start();
      expect(till.step, TillStep.sell);
      final (tea, _, _) = await till.find('4790001');
      await till.add(tea, quantity: 2 * unit);
      api.lost = true;
      final first = await till.pay(64100, cash: 70000);
      expect((first.receipt, first.change), (null, 5900));
      expect((till.online, till.unconfirmed.length), (false, 1));

      await till.add(tea);
      final second = await till.pay(32050, cash: 32050);
      expect(second.receipt!.object('sale')['number'], 'FC-O-000001');
      api.down = false;
      await till.check();
      expect(
        (till.online, till.unconfirmed.length, till.queue.length),
        (true, 0, 0),
      );
      expect(api.paid, hasLength(1));
      expect(api.received.values.single['expectedTotal'], '320.50');
      till.dispose();
    },
  );

  test('a refused payment leaves the sale on the screen', () async {
    final api = TillApi(),
        till = Till(api, api.me, store: storeOf(api, api.me));
    await till.start();
    await till.add(till.pack!.rows('items').last);
    api.refusal = const ErpError('Not enough stock', 409);
    await expectLater(till.pay(9000, cash: 9000), throwsA(isA<ErpError>()));
    expect((till.cart.lines.length, till.unconfirmed.length), (1, 0));
    expect(till.online, true);
    till.dispose();
  });

  test('sales of one person are not shown to another', () async {
    final api = TillApi(),
        till = Till(api, api.me, store: storeOf(api, api.me));
    await till.start();
    api.down = true;
    await till.check();
    await till.add(till.pack!.rows('items').last);
    await till.pay(9000, cash: 9000);
    expect(await storeOf(api, api.me).waiting(), hasLength(1));
    expect(await storeOf(api, {...api.me, 'id': 'other'}).waiting(), isEmpty);
    till.dispose();
  });

  test('five wrong offline codes lock the till', () async {
    final api = TillApi(), store = storeOf(api, api.me);
    final later = DateTime.now().add(const Duration(hours: 1));
    await store.saveCode('482915', 'r1', later.toIso8601String(), rounds: 10);
    expect(TillStore.codeProblem('123456'), isNotNull);
    await store.unlock('482915');
    for (var i = 0; i < 5; i++) {
      await expectLater(store.unlock('000001'), throwsA(isA<ErpError>()));
    }
    await expectLater(store.unlock('482915'), throwsA(isA<ErpError>()));
    await store.saveCode('482915', 'r1', '2020-01-01T00:00:00Z', rounds: 10);
    await expectLater(store.unlock('482915'), throwsA(isA<ErpError>()));
    final kept = await const FlutterSecureStorage().readAll();
    expect(kept.values.join(), isNot(contains('482915')));
  });

  test('only till roles sell', () {
    final me = TestApi().me;
    bool sells(String role) => Access({...me, 'role': role}).sells;
    expect(['ADMIN', 'SALES', 'CASHIER'].every(sells), isTrue);
    expect(['FINANCE', 'WAREHOUSE', 'VIEWER'].any(sells), isFalse);
  });

  testWidgets('the sign-in page opens the till without the ERP', (
    tester,
  ) async {
    final api = TillApi();
    final store = TillStore(api, api.me);
    final later = DateTime.now().add(const Duration(hours: 1));
    await tester.runAsync(
      () => store.saveCode('482915', 'r1', later.toIso8601String(), rounds: 10),
    );
    api.down = true;
    await tester.pumpWidget(ConnectedApp(createClient: () => api));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sell offline'));
    await tester.tap(find.text('Sell offline'));
    // The page behind the question stays busy, so it never settles.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.enterText(find.byType(TextField).last, '482915');
    await tester.tap(find.text('Open till'));
    for (var i = 0; i < 20 && find.byType(TillPage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(TillPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    // A code without saved prices explains itself.
    expect(find.textContaining('no saved prices yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final code in ['en', 'si', 'ta']) {
    testWidgets('a sale on a small phone in $code', (tester) async {
      language = code;
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = TillApi();
      final till = Till(api, api.me, store: storeOf(api, api.me));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(DexColors.light),
          home: TillPage(api, api.me, till: till),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fish bun'));
      await tester.pump();
      await tester.tap(find.text('Fish bun'));
      await tester.pumpAndSettle();
      // Taking one out asks for a reason, which the ERP records.
      await tester.tap(find.text(tr('Items: 2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr('One less')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Scanned too many')));
      await tester.pumpAndSettle();
      expect(api.voids.single['amount'], '90.00');
      await tester.tap(find.widgetWithText(FilledButton, tr('Pay')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('LKR 100.00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Finish sale')));
      await tester.pumpAndSettle();
      expect(find.text(tr('Give change')), findsOneWidget);
      expect(find.text('LKR 10.00'), findsOneWidget);
      await tester.tap(find.text(tr('Next sale, no receipt')));
      await tester.pumpAndSettle();
      expect(api.paid, hasLength(1));
      expect(till.cart.isEmpty, true);

      // The website is down: the same steps, from this device.
      api.down = true;
      await till.check();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ceylon tea'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Finish sale')));
      await tester.pumpAndSettle();
      expect(till.queue, hasLength(1));
      expect(find.textContaining('FC-O-000001'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
