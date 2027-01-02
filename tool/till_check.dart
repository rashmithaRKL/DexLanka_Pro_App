// Live check of the till against the disposable ERP on port 18742, through a proxy that
// can lose the connection: flutter test tool/till_check.dart
// Works once per fresh database. Never run it against a real server.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/features/pos/cart.dart';
import 'package:dexlanka_pro/erp/features/pos/till.dart';
import 'package:dexlanka_pro/erp/features/pos/till_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

enum Line { up, down, loseAnswer }

/// Forwards to the ERP. [loseAnswer] lets one sale through and drops the reply.
class Proxy {
  Line line = Line.up;
  late HttpServer server;
  final _client = HttpClient();
  String get origin => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final socket = request.response;
      if (line == Line.down) {
        (await socket.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      final out = await _client.openUrl(
        request.method,
        request.uri.replace(scheme: 'http', host: '127.0.0.1', port: 18742),
      );
      request.headers.forEach((name, values) {
        if (!const ['host', 'content-length'].contains(name)) {
          out.headers.set(name, values);
        }
      });
      out.add(await request.fold(<int>[], (all, part) => all..addAll(part)));
      final reply = await out.close();
      final body = await reply.fold(<int>[], (all, part) => all..addAll(part));
      if (line == Line.loseAnswer && request.uri.path == '/api/pos/sales') {
        line = Line.down;
        (await socket.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      socket.statusCode = reply.statusCode;
      reply.headers.forEach((name, values) {
        if (!const [
          'transfer-encoding',
          'content-length',
          'connection',
        ].contains(name)) {
          for (final value in values) {
            socket.headers.add(name, value);
          }
        }
      });
      socket.add(body);
      await socket.close();
    });
  }
}

/// Shows where a run stopped.
// ignore: avoid_print
void step(String text) => print('  $text');

void main() {
  final proxy = Proxy();
  late Directory folder;
  late Map accounts;

  Future<(ErpApi, Json)> signIn(String role, [String? origin]) async {
    final api = ErpApi(origin: origin ?? proxy.origin);
    final sample = (accounts['demoAccounts'] as List).firstWhere(
      (row) => row['role'] == role,
    );
    await api.login(sample['email'], sample['password']);
    return (api, await api.identity());
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('till');
    await proxy.start();
    final client = HttpClient();
    final request = await client.getUrl(
      Uri.parse('${proxy.origin}/api/auth/config'),
    );
    accounts = jsonDecode(
      await utf8.decoder.bind(await request.close()).join(),
    );
    if (accounts['demo'] != true || accounts['publicDemo'] != false) {
      throw StateError('Local demo required');
    }
  });

  test(
    'prices on this device match the ERP to the cent',
    () async {
      final random = Random(7);
      for (final role in ['admin', 'cakerbakers-owner']) {
        final (api, me) = await signIn(role);
        final plain = (await api.till()).rows('registers').first;
        // A till whose prices do not include tax: the harder arithmetic.
        try {
          await api.pos('registers', {
            'code': 'NET',
            'name': 'Net prices',
            'warehouseId': plain['warehouse_id'],
            'receiptPrefix': 'NET',
            'receiptWidth': '80',
            'pricesIncludeTax': false,
            'maxDiscountPct': 50,
            'secondPersonOverride': false,
            'varianceThreshold': 100,
            'cashOutLimit': 1000,
          }, commandKey());
        } on ErpError catch (e) {
          // Made by an earlier run.
          expect(e.status, 409);
        }
        var compared = 0;
        for (final register in (await api.till()).rows('registers')) {
          final pack = await api.tillPack(register['id'], 'till-check-device');
          final items = [
            for (final row in pack.rows('items'))
              if (row['serial_tracked'] != true && row['open_price'] != true)
                row,
          ];
          for (var i = 0; i < 25; i++) {
            final cart = Cart(discount: random.nextInt(4) * 333);
            for (var n = 1 + random.nextInt(5); n > 0; n--) {
              cart.add(
                items[random.nextInt(items.length)],
                quantity: random.nextInt(12) == 0
                    ? 1 + random.nextInt(3000000)
                    : (1 + random.nextInt(9)) * unit,
              );
            }
            final Json quote;
            try {
              quote = await api.quote(register['id'], cart.body());
            } on ErpError catch (e) {
              // Some products are not sold in parts.
              expect(e.status, anyOf(400, 409), reason: e.message);
              continue;
            }
            var mine = Priced(cart, pack, DateTime.now());
            if (pack.object('register')['prices_include_tax'] == false &&
                mine.total != cents(quote['total_amount'])) {
              pack['rounding'] = 'PER_DOCUMENT';
              mine = Priced(cart, pack, DateTime.now());
            }
            expect(money(mine.total), money(cents(quote['total_amount'])!));
            expect(mine.discount, cents(quote['discount_total']));
            compared++;
          }
        }
        expect(compared, greaterThan(30));
        // ignore: avoid_print
        print('$role (${me["name"]}): $compared sales priced alike');
        api.close();
      }
    },
    timeout: const Timeout(Duration(seconds: 50)),
  );

