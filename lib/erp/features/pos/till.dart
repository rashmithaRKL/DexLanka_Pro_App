import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api.dart';
import 'cart.dart';
import 'till_store.dart';

enum TillStep { loading, failed, register, blocked, open, sell }

/// A finished sale. [receipt] is null while the ERP has not confirmed it.
class Sold {
  const Sold(this.total, this.change, this.receipt, {this.offline = false});
  final int total, change;
  final Json? receipt;
  final bool offline;
}

/// One register on this device. Sells through the ERP while it answers, and from the
/// saved catalogue when it does not. [alone] when opened without a sign-in.
class Till extends ChangeNotifier {
  Till(this.api, this.user, {TillStore? store, this.alone = false})
    : store = store ?? TillStore(api, user),
      online = !alone;
  final ErpApi api;
  final Json user;
  final TillStore store;
  final bool alone;

  TillStep step = TillStep.loading;

  /// Why the till is blocked or failed.
  String? problem;

  /// Something that happened by itself, such as sales that were sent.
  String? news;

  bool online, busy = false, _closed = false;

  /// In [alone] mode: the ERP answers again, so the cashier can sign in.
  bool back = false;
  List<Json> registers = [];
  Json? data, pack;
  String? register;
  Cart cart = Cart();

  /// Offline sales waiting for the ERP, payments it has not confirmed, and sales set
  /// aside on this device.
  List<Json> queue = [], unconfirmed = [], aside = [];
  int used = 0;
  Timer? _timer;

  Json? get session => online ? data!['session'] : pack?['session'];
  Json get registerInfo =>
      pack?['register'] ?? data?['register'] ?? const <String, dynamic>{};
  List<Json> get held => online ? data?.rows('parked') ?? [] : [];

  /// Cash and card. Other methods need the web till.
  Json? method(String type) => ((online ? data : pack)?.rows('methods') ?? [])
      .where((row) => row['type'] == type)
      .firstOrNull;
  int get refused => queue.where((sale) => sale['refused'] != null).length;
  int get numbersLeft => pack?['block'] == null
      ? 0
      : pack!.object('block').number('last_no').toInt() - used;
  Priced get priced => Priced(cart, pack, DateTime.now());

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------- opening

  Future<void> start() async {
    step = TillStep.loading;
    problem = null;
    _tell();
    try {
      final saved = await store.read('register');
      if (alone) {
        if (saved == null) {
          throw const ErpError(
            'The ERP does not answer, and this device has no saved prices yet.',
          );
        }
        await choose(saved as String);
      } else {
        try {
          final reply = await api.till();
          registers = reply.rows('registers');
          final ids = [for (final row in registers) row['id']];
          final own = reply['own_session_register_id'];
          final chosen =
              own ??
              (ids.contains(saved) ? saved : null) ??
              (ids.length == 1 ? ids.single : null);
          if (ids.isEmpty) {
            _stop('No till is assigned to you. Ask a manager.');
          } else if (chosen == null) {
            step = TillStep.register;
          } else {
            await choose(chosen as String);
          }
        } on ErpError catch (e) {
          if (!e.unreachable || saved == null) rethrow;
          online = false;
          await choose(saved as String);
        }
      }
    } on ErpError catch (e) {
      problem = e.message;
      step = TillStep.failed;
    }
    _schedule();
    _tell();
  }

  void _stop(String why) {
    problem = why;
    step = TillStep.blocked;
  }

  Future<void> choose(String id) async {
    register = id;
    _rounding = null;
    step = TillStep.loading;
    _tell();
    await store.write('register', id);
    final saved = await store.catalogue(id);
    pack = saved?['pack'];
    data = saved?['till'];
    await _readDevice();
    await refresh();
  }

  /// Registers this person may use, to change from one to another.
  void leave() {
    step = TillStep.register;
    _tell();
  }

