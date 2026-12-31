import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/assistant/assistant.dart';
import 'package:dexlanka_pro/erp/core/components.dart';
import 'package:dexlanka_pro/erp/core/device.dart';
import 'package:dexlanka_pro/erp/features/stock/entry.dart';
import 'package:dexlanka_pro/erp/features/stock/stock_work.dart';
import 'package:dexlanka_pro/erp/features/stock/transfers.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class Demo extends ErpApi {
  String company = 'n';
  bool fail = false;
  final keys = <String>[];
  final calls = <Json>[];
  Json get me => {
    'id': 'owner',
    'role': 'ADMIN',
    'tenant': {'id': 'tenant'},
    'company': {'id': company, 'name': company},
    'entitlements': {
      'modules': ['INVENTORY', 'WAREHOUSE', 'SALES_PROCUREMENT'],
    },
  };
  @override
  Future<Json> identity() async => me;
  @override
  Future<Json> receive(String id, Json body, String key) async {
    keys.add(key);
    calls.add(body);
    if (fail) throw const ErpError('Offline');
    return {
      'number': 'GRN-1',
      'receipts': [
        {'id': 'r'},
      ],
    };
  }

  @override
  Future<Json> syncCount(String id, Json body, String key, Json user) async {
    keys.add(key);
    calls.add(body);
    if (fail) throw const ErpError('Count changed', 409);
    return {'id': id, 'number': 'CNT-1'};
  }

  @override
  Future<Json> counts({String? before}) async => {'items': []};
  @override
  Future<Json> barcode(String code) async => {
    'item': {'id': 'product'},
    'baseQuantity': 25,
  };
  @override
  Future<Json> assistantSettings() async => {
    'enabled': true,
    'suggestions': ['Stock?'],
  };
  @override
  Future<Json> ask(
    String question,
    List<Json> history,
    String? contextQuestion,
  ) async {
    calls.add({
      'question': question,
      'history': history,
      'context': contextQuestion,
    });
    return {
      'summary': 'Answer',
      'facts': [
        {'label': 'On hand', 'value': '25'},
      ],
      'contextQuestion': 'Stock?',
      'suggestions': ['Where?'],
    };
  }

  @override
  Future<Json> transfer(bool branch, String id) async => {
    'id': id,
    'number': 'BT-1',
    'status': 'DISPATCHED',
    'from_branch_name': 'North',
    'to_branch_name': 'South',
    'can': {'receive': true},
    'lines': [
      {
        'id': 'L1',
        'sku': 'P',
        'quantity': 10,
        'dispatched_quantity': 10,
        'uom': 'kg',
        'name': 'Rice',
      },
    ],
  };
  @override
  Future<Json> move(
    bool branch,
    String id,
    String action,
    Json body,
    String key,
  ) async {
    calls.add(body);
    return {'status': 'RECEIVED'};
  }
}

final detail = <String, dynamic>{
  'order': {
    'id': 'o1',
    'number': 'PO-1',
    'supplier': 'Lake',
    'total': 500,
    'status': 'APPROVED',
  },
  'warehouses': [
    {'id': 'w1', 'name': 'Raw store'},
  ],
  'lines': [
    {
      'id': 'L1',
      'item': 'Rice',
      'sku': 'P',
      'item_id': 'product',
      'outstanding': 100,
      'unit_cost': 11,
      'uom': 'kg',
    },
  ],
};

Future<void> page(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(375, 812);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(DexColors.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => child),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await press(t, find.text('Open'));
}

Future<void> press(WidgetTester t, Finder f) async {
  await t.tap(f.last);
  await t.pumpAndSettle();
}

