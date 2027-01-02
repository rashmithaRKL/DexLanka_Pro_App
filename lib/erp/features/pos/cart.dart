import 'dart:math';

import '../../core/api.dart';
import '../../core/components.dart';

/// Till arithmetic in whole cents and millionths of a unit, never in floating point.
/// The ERP prices every online sale; these sums follow its steps exactly, so that an
/// offline sale charges what the ERP would have charged.
int _share(int a, int b, int divisor, {bool up = true}) {
  final d = BigInt.from(divisor);
  final value = BigInt.from(a) * BigInt.from(b);
  return ((up ? value + d ~/ BigInt.two : value) ~/ d).toInt();
}

const unit = 1000000;

int? _decimal(Object? value, int places) {
  final text = value is num
      ? value.toStringAsFixed(places)
      : '${value ?? ""}'.trim().replaceAll(',', '');
  final match = RegExp(r'^(\d{1,12})(?:\.(\d*))?$').firstMatch(text);
  if (match == null) return null;
  final fraction = (match[2] ?? '').replaceFirst(RegExp(r'0+$'), '');
  if (fraction.length > places) return null;
  return int.parse(match[1]!) * pow(10, places).toInt() +
      int.parse('0${fraction.padRight(places, "0")}');
}

/// An amount in cents, or null when it is not one.
int? cents(Object? value) => _decimal(value, 2);

/// A quantity in millionths, or null when it is not one.
int? micros(Object? value) => _decimal(value, 6);

String money(int cents) =>
    '${cents ~/ 100}.${'${cents % 100}'.padLeft(2, '0')}';