  Future<void> _readDevice() async {
    final saved = await store.read('cart.$register');
    cart = saved == null ? Cart() : Cart.fromJson(saved as Json);
    unconfirmed = await store.list('unconfirmed');
    // The app closed between sending this sale and emptying the cart.
    if (unconfirmed.any((row) => row.object('cart')['id'] == cart.id)) {
      cart = Cart();
      await store.remove('cart.$register');
    }
    aside = await store.list('aside.$register');
    queue = await store.waiting();
    if (pack?['block'] case final Json block) {
      used = await store.lastUsed(register!, block);
    }
  }

  /// Reads the till again and decides what the cashier can do now.
  Future<void> refresh() async {
    if (!alone) {
      try {
        data = await api.till(register);
        registers = data!.rows('registers');
        online = true;
      } on ErpError catch (e) {
        if (!e.unreachable) {
          problem = e.message;
          step = TillStep.failed;
          return _tell();
        }
        online = false;
      }
      if (online) await _catchUp();
    }
    _decide();
    _tell();
  }

  void _decide() {
    problem = null;
    if (!online) {
      final why = offlineProblem;
      return why == null ? step = TillStep.sell : _stop(why);
    }
    final now = data!;
    if (now['session'] == null) {
      if (now['register_recovery_pending'] == true) {
        return _stop('A manager must review an earlier shift first.');
      }
      step = TillStep.open;
    } else if (now['session_is_mine'] != true) {
      _stop(
        'Till in use by ${now.object("session").label("cashier")}. Choose another till.',
      );
    } else if (now['session_stale'] == true) {
      _stop(
        'This shift was left open on an earlier day. A manager must recover it on the web.',
      );
    } else {
      step = TillStep.sell;
    }
  }

  /// Why this device cannot sell without the ERP, or null.
  String? get offlineProblem {
    final p = pack;
    if (p == null) {
      return 'The ERP does not answer, and this device has no saved prices yet.';
    }
    if (p['session'] == null) {
      return 'The ERP does not answer. A shift must be opened before selling offline.';
    }
    if (!DateTime.parse(p['expires_at']).isAfter(DateTime.now())) {
      return 'The ERP does not answer, and the saved prices are more than a day old.';
    }
    if (numbersLeft <= 0) {
      return 'This device has no offline receipt numbers left. Connect to get more.';
    }
    return null;
  }

  // ------------------------------------------------------------- staying current

  void _schedule() {
    _timer?.cancel();
    if (_closed) return;
    _timer = Timer(Duration(seconds: online ? 300 : 15), () async {
      if (!busy) await check();
      _schedule();
    });
  }

  /// Looks whether the ERP answers, sends what waits and renews the saved prices.
  Future<void> check() async {
    if (alone) {
      back = await api.answers();
      return _tell();
    }
    if (register == null || step == TillStep.register) return;
    final was = online;
    await refresh();
    if (!was && online) news = 'The ERP answers again. Selling online.';
    _tell();
  }

  Future<void> _catchUp() async {
    await _confirmPayments();
    if (queue.any((sale) => sale['refused'] == null)) {
      final result = await store.sync();
      queue = await store.waiting();
      if (result.message.isNotEmpty) news = result.message;
      if (result.stopped) return;
    }
    await _download();
  }