void main() {
  late Demo api;
  late WorkStore store;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    api = Demo();
    store = WorkStore(api, api.me);
  });
  tearDown(() => api.close());

  test('forms omit costs and cannot cross workspaces or companies', () async {
    await store.prepare(false, detail);
    final form = (await store.list()).single;
    expect(form['type'], 'form');
    expect(form.object('body').object('order'), isNot(contains('total')));
    expect(
      form.object('body').rows('lines').single,
      isNot(contains('unit_cost')),
    );
    api.company = 's';
    expect(await WorkStore(api, api.me).list(), isEmpty);
    final other = {
      ...api.me,
      'tenant': {'id': 'other'},
    };
    expect(await WorkStore(api, other).list(), isEmpty);
    await expectLater(store.send(form), throwsA(isA<ErpError>()));
    expect(api.calls, isEmpty);
  });

  test(
    'receipt retries preserve the key and payload, duplicate delivery is blocked',
    () async {
      final body = {'deliveryNote': 'DN-1'};
      final job = await store.save(
        'receipt',
        'o1',
        'PO-1',
        'same-key',
        body,
        [],
      );
      api.fail = true;
      await expectLater(store.send(job), throwsA(isA<ErpError>()));
      await expectLater(
        store.save('receipt', 'o1', 'PO-1', 'different', body, []),
        throwsA(isA<ErpError>()),
      );
      api.fail = false;
      final restored = WorkStore(api, api.me);
      await restored.send((await restored.list()).single);
      expect(api.keys, ['same-key', 'same-key']);
      expect(api.calls, [body, body]);
      expect(await store.list(), isEmpty);
    },
  );

  test(
    'conflicting queued counts keep their original line version and key',
    () async {
      const body = {
        'entries': [
          {'lineId': 'l', 'expectedVersion': 'new', 'countedQty': '0'},
        ],
      };
      final saved = await store.save('count', 'c', 'CNT-1', 'one-count', body, [
        'P',
      ]);
      api.fail = true;
      await expectLater(
        store.send(saved),
        throwsA(isA<ErpError>().having((e) => e.status, 'status', 409)),
      );
      expect((await store.list()).single.object('body'), body);
      api.company = 'South';
      await expectLater(store.send(saved), throwsA(isA<ErpError>()));
      expect(api.keys, ['one-count']);
      expect(api.calls.single, body);
    },
  );

  test('biometric session restoration rejects a different server', () async {
    await expectLater(
      api.restore('["https://other.example","JSESSIONID","dummy"]'),
      throwsA(isA<ErpError>()),
    );
  });

  test('quantities and expiry reject invalid inputs', () {
    for (final raw in ['0', '-1', '1.0000001', '1e4', 'NaN', 'Infinity']) {
      expect(quantity(raw), isNull);
    }
    expect(quantity('0', zero: true), '0');
    expect(quantity('0.000001'), '0.000001');
    expect(validExpiry('2027-02-29'), isFalse);
    expect(validExpiry('2028-02-29'), isTrue);
  });

  testWidgets('scan a pack and save the base quantity without posting', (
    t,
  ) async {
    await page(t, StockEntry(store, detail, count: false));
    await press(t, find.byTooltip('Scan delivery'));
    await t.enterText(find.byType(TextField), 'P25');
    await press(t, find.text('Find product'));
    expect(find.text('25'), findsOneWidget);
    await press(t, find.text('Receiving warehouse'));
    await press(t, find.text('Raw store'));
    await t.enterText(find.byType(TextField).first, 'DN-2');
    await press(t, find.text('Save offline'));
    await press(t, find.text('Save'));
    expect(api.calls, isEmpty);
    final job = (await store.list()).single;
    expect(job.object('body').rows('lines').single, {
      'lineId': 'L1',
      'unit': 'kg',
      'quantity': '25',
    });
  });

  testWidgets('sync requires review in saved work', (t) async {
    await store.save(
      'receipt',
      'o1',
      'PO-1',
      'repeat',
      {'deliveryNote': 'DN-1'},
      ['Rice'],
    );
    await page(t, StockWork(api, api.me));
    await press(t, find.text('PO-1'));
    expect(api.keys, isEmpty);
    await press(t, find.text('Post receipt'));
    expect(api.keys, ['repeat']);
    expect(await store.list(), isEmpty);
  });

  testWidgets('branch receipt confirms shortages with a reason', (t) async {
    await page(t, TransferDetail(api, true, 't1'));
    await t.enterText(find.byType(TextFormField).first, '2');
    await press(t, find.text('Receive transfer'));
    expect(api.calls, isEmpty);
    await t.enterText(find.byType(TextFormField).last, 'Missing box');
    await press(t, find.text('Receive transfer'));
    expect(find.textContaining('write off'), findsOneWidget);
    await press(t, find.text('Receive transfer'));
    expect(api.calls.single.rows('lines').single['received'], '8.000000');
  });

  testWidgets('Ask ERP uses real question context for follow-ups', (t) async {
    await page(t, AssistantPage(api));
    await press(t, find.text('Stock?'));
    expect(find.text('On hand  ·  25'), findsOneWidget);
    await press(t, find.text('Where?'));
    expect(api.calls.last['context'], 'Stock?');
    expect(api.calls.last.rows('history').single['answer'], 'Answer');
  });
}