String amountOf(int micros) {
  final fraction = '${micros % unit}'
      .padLeft(6, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${micros ~/ unit}${fraction.isEmpty ? "" : ".$fraction"}';
}

class CartLine {
  CartLine({
    required this.key,
    required this.itemId,
    required this.chargeCode,
    required this.unitCode,
    required this.name,
    required this.sku,
    required this.price,
    this.quantity = unit,
    this.typed = false,
    this.tracked = false,
    List<String>? serials,
  }) : serials = serials ?? [];

  factory CartLine.fromJson(Json row) => CartLine(
    key: row['key'],
    itemId: row['itemId'],
    chargeCode: row['chargeCode'],
    unitCode: row['unit'],
    name: row['name'],
    sku: row['sku'],
    price: row['price'],
    quantity: row['quantity'],
    typed: row['typed'] == true,
    tracked: row['tracked'] == true,
    serials: (row['serials'] as List).cast<String>(),
  );

  final String key, name, sku;
  final String? itemId, chargeCode, unitCode;

  /// Cents for one unit. [typed] when the cashier entered it for an open price.
  final int price;
  final bool typed;

  /// Every unit has its own code, which the sale records.
  final bool tracked;
  final List<String> serials;
  int quantity;

  int get gross => _share(quantity, price, unit);

  Json toJson() => {
    'key': key,
    'itemId': itemId,
    'chargeCode': chargeCode,
    'unit': unitCode,
    'name': name,
    'sku': sku,
    'price': price,
    'quantity': quantity,
    'typed': typed,
    'tracked': tracked,
    'serials': serials,
  };
}

class Cart {
  Cart({String? id, List<CartLine>? lines, this.discount = 0, this.parkedId})
    : id = id ?? commandKey(),
      lines = lines ?? [];

  factory Cart.fromJson(Json json) => Cart(
    id: json['id'],
    lines: [for (final row in json.rows('lines')) CartLine.fromJson(row)],
    discount: json['discount'],
    parkedId: json['parkedId'],
  );

  /// Names this cart in the ERP's log of removed lines.
  final String id;
  final List<CartLine> lines;

  /// Discount on the whole sale, in hundredths of a percent.
  int discount;

  /// The held sale this cart came from.
  final String? parkedId;

  /// Supervisor approvals given for this cart. They expire, so they are not saved.
  final approvals = <Json>[];

  bool get isEmpty => lines.isEmpty;
  int get units => lines.fold(0, (sum, line) => sum + line.quantity);

  Json toJson() => {
    'id': id,
    'lines': [for (final line in lines) line.toJson()],
    'discount': discount,
    'parkedId': parkedId,
  };

  /// Adds a row of the catalogue, a quick key or a scan.
  CartLine add(Json row, {int quantity = unit, int? price, String? serial}) {
    final typed = row['open_price'] == true;
    final itemId = row['item_id'] as String?;
    final unitCode = row['unit'] as String?;
    final tracked = row['serial_tracked'] == true || serial != null;
    final charge = row['charge_code'] as String?;
    if (!typed) {
      for (final line in lines) {
        if (line.itemId == itemId &&
            line.chargeCode == charge &&
            line.unitCode == unitCode &&
            !line.typed) {
          line.quantity += quantity;
          if (serial != null) line.serials.add(serial);
          return line;
        }
      }
    }
    final line = CartLine(
      key: commandKey(),
      itemId: itemId,
      chargeCode: charge,
      unitCode: unitCode,
      name: row.label('name', row.label('label')),
      sku: row.label('sku', charge ?? ''),
      price: typed ? price! : cents(row['unit_price']) ?? 0,
      quantity: quantity,
      typed: typed,
      tracked: tracked,
      serials: [?serial],
    );
    lines.add(line);
    return line;
  }

  /// The request the ERP prices, holds or completes. [markdowns] only for a sale
  /// taken offline: online the ERP gives them itself.
  Json body([List<int>? markdowns]) => {
    'customerId': null,
    'lines': [
      for (final (i, line) in lines.indexed)
        {
          'itemId': line.itemId,
          'chargeCode': line.chargeCode,
          'unit': line.unitCode,
          'quantity': amountOf(line.quantity),
          'unitPrice': line.typed ? money(line.price) : null,
          'discountPct': null,
          'discountAmount': markdowns == null || markdowns[i] == 0
              ? null
              : money(markdowns[i]),
          if (line.serials.isNotEmpty) 'serials': line.serials,
        },
    ],
    'saleDiscountPct': discount == 0 ? null : money(discount),
    'saleDiscountAmount': null,
    'overrideIds': [for (final approval in approvals) approval['id']],
  };
}

Json? packRow(Json? pack, CartLine line) {
  if (pack == null) return null;
  for (final row in pack.rows('items')) {
    if (line.itemId == null
        ? row['item_id'] == null && row['charge_code'] == line.chargeCode
        : row['item_id'] == line.itemId &&
              (line.unitCode == null || row['unit'] == line.unitCode)) {
      return row;
    }
  }
  return null;
}

/// What a cart costs at the prices kept on this device.
class Priced {
  Priced(Cart cart, Json? pack, DateTime at)
    : markdowns = _markdowns(cart, pack, at) {
    final inclusive =
        pack == null || pack.object('register')['prices_include_tax'] != false;
    // The ERP rounds tax on each line, or once for each tax code of the sale.
    final once = pack?['rounding'] == 'PER_DOCUMENT';
    final running = <String, int>{};
    final afterLine = [
      for (final (i, line) in cart.lines.indexed) line.gross - markdowns[i],
    ];
    subtotal = cart.lines.fold(0, (sum, line) => sum + line.gross);
    final left = afterLine.fold(0, (sum, amount) => sum + amount);
    final off = _share(left, cart.discount, 10000);
    discount = subtotal - left + off;
    var spread = 0;
    for (final (i, line) in cart.lines.indexed) {
      var share = 0;
      if (off > 0 && left > 0) {
        share = i == cart.lines.length - 1
            ? off - spread
            : _share(off, afterLine[i], left, up: false);
        spread += share;
      }
      final amount = afterLine[i] - share;
      final row = packRow(pack, line);
      final rate = ((num.tryParse('${row?["tax_rate"]}') ?? 0) * 10000).round();
      amounts.add(amount);
      final code = '${row?["tax_code"] ?? ""}';
      codes.add(code);
      final before = once ? running[code] ?? 0 : 0;
      running[code] = before + amount;
      taxes.add(
        inclusive
            ? 0
            : _share(before + amount, rate, unit) - _share(before, rate, unit),
      );
    }
    tax = taxes.fold(0, (sum, amount) => sum + amount);
    total = left - off + tax;
  }

  /// Per line: the markdown, the amount after discounts, its tax and its tax code.
  final List<int> markdowns;
  final amounts = <int>[], taxes = <int>[];
  final codes = <String>[];
  late final int subtotal, discount, tax, total;

  /// Day-old units first, then the evening rule on the rest, as the ERP gives them.
  static List<int> _markdowns(Cart cart, Json? pack, DateTime at) {
    final out = List.filled(cart.lines.length, 0);
    if (pack?['markdowns'] is! Json) return out;
    final rules = pack!.object('markdowns');
    final time = colomboTime(at).toIso8601String().substring(11, 16);
    String? clock(Json rule, String field) => switch (rule[field]) {
      final String text when text.length >= 5 => text.substring(0, 5),
      _ => null,
    };
    bool open(Json rule) {
      final start = clock(rule, 'starts_at'), end = clock(rule, 'ends_at');
      return start == null ||
          (time.compareTo(start) >= 0 &&
              (end == null || time.compareTo(end) < 0));
    }

    final evening = {
      for (final rule in rules.rows('evening').reversed) rule['item_id']: rule,
    };
    final old = {
      for (final rule in rules.rows('day_old').reversed) rule['item_id']: rule,
    };
    final left = {
      for (final rule in old.entries)
        rule.key: micros(rule.value['quantity']) ?? 0,
    };
    for (final (i, line) in cart.lines.indexed) {
      final rule = evening[line.itemId], day = old[line.itemId];
      if (line.itemId == null || line.gross <= 0) continue;
      final base = (rule ?? const {})['uom'] ?? (day ?? const {})['uom'];
      if (line.unitCode != null && line.unitCode != base) continue;
      final eveningPct = rule != null && open(rule)
          ? cents(rule['percent']) ?? 0
          : 0;
      var dayQuantity = 0, dayPct = 0;
      if (day != null && open(day)) {
        dayQuantity = min(left[line.itemId]!, line.quantity);
        left[line.itemId] = left[line.itemId]! - dayQuantity;
        dayPct = max(cents(day['percent']) ?? 0, eveningPct);
      }
      final weighted =
          BigInt.from(dayQuantity) * BigInt.from(dayPct) +
          BigInt.from(line.quantity - dayQuantity) * BigInt.from(eveningPct);
      final divisor = BigInt.from(line.quantity) * BigInt.from(10000);
      final amount =
          (BigInt.from(line.gross) * weighted + divisor ~/ BigInt.two) ~/
          divisor;
      out[i] = min(amount.toInt(), line.gross);
    }
    return out;
  }
}

/// Notes a customer is likely to hand over for [due].
List<int> quickCash(int due) {
  if (due <= 0) return [];
  int up(int step) => (due + step - 1) ~/ step * step;
  return {
    due,
    for (final note in [100, 500, 1000, 5000]) up(note * 100),
  }.toList()..sort();
}

/// Approvals the ERP asks for that nobody has given yet. Each covers one need.
List<Json> missingApprovals(List<Json> needed, List<Json> given) {
  final left = [...given];
  return [
    for (final need in needed)
      if (!_take(left, need)) need,
  ];
}

bool _take(List<Json> given, Json need) {
  final i = given.indexWhere(
    (row) =>
        row['action'] == need['action'] &&
        row['subject'] == need['subject'] &&
        cents(row['amount']) == cents(need['amount']),
  );
  if (i >= 0) given.removeAt(i);
  return i >= 0;
}