  /// Saves the prices and receipt numbers for selling without the ERP.
  Future<void> _download() async {
    final id = register!;
    try {
      final device = await store.device();
      var fresh = await api.tillPack(id, device);
      fresh.rows('items');
      if (fresh['session'] != null) {
        final block = fresh['block'];
        final left = block is Json
            ? block.number('last_no').toInt() - await store.lastUsed(id, block)
            : 0;
        // Waiting sales keep their numbers until they are sent.
        if (left == 0 || (left < 50 && queue.isEmpty)) {
          await api.pos('offline/blocks', {
            'registerId': id,
            'deviceId': device,
          }, commandKey());
          fresh = await api.tillPack(id, device);
        }
      }
      fresh['rounding'] = _rounding ??= await _findRounding(fresh);
      if (_closed || register != id) return;
      pack = fresh;
      final all = data!;
      await store.saveCatalogue(id, {
        'pack': fresh,
        'till': {
          for (final key in ['register', 'registers', 'quick_keys', 'methods'])
            key: all[key],
          'parked': <Json>[],
          'session': null,
        },
      });
      await store.extendCode(id, fresh['expires_at']);
      if (queue.isEmpty) await store.remove('units.$id');
      if (fresh['block'] case final Json block) {
        used = await store.lastUsed(id, block);
        await api.pos('offline/status', {
          'registerId': id,
          'deviceId': device,
          'blockId': block['id'],
          'lastUsedNo': used >= block.number('first_no') ? used : null,
          'queued': queue.length,
        }, commandKey());
      }
    } on ErpError {
      // Selling online goes on; the next check tries again.
    }
  }

  String? _rounding;

  /// How the ERP rounds tax is not part of the saved prices, and one cent would send an
  /// offline sale to a manager. So ask for the price of a cart where it matters.
  Future<String?> _findRounding(Json fresh) async {
    if (fresh.object('register')['prices_include_tax'] != false) {
      return 'PER_LINE';
    }
    final now = DateTime.now();
    for (final row in fresh.rows('items')) {
      if (row['item_id'] == null ||
          row['open_price'] == true ||
          row['serial_tracked'] == true ||
          (num.tryParse('${row["tax_rate"]}') ?? 0) == 0) {
        continue;
      }
      for (var n = 1; n <= 12; n++) {
        CartLine line(int quantity) =>
            Cart().add(row, quantity: quantity * unit);
        final cart = Cart(lines: [line(n), line(n + 1), line(1)]);
        final each = Priced(cart, {...fresh, 'rounding': 'PER_LINE'}, now);
        final once = Priced(cart, {...fresh, 'rounding': 'PER_DOCUMENT'}, now);
        if (each.total == once.total) continue;
        final quote = await api.quote(register!, cart.body());
        final total = cents(quote['total_amount']);
        return total == each.total
            ? 'PER_LINE'
            : total == once.total
            ? 'PER_DOCUMENT'
            : null;
      }
    }
    return 'PER_LINE';
  }

  void _lost() {
    online = false;
    _decide();
    _schedule();
    _tell();
  }

  /// Runs one action at a time, and turns to offline selling when the ERP is gone.
  Future<R> _run<R>(Future<R> Function() action) async {
    if (busy) throw const ErpError('Please wait.');
    busy = true;
    _tell();
    try {
      return await action();
    } on ErpError catch (e) {
      if (e.unreachable && online) _lost();
      rethrow;
    } finally {
      busy = false;
      _tell();
    }
  }

  // ---------------------------------------------------------------------- shift

  final _keys = <String, String>{};
  String _key(String action) => _keys.putIfAbsent(action, commandKey);

  Future<void> openShift(String float) => _run(() async {
    final action = 'open $register $float';
    await api.pos('sessions', {
      'registerId': register,
      'openingFloat': float,
    }, _key(action));
    _keys.remove(action);
    await refresh();
  });

  /// Counts the drawer without showing what the ERP expects, as on the web.
  Future<Json> closeShift(List<Json> counts, String note) => _run(() async {
    final action = 'close $counts $note';
    final result = await api.pos('sessions/${session!["id"]}/close', {
      'counts': counts,
      'note': note.isEmpty ? null : note,
    }, _key(action));
    if (result['expected_cash'] == null) throw invalidReply;
    _keys.remove(action);
    await refresh();
    return result;
  });

  // ----------------------------------------------------------------------- cart

  Future<void> _save = Future.value();