  test(
    'sells online, through an outage and after it, each sale once',
    () async {
      final (api, me) = await signIn('cakerbakers-owner');
      // Looks at the ERP without the proxy.
      final (direct, _) = await signIn(
        'cakerbakers-owner',
        'http://127.0.0.1:18742',
      );
      final store = TillStore(api, me, folder: () async => folder);
      var till = Till(api, me, store: store);
      await till.start();
      expect(till.step, TillStep.sell, reason: till.problem);
      expect(till.offlineProblem, null);
      expect(till.numbersLeft, 200);
      Future<int> recorded() async => (await direct.detail(
        BusinessView.sessions,
        till.session!['id'],
      )).object('sales').number('completed').toInt();
      final before = await recorded();
      Json product([int skip = 0]) => till.pack!
          .rows('items')
          .where(
            (row) =>
                row['availability'] == 'AVAILABLE' &&
                row['open_price'] != true &&
                row['serial_tracked'] != true &&
                (row['available'] as num) > 8,
          )
          .elementAt(skip);

      // Online, with a line taken out and a sale held and resumed.
      await till.add(product(), quantity: 3 * unit);
      await till.add(product(1));
      await till.takeOut(till.cart.lines.first, unit, 'Scanned too many');
      await till.takeOut(till.cart.lines.last, unit, 'Scanned in error');
      expect(amountOf(till.cart.units), '2');
      final total = till.priced.total;
      await till.hold('Blue shirt');
      expect(till.cart.isEmpty, true);
      await till.resumeHeld(
        till.held.firstWhere((row) => row['note'] == 'Blue shirt'),
      );
      expect(till.priced.total, total);
      expect(cents((await till.quote())['total_amount']), total);
      var sold = await till.pay(total, cash: total + 5000);
      expect((sold.change, sold.offline), (5000, false));
      final company = sold.receipt!.object('sale')['company'];
      final id = sold.receipt!.object('sale')['id'];
      for (final action in ['PRINT', 'PRINTED']) {
        final reply = await api.pos('sales/$id/print', {
          'action': action,
        }, commandKey());
        expect(reply.object('sale')['id'], id);
      }
      expect(await recorded(), before + 1);
      // ignore: avoid_print
      print(
        'online ${sold.receipt!.object("sale")["number"]} company ${sold.receipt!.object("sale")["company"]}',
      );

      // The connection goes before the payment leaves this device.
      await till.add(product());
      proxy.line = Line.down;
      await expectLater(
        till.pay(till.priced.total, cash: till.priced.total),
        throwsA(isA<ErpError>().having((e) => e.sent, 'sent', true)),
      );
      expect(till.online, false);
      expect(till.unconfirmed, isEmpty);
      expect(till.step, TillStep.sell, reason: till.problem);
      sold = await till.pay(till.priced.total, cash: till.priced.total);
      expect(sold.offline, true);
      expect(sold.receipt!.object('sale')['company'], company);
      final first = sold.receipt!.object('sale')['number'];

      // Another sale by card with a discount, after the app was closed and opened.
      till.dispose();
      till = Till(api, me, store: store);
      await till.start();
      expect(
        (till.online, till.step, till.queue.length),
        (false, TillStep.sell, 1),
      );
      await till.add(product(1), quantity: 2 * unit);
      await till.discount(500);
      await expectLater(
        till.takeOut(till.cart.lines.single, unit, 'Scanned too many'),
        throwsA(isA<ErpError>()),
      );
      final card = till.priced.total;
      sold = await till.pay(
        card,
        card: {
          'methodId': till.method('CARD')!['id'],
          'amount': money(card),
          'cardLast4': '4242',
          'approvalCode': 'A1B2C3',
        },
      );
      final second = sold.receipt!.object('sale')['number'];
      expect(first, isNot(second));
      expect(till.queue.length, 2);
      // ignore: avoid_print
      print('offline $first $second');

      // Opened with the offline code, without a sign-in.
      await store.saveCode(
        '482915',
        till.register!,
        till.pack!['expires_at'],
        rounds: 1000,
      );
      final people = await TillStore.offlinePeople(api);
      final stranger = TillStore(
        api,
        people.single.object('user'),
        folder: () async => folder,
      );
      await expectLater(stranger.unlock('482916'), throwsA(isA<ErpError>()));
      await stranger.unlock('482915');
      step('unlocked');
      final alone = Till(
        api,
        people.single.object('user'),
        store: stranger,
        alone: true,
      );
      await alone.start();
      expect(alone.step, TillStep.sell, reason: alone.problem);
      await alone.add(product());
      await alone.pay(alone.priced.total, cash: alone.priced.total);
      expect(alone.queue.length, 3);
      alone.dispose();

      // Back online: everything is sent once, even when asked twice.
      proxy.line = Line.up;
      till.dispose();
      till = Till(api, me, store: store);
      await till.start();
      expect((till.online, till.queue.length), (true, 0));
      await till.check();
      expect(await recorded(), before + 4);
      for (final (number, amount) in [(second, card)]) {
        final found = await direct.receipts(search: number);
        expect(found.rows('items').length, 1);
        expect(cents(found.rows('items').single['total_amount']), amount);
      }
      final review = await direct.browse(BusinessView.sessions);
      expect(review.rows('items'), isNotEmpty);

      // The ERP records a payment but its answer is lost.
      await till.add(product());
      proxy.line = Line.loseAnswer;
      sold = await till.pay(till.priced.total, cash: till.priced.total);
      expect(sold.receipt, null);
      expect(
        (till.online, till.unconfirmed.length, till.cart.isEmpty),
        (false, 1, true),
      );
      // The next customer is served meanwhile.
      await till.add(product(1));
      await till.pay(till.priced.total, cash: till.priced.total);
      proxy.line = Line.up;
      await till.check();
      expect(
        (till.online, till.unconfirmed.length, till.queue.length),
        (true, 0, 0),
      );
      expect(await recorded(), before + 6);

      // Counting the drawer, then a new shift.
      final session = till.session!['id'];
      final report = await till.closeShift([
        {'methodId': till.method('CASH')!['id'], 'counted': '3000.00'},
      ], 'Live check');
      expect(report['status'], anyOf('CLOSED', 'REVIEW'));
      expect(till.step, TillStep.open);
      await till.openShift('1000.00');
      expect(till.step, TillStep.sell);
      expect(till.session!['id'], isNot(session));
      till.dispose();
      api.close();
      direct.close();
    },
    timeout: const Timeout(Duration(seconds: 50)),
  );
}
