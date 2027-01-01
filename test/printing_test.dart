import 'dart:io';
import 'dart:typed_data';

import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/printing/commands.dart';
import 'package:dexlanka_pro/erp/core/printing/finder.dart';
import 'package:dexlanka_pro/erp/core/printing/network.dart';
import 'package:dexlanka_pro/erp/core/printing/saved_printer.dart';
import 'package:dexlanka_pro/erp/features/printing/print_receipt.dart';
import 'package:dexlanka_pro/erp/features/printing/printer_page.dart';
import 'package:dexlanka_pro/erp/features/printing/printers.dart';
import 'package:dexlanka_pro/erp/features/printing/receipt_slip.dart';
import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi;

final home = InternetAddress.loopbackIPv4;

/// Accepts jobs like a receipt printer and keeps them.
Future<(ServerSocket, List<Uint8List>)> fakePrinter() async {
  final jobs = <Uint8List>[];
  final server = await ServerSocket.bind(home, 0);
  server.listen((client) async {
    final bytes = BytesBuilder();
    await client.forEach(bytes.add);
    if (bytes.isNotEmpty) jobs.add(bytes.takeBytes());
    await client.close();
  });
  return (server, jobs);
}

Json sampleReceipt(String language, {bool copy = true}) => {
  'copy': copy,
  'sale': {
    'id': 's1',
    'company': 'Family Cakes',
    'header_text': 'Colombo 03\nVAT 123',
    'register_name': 'Front till',
    'register_code': 'T1',
    'number': 'FC-10',
    'completed_at': '2026-12-31T08:35:00Z',
    'cashier': 'Kamala',
    'session_number': 'SH-4',
    'business_date': '2026-12-31',
    'receipt_language': language,
    'subtotal': 12345.5,
    'discount_total': 10,
    'tax_amount': 0,
    'total_amount': 12335.5,
    'change_amount': 64.5,
    'status': 'COMPLETED',
  },
  'lines': [
    {
      'description': 'පාන් Sandwich loaf',
      'quantity': 2,
      'unit': 'pcs',
      'unit_price': 720,
      'amount': 1440,
      'sale_discount': 10,
    },
  ],
  'tenders': [
    {'name': 'Cash', 'type': 'CASH', 'amount': 12335.5, 'tendered': 12400},
  ],
  'tax': <Json>[],
  'returns': <Json>[],
};