  /// Keeps the sale being rung up, so that closing the app loses nothing.
  Future<void> _saveCart() {
    final key = 'cart.$register', now = cart.isEmpty ? null : cart.toJson();
    _tell();
    return _save = _save.then((_) async {
      try {
        await (now == null ? store.remove(key) : store.write(key, now));
      } catch (_) {
        // The sale is still on the screen.
      }
    });
  }

  Future<void> add(
    Json row, {
    int quantity = unit,
    int? price,
    String? serial,
  }) {
    if (serial != null &&
        cart.lines.any((line) => line.serials.contains(serial))) {
      throw const ErpError('This unit is already in the sale.');
    }
    cart.add(row, quantity: quantity, price: price, serial: serial);
    return _saveCart();
  }

  Future<void> more(CartLine line, int quantity) {
    line.quantity = quantity;
    return _saveCart();
  }

  Future<void> discount(int hundredths) {
    cart.discount = hundredths;
    return _saveCart();
  }

  /// Takes units out of the sale. The ERP logs it with its reason, so it has to answer.
  /// Without [line] the whole sale is cancelled.
  Future<void> takeOut(
    CartLine? line,
    int quantity,
    String reason, {
    String? approval,
  }) => _run(() async {
    if (!online) {
      throw const ErpError(
        'Items cannot be removed without the ERP. Set this sale aside and start a new one.',
      );
    }
    final whole = line != null && quantity >= line.quantity;
    final amount = line == null
        ? cart.lines.fold(0, (sum, l) => sum + l.gross)
        : whole
        ? line.gross
        : line.gross -
              (CartLine.fromJson(
                line.toJson(),
              )..quantity = line.quantity - quantity).gross;
    final body = {
      'sessionId': session!['id'],
      'kind': line == null
          ? 'CART'
          : whole
          ? 'LINE'
          : 'QUANTITY',
      'description': line?.name ?? '${cart.lines.length} lines',
      if (line != null) 'quantity': amountOf(whole ? line.quantity : quantity),
      'amount': money(amount),
      'reason': reason,
      'cartId': cart.id,
      'lineKey': line?.key ?? '*',
      'overrideId': ?approval,
    };
    await api.pos('voids', body, _key('$body'));
    _keys.remove('$body');
    if (line == null) {
      cart = Cart();
    } else if (whole) {
      cart.lines.remove(line);
    } else {
      line.quantity -= quantity;
    }
    await _saveCart();
  });

  Future<Json> approve(Json need, String approver, String pin) => _run(
    () => api.pos('overrides', {
      'registerId': register,
      'action': need['action'],
      'subject': need['subject'],
      'amount': money(cents(need['amount']) ?? 0),
      'approverId': approver,
      'pin': pin,
    }, commandKey()),
  );

  // -------------------------------------------------------------------- finding

  /// What a scanned or typed code adds: the row, its quantity and its own unit code.
  Future<(Json, int, String?)> find(String typed) async {
    final code = typed.trim();
    Json? row;
    for (final item in pack?.rows('items') ?? <Json>[]) {
      if (item.label('sku', '').toLowerCase() == code.toLowerCase()) {
        row ??= item;
      }
      if (item['barcodes'] is! List) continue;
      for (final barcode in item.rows('barcodes')) {
        if (barcode['barcode'] == code) {
          row = pack!
              .rows('items')
              .firstWhere(
                (other) =>
                    other['item_id'] == item['item_id'] &&
                    other['unit'] == barcode['unit'],
                orElse: () => item,
              );
        }
      }
    }
    if (row != null) return (row, unit, null);
    if (online) {
      final found = await _run(() => api.tillScan(register!, code));
      return (
        found,
        micros(found['quantity']) ?? unit,
        found['unit_serial'] as String?,
      );
    }
    for (final one in pack!.rows('units')) {
      if ('${one["serial"]}'.toUpperCase() != code.toUpperCase()) continue;
      final serial = one['serial'] as String;
      final sold = await store.read('units.$register') as List? ?? [];
      if (sold.contains(serial)) {
        throw const ErpError('This unit was already sold on this device.');
      }
      final item = pack!
          .rows('items')
          .where((item) => item['item_id'] == one['item_id'])
          .firstOrNull;
      if (item != null) return (item, unit, serial);
    }
    throw const ErpError('No product has this code.', 404);
  }

  // ------------------------------------------------------------------- set aside

  /// Keeps the sale for later: in the ERP for every till, or on this device offline.
  Future<void> hold(String note) => _run(() async {
    if (online) {
      final body = {
        'sessionId': session!['id'],
        'note': note,
        'cart': cart.body(),
      };
      final action = 'park ${cart.id}';
      await api.pos('parked', body, _key(action));
      _keys.remove(action);
    } else {
      await store.write('aside.$register.${cart.id}', {
        'note': note,
        'total': priced.total,
        'cart': cart.toJson(),
      });
      aside = await store.list('aside.$register');
    }
    cart = Cart();
    await _saveCart();
    await _reread();
  });

  /// Renews the list of held sales. The next check does it when this fails.
  Future<void> _reread() async {
    if (!online) return;
    try {
      data = await api.till(register);
    } on ErpError {
      return;
    }
  }

  Future<void> resumeAside(Json row) => _run(() async {
    _needEmptyCart();
    final next = Cart.fromJson(row.object('cart'));
    // Saved as the current sale first: a crash never loses it.
    cart = next;
    await store.write('cart.$register', next.toJson());
    await store.remove('aside.$register.${next.id}');
    aside = await store.list('aside.$register');
  });

  Future<void> resumeHeld(Json row) => _run(() async {
    _needEmptyCart();
    final action = 'resume ${row["id"]}';
    final reply = await api.pos('parked/${row["id"]}/resume', {}, _key(action));
    final body = reply.object('cart');
    final next = Cart(
      parkedId: row['id'],
      discount: cents(body['saleDiscountPct']) ?? 0,
    );
    for (final line in body.rows('lines')) {
      final probe = CartLine(
        key: commandKey(),
        itemId: line['itemId'],
        chargeCode: line['chargeCode'],
        unitCode: line['unit'],
        name: '',
        sku: '',
        price: 0,
      );
      final found = packRow(pack, probe);
      final typed = cents(line['unitPrice']);
      next.lines.add(
        CartLine(
          key: probe.key,
          itemId: probe.itemId,
          chargeCode: probe.chargeCode,
          unitCode: probe.unitCode,
          name: found?.label('name') ?? line.label('itemId', 'Product'),
          sku: found?.label('sku', '') ?? '',
          price: typed ?? cents(found?['unit_price']) ?? 0,
          typed: typed != null,
          quantity: micros(line['quantity']) ?? unit,
          tracked: found?['serial_tracked'] == true,
          serials: [...?line['serials'] as List?],
        ),
      );
    }
    cart = next;
    await _saveCart();
    await _reread();
  });

  void _needEmptyCart() {
    if (!cart.isEmpty) {
      throw const ErpError('Finish or set aside the current sale first.');
    }
  }

  // --------------------------------------------------------------------- paying

  /// The ERP's own price of the sale. It may ask for approvals.
  Future<Json> quote() => _run(() => api.quote(register!, cart.body()));

  double get discountLimit => registerInfo['max_discount_pct'] == null
      ? 0
      : registerInfo.number('max_discount_pct').toDouble();

  /// Why this sale cannot be finished without the ERP, or null.
  String? get offlineSaleProblem {
    if (offlineProblem case final why?) return why;
    if (cart.parkedId != null) {
      return 'A sale held in the ERP can only be finished online.';
    }
    if (cart.discount > discountLimit * 100) {
      return 'This discount needs a supervisor, which works only online.';
    }
    for (final line in cart.lines) {
      final row = packRow(pack, line);
      if (row == null) return 'Not in the saved prices: ${line.name}';
      if (row['availability'] == 'MADE_TO_ORDER') {
        return 'Made to order, only online: ${line.name}';
      }
    }
    if (priced.total <= 0) return 'A sale without a payment works only online.';
    return null;
  }