class PrintApi extends TestApi {
  final copies = <(String, String, String)>[];
  @override
  Future<Json> reprint(String id, String reason, String key) async {
    copies.add((id, reason, key));
    return sampleReceipt('EN');
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  // Two bytes wide and 25 rows, so that the older command needs a second band.
  final picture = Raster(
    Uint8List(50)
      ..[0] = 0x80
      ..[3] = 0x01
      ..[48] = 0x40,
    2,
    25,
  );

  test('each language carries the same picture', () {
    final modern = PrinterLanguage.escpos.print(picture);
    expect(modern.sublist(0, 10), [27, 64, 29, 118, 48, 0, 2, 0, 25, 0]);
    expect(modern.sublist(10, 60), picture.data);

    final older = PrinterLanguage.escposLegacy.print(picture);
    expect(older.sublist(0, 10), [27, 64, 27, 51, 24, 27, 42, 33, 16, 0]);
    // Columns from the left, 24 rows each: dot (0,0), dot (15,1), then dot (1,24).
    expect(older.sublist(10, 13), [0x80, 0, 0]);
    expect(older.sublist(10 + 45, 10 + 48), [0x40, 0, 0]);
    expect(older[58], 10);
    expect(older.sublist(64 + 3, 64 + 6), [0x80, 0, 0]);

    final zebra = String.fromCharCodes(PrinterLanguage.zpl.print(picture));
    expect(zebra, contains('^MNN'));
    expect(zebra, contains('^GFA,50,50,2,80000001'));
    // TSPL reads a 0 as black.
    final label = PrinterLanguage.tspl.print(picture);
    final start = String.fromCharCodes(label).indexOf('2,25,0,') + 7;
    expect(label.sublist(start, start + 4), [0x7f, 0xff, 0xff, 0xfe]);
  });

  test('a tall picture is sent in bands', () {
    final job = PrinterLanguage.escpos.print(Raster(Uint8List(600), 1, 600));
    expect(job.length, 2 + 3 * 8 + 600 + 6);
  });

  test('the model decides the language before the maker', () {
    expect(languageFrom('ZTC ZQ520', '00:07:4D:0:0:0'), PrinterLanguage.cpcl);
    expect(languageFrom('Zebra LP2844'), PrinterLanguage.epl);
    expect(languageFrom('ZTC GX420d'), PrinterLanguage.zpl);
    expect(languageFrom('XP-420B'), PrinterLanguage.tspl);
    expect(languageFrom('XP-80C'), PrinterLanguage.escpos);
    expect(languageFrom('', '00:07:4D:11:22:33'), PrinterLanguage.zpl);
    expect(languageFrom('Ethernet port configuration'), isNull);
    expect(languageFrom('reply replace start'), isNull);
  });

  test('a hardware address is read from pages but not from other numbers', () {
    const mac = '00:61:9D:A5:A1:B8';
    for (final page in [
      '<td>MAC</td><td>00-61-9d-a5-a1-b8</td>',
      '<input name="mac" value="00:61:9D:A5:A1:B8">',
      '<b>MAC Address:</b> 00619DA5A1B8',
    ]) {
      expect(macFromPage(page), mac, reason: page);
    }
    expect(macFromPage('Serial 00619DA5A1B8'), isNull);
    expect(macFromPage('MAC 00:00:00:00:00:00'), isNull);
  });

  test('SNMP answers are read and broken ones ignored', () {
    List<int> part(int tag, List<int> value) => [tag, value.length, ...value];
    final reply = Uint8List.fromList(
      part(0x30, [
        ...part(2, [0]),
        ...part(4, 'public'.codeUnits),
        ...part(0xa2, [
          ...part(2, [1]),
          ...part(2, [0]),
          ...part(2, [0]),
          ...part(
            0x30,
            part(0x30, [
              ...part(6, [0x2b, 6]),
              ...part(4, 'XP-80C'.codeUnits),
            ]),
          ),
        ]),
      ]),
    );
    expect(String.fromCharCodes(snmpValue(reply)!), 'XP-80C');
    expect(snmpValue(reply.sublist(0, 20)), isNull);
  });

  test('a printer is found with its page, and takes a whole job', () async {
    final (server, jobs) = await fakePrinter();
    final web = await ServerSocket.bind(home, 0);
    web.listen((client) async {
      await client.first;
      client.write(
        'HTTP/1.0 200 OK\r\n\r\n<title>XP-80C</title>MAC 00-61-9D-A5-A1-B8',
      );
      await client.close();
    });
    addTearDown(server.close);
    addTearDown(web.close);
    final found = await PrinterFinder(
      hosts: [home.address],
      from: home,
      port: server.port,
      webPort: web.port,
    ).find().last;
    expect(found.single.name, 'XP-80C');
    expect(found.single.mac, '00:61:9D:A5:A1:B8');
    expect(found.single.language, PrinterLanguage.escpos);

    final job = PrinterLanguage.escpos.print(
      Raster(Uint8List(72 * 3000), 72, 3000),
    );
    // Two at once: the second waits for the first.
    await Future.wait([
      sendToPrinter(found.single, job, from: home),
      sendToPrinter(found.single, job, from: home),
    ]);
    expect([for (final job in jobs) job.length], [job.length, job.length]);
  });

  test('a printer that is off is reported in plain words', () async {
    final (server, _) = await fakePrinter();
    final printer = Printer(ip: home.address, port: server.port);
    await server.close();
    expect(
      () => sendToPrinter(printer, Uint8List(1), from: home),
      throwsA(
        isA<ErpError>().having(
          (e) => e.message,
          'message',
          startsWith('The printer did not answer'),
        ),
      ),
    );
  });

  testWidgets('a receipt is drawn in each language', (tester) async {
    await tester.runAsync(() async {
      for (final language in ['EN', 'SI', 'TA', 'EN_SI']) {
        for (final width in [384, 576]) {
          final paper = await receiptSlip(
            sampleReceipt(language),
            width,
          ).raster();
          expect(paper.data.length, width ~/ 8 * paper.height);
          expect(paper.height, greaterThan(600));
          expect(paper.data.any((byte) => byte != 0), isTrue);
        }
      }
      final short = await receiptSlip(
        sampleReceipt('EN', copy: false),
        576,
      ).raster();
      final copy = await receiptSlip(sampleReceipt('EN'), 576).raster();
      expect(copy.height, greaterThan(short.height));
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a printer is chosen from the search', (tester) async {
    const printer = Printer(
      ip: '192.168.1.9',
      name: 'XP-80C',
      language: PrinterLanguage.escpos,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: PrinterPage(
          'Family Cakes',
          search: () => Stream.value([printer]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('XP-80C'));
    await tester.pumpAndSettle();
    expect(find.text('Receipt printer (ESC/POS)'), findsOneWidget);
    expect(find.text('80 mm'), findsOneWidget);
    // It is kept only after a test came out.
    expect(find.text('Yes, use this printer'), findsNothing);
    expect(find.text('Print a test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the printers page tells which ones are connected', (
    tester,
  ) async {
    const counter = Printer(ip: '192.168.1.9', name: 'Counter', mac: 'A');
    const kitchen = Printer(ip: '192.168.1.8', name: 'Kitchen', mac: 'B');
    const office = Printer(ip: '192.168.1.7', name: 'Office');
    for (final printer in [office, kitchen, counter]) {
      await savePrinter(printer);
    }
    final searched = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: PrintersPage(
          'Family Cakes',
          connected: (printer) async => printer.name == 'Counter',
          moved: (missing, {stop}) async {
            searched.addAll(missing.map((printer) => printer.name));
            final back = kitchen.copyWith(ip: '192.168.1.50');
            await updatePrinter(back);
            return [back];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Only a printer with a hardware address can be found at a new one.
    expect(searched, ['Kitchen']);
    expect(find.text('Connected'), findsNWidgets(2));
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('192.168.1.50 · 80 mm'), findsOneWidget);
    expect((await savedPrinter())!.name, 'Counter');

    Future<void> choose(String action) async {
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await choose('Print receipts here');
    expect((await savedPrinter())!.name, 'Office');
    await choose('Remove');
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle();
    expect(
      [for (final printer in await savedPrinters()) printer.name],
      ['Office', 'Counter'],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('without Wi-Fi no printer counts as connected', (tester) async {
    await savePrinter(const Printer(ip: '192.168.1.9'));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: PrintersPage(
          'Family Cakes',
          connected: (_) async => throw const ErpError('No Wi-Fi.'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('No Wi-Fi.'), findsOneWidget);
  });

  testWidgets('a failed print is retried without counting another copy', (
    tester,
  ) async {
    final api = PrintApi();
    final printed = <Raster>[];
    var off = true;
    await savePrinter(const Printer(ip: '192.168.1.9'));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: Scaffold(
          body: PrintReceiptButton(
            api,
            api.me,
            const {'id': 's1'},
            send: (_, picture) async {
              if (off) throw const ErpError('The printer is off.');
              printed.add(picture);
            },
          ),
        ),
      ),
    );
    Future<void> settle() async {
      // The phone draws the receipt in real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Print a copy'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Customer lost it');
    await tester.tap(find.text('Print'));
    await settle();
    await settle();
    expect(find.text('The printer is off.'), findsOneWidget);
    expect(printed, isEmpty);

    off = false;
    // No second question: the ERP already recorded this copy.
    await tester.tap(find.text('Print a copy'));
    await settle();
    await settle();
    expect(printed, hasLength(1));
    expect(api.copies, hasLength(2));
    expect(api.copies.first, api.copies.last);
    expect(api.copies.first.$2, 'Customer lost it');
  });

  test('only till roles print copies', () {
    final api = TestApi();
    for (final (role, allowed) in [
      ('ADMIN', true),
      ('SALES', true),
      ('CASHIER', true),
      ('FINANCE', false),
      ('WAREHOUSE', false),
    ]) {
      final access = Access({...api.me, 'role': role});
      expect(access.canReprint, allowed, reason: role);
    }
  });
}