  /// Finishes the sale for [total], which the cashier saw. Cash is what was handed over.
  Future<Sold> pay(int total, {int cash = 0, Json? card}) => _run(() async {
    final cardPaid = card == null ? 0 : cents(card['amount'])!;
    final tenders = [
      ?card,
      if (cash > 0) {'methodId': method('CASH')!['id'], 'amount': money(cash)},
    ];
    final change = cash + cardPaid - total;
    return online
        ? _payOnline(total, change, tenders)
        : _payOffline(total, change, tenders);
  });

  Future<Sold> _payOnline(int total, int change, List<Json> tenders) async {
    final entry = {
      'key': commandKey(),
      'total': total,
      'register': register,
      'at': DateTime.now().toUtc().toIso8601String(),
      'cart': cart.toJson(),
      'body': {
        'sessionId': session!['id'],
        'cart': cart.body(),
        'tenders': tenders,
        'expectedTotal': money(total),
        'parkedId': cart.parkedId,
      },
    };
    final saved = 'unconfirmed.${entry["key"]}';
    // Saved before it is sent. Whatever happens next, this sale is recorded once.
    await store.write(saved, entry);
    Json? receipt;
    try {
      receipt = await api.pos(
        'sales',
        entry['body'] as Json,
        entry['key'] as String,
      );
      receipt.object('sale');
    } on ErpError catch (e) {
      if (!e.sent || !e.unreachable) {
        await store.remove(saved);
        if (!e.sent && e.unreachable) {
          throw const ErpError(
            'The ERP stopped answering. Nothing was recorded. Check the total and finish the sale again.',
          );
        }
        rethrow;
      }
      unconfirmed = await store.list('unconfirmed');
      _lost();
    }
    if (receipt != null) {
      await store.remove(saved);
      unconfirmed = await store.list('unconfirmed');
    }
    cart = Cart();
    await _saveCart();
    return Sold(total, change, receipt);
  }

  Future<Sold> _payOffline(int total, int change, List<Json> tenders) async {
    if (offlineSaleProblem case final why?) throw ErpError(why);
    final p = pack!, at = DateTime.now().toUtc(), sale = priced;
    if (sale.total != total) {
      throw const ErpError('The total changed. Check it and finish again.');
    }
    final block = p.object('block');
    final no = await store.lastUsed(register!, block) + 1;
    if (no > block.number('last_no')) {
      throw const ErpError(
        'This device has no offline receipt numbers left. Connect to get more.',
      );
    }
    final number = '${block["prefix"]}${"$no".padLeft(6, "0")}';
    final soldAt = at.toIso8601String();
    final receipt = _receipt(sale, tenders, change, number, soldAt);
    await store.keep(register!, block, {
      'key': commandKey(),
      'number': number,
      'total': total,
      'cashier': user['name'],
      'body': {
        'registerId': register,
        'sessionId': p.object('session')['id'],
        'blockId': block['id'],
        'deviceId': await store.device(),
        'offlineNo': no,
        'number': number,
        'soldAt': soldAt,
        'packVersion': p['version'],
        'cart': cart.body(sale.markdowns),
        'packPrices': [for (final line in cart.lines) money(line.price)],
        'tenders': tenders,
        'expectedTotal': money(total),
      },
    });
    used = no;
    final serials = [for (final line in cart.lines) ...line.serials];
    if (serials.isNotEmpty) {
      final sold = await store.read('units.$register') as List? ?? [];
      await store.write('units.$register', [...sold, ...serials]);
    }
    queue = await store.waiting();
    cart = Cart();
    await _saveCart();
    return Sold(total, change, receipt, offline: true);
  }

  Json _receipt(
    Priced sale,
    List<Json> tenders,
    int change,
    String number,
    String at,
  ) {
    final info = pack!.object('register'), shift = pack!.object('session');
    final taxes = <String, (int, int)>{};
    for (final (i, code) in sale.codes.indexed) {
      if (code.isEmpty) continue;
      final (net, tax) = taxes[code] ?? (0, 0);
      taxes[code] = (net + sale.amounts[i], tax + sale.taxes[i]);
    }
    return {
      'offline': true,
      'sale': {
        'number': number,
        'company': user.object('company')['name'],
        'completed_at': at,
        'cashier': user['name'],
        'session_number': shift['number'],
        'business_date': pack!['business_date'],
        'register_name': info['name'],
        'register_code': info['code'],
        'receipt_language': info['receipt_language'],
        'header_text': info['header_text'],
        'footer_text': info['footer_text'],
        'prices_include_tax': info['prices_include_tax'] != false,
        'subtotal': money(sale.subtotal),
        'discount_total': money(sale.discount),
        'tax_amount': money(sale.tax),
        'total_amount': money(sale.total),
        'change_amount': money(change),
        'status': 'COMPLETED',
      },
      'lines': [
        for (final (i, line) in cart.lines.indexed)
          {
            'description': line.name,
            'sku': line.sku,
            'quantity': amountOf(line.quantity),
            'unit': line.unitCode ?? '',
            'unit_price': money(line.price),
            'tax_code': sale.codes[i],
            'amount': money(sale.amounts[i]),
            if (line.serials.isNotEmpty) 'serials': line.serials,
          },
      ],
      'tenders': [
        for (final tender in tenders)
          for (final how in pack!.rows('methods'))
            if (how['id'] == tender['methodId'])
              {
                'name': how['name'],
                'type': how['type'],
                'amount': tender['amount'],
                'tendered': tender['amount'],
                'card_last4': tender['cardLast4'],
                'approval_code': tender['approvalCode'],
              },
      ],
      'tax': [
        // With the tax inside the price, only the ERP works out its part.
        if (info['prices_include_tax'] == false)
          for (final MapEntry(key: code, value: (net, tax)) in taxes.entries)
            {'code': code, 'net_amount': money(net), 'tax_amount': money(tax)},
      ],
    };
  }

  // ------------------------------------------------------- payments without answer

  /// Sends unconfirmed payments again with their own keys. The ERP records each once,
  /// or answers with the receipt it already made.
  Future<void> _confirmPayments() async {
    for (final entry in [...unconfirmed]) {
      if (entry['refused'] != null) continue;
      final saved = 'unconfirmed.${entry["key"]}';
      try {
        final reply = await api.pos(
          'sales',
          entry.object('body'),
          entry['key'],
        );
        final number = reply.object('sale').label('number');
        await store.remove(saved);
        news = 'The payment was recorded: $number';
      } on ErpError catch (e) {
        if (e.unreachable) break;
        // Without access nobody knows whether it was recorded.
        if (const [401, 403, 404, 408, 429].contains(e.status)) continue;
        await store.write(saved, {...entry, 'refused': e.message});
      }
    }
    unconfirmed = await store.list('unconfirmed');
  }

  /// Brings back a sale the ERP did not record, to finish it again.
  Future<void> ringAgain(Json entry) => _run(() async {
    _needEmptyCart();
    final old = Cart.fromJson(entry.object('cart'));
    cart = Cart(
      lines: old.lines,
      discount: old.discount,
      parkedId: old.parkedId,
    );
    await store.write('cart.$register', cart.toJson());
    await store.remove('unconfirmed.${entry["key"]}');
    unconfirmed = await store.list('unconfirmed');
  });

  Future<void> retryRefused() => _run(() async {
    await store.retryRefused();
    queue = await store.waiting();
    await refresh();
  });
}
