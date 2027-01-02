import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/printing/slip.dart';

/// The ERP's receipt wording in English, Sinhala and Tamil. It follows the till's
/// receipt language, not the language of this app.
const _words = {
  'receipt': ('Receipt', 'රිසිට්පත', 'ரசீது'),
  'session': ('Session', 'මාරුව', 'ஷிப்ட்'),
  'businessDate': ('business date', 'ව්‍යාපාරික දිනය', 'வணிக நாள்'),
  'customer': ('Customer', 'පාරිභෝගිකයා', 'வாடிக்கையாளர்'),
  'invoice': ('Invoice', 'ඉන්වොයිසිය', 'விலைப்பட்டியல்'),
  'pickup': ('Pickup', 'ලබා ගැනීම', 'பெறுதல்'),
  'discount': ('discount', 'වට්ටම', 'தள்ளுபடி'),
  'subtotal': ('Subtotal', 'උප එකතුව', 'உப மொத்தம்'),
  'discounts': ('Discounts', 'වට්ටම්', 'தள்ளுபடிகள்'),
  'taxIncluded': ('Tax included', 'බදු ඇතුළත්', 'வரி உட்பட'),
  'tax': ('Tax', 'බදු', 'வரி'),
  'total': ('TOTAL', 'මුළු මුදල', 'மொத்தம்'),
  'change': ('Change', 'ඉතිරිය', 'மீதி'),
  'thanks': ('Thank you', 'ස්තූතියි', 'நன்றி'),
  'copy': ('COPY', 'පිටපත', 'நகல்'),
  'voided': ('VOIDED', 'අවලංගු කළා', 'ரத்து செய்யப்பட்டது'),
  'offline': (
    'OFFLINE SALE · WILL SYNC',
    'නොබැඳි විකුණුම · පසුව යාවත්කාලීන වේ',
    'ஆஃப்லைன் விற்பனை · பின்னர் ஒத்திசைக்கப்படும்',
  ),
  'reprint': (
    'REPRINT · Attempt {0}',
    'නැවත මුද්‍රණය · උත්සාහය {0}',
    'மறு அச்சு · முயற்சி {0}',
  ),
  'taxOn': ('{0} on {1}', '{1} මත {0}', '{1} மீது {0}'),
  'code': ('Code', 'කේතය', 'குறியீடு'),
  'warranty': (
    'Warranty {0} months',
    'වගකීම මාස {0}',
    'உத்தரவாதம் {0} மாதங்கள்',
  ),
  'warrantyMonth': ('Warranty 1 month', 'වගකීම මාස 1', 'உத்தரவாதம் 1 மாதம்'),
  'until': ('until {0}', '{0} දක්වා', '{0} வரை'),
};

num _number(Object? value) => num.tryParse('${value ?? ""}') ?? 0;

/// Till money: always two decimals.
String _amount(Object? value) {
  final parts = _number(value).toStringAsFixed(2).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '$whole.${parts.last}';
}

String _quantity(Object? value) =>
    _number(value).toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');

/// Lays out a receipt like the ERP's web receipt, for paper [width] dots wide.
Slip receiptSlip(Json receipt, int width) {
  final sale = receipt.object('sale');
  final language = sale['receipt_language'];
  final local = const ['SI', 'TA', 'EN_SI'].contains(language);
  final slip = Slip(width, local: local);
  String field(Json row, String name) => '${row[name] ?? ""}'.trim();
  String w(String word, [List<String> values = const []]) {
    final (en, si, ta) = _words[word]!;
    final text = switch (language) {
      'SI' => si,
      'TA' => ta,
      'EN_SI' => '$en / $si',
      _ => en,
    };
    return text.replaceAllMapped(
      RegExp(r'\{(\d)\}'),
      (slot) => values[int.parse(slot[1]!)],
    );
  }

  String when(String value) {
    final at = DateTime.tryParse(value);
    if (at == null) return value;
    final t = colomboTime(at);
    String two(int n) => '$n'.padLeft(2, '0');
    const months = [
      ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
      ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
    ];
    final day = local
        ? '${two(t.day)}/${two(t.month)}/${t.year}'
        : '${two(t.day)} ${months[t.month - 1]} ${t.year}';
    return '$day, ${two(t.hour)}:${two(t.minute)}';
  }

  void marks() {
    final attempt = _number(receipt['print_attempt']);
    if (receipt['offline'] == true) {
      slip.box(w('offline'));
    } else if (receipt['copy'] == true) {
      slip.box(w('copy'));
    } else if (attempt > 1) {
      slip.box(w('reprint', ['$attempt']));
    }
  }

  slip.text(field(sale, 'company'), scale: 1.35, bold: true, center: true);
  for (final line in field(sale, 'header_text').split('\n')) {
    slip.text(line, center: true);
  }
  slip
    ..text(
      '${field(sale, "register_name")} (${field(sale, "register_code")})',
      center: true,
    )
    ..rule()
    ..text('${w("receipt")} ${field(sale, "number")}')
    ..text('${when(field(sale, "completed_at"))} · ${field(sale, "cashier")}')
    ..text(
      '${w("session")} ${field(sale, "session_number")} · '
      '${w("businessDate")} ${field(sale, "business_date")}',
    );
  if (field(sale, 'customer_name').isNotEmpty) {
    slip.text('${w("customer")}: ${field(sale, "customer_name")}');
    if (field(sale, 'invoice_number').isNotEmpty) {
      slip.text('${w("invoice")} ${field(sale, "invoice_number")}');
    }
  }
  if (field(sale, 'pickup_number').isNotEmpty) {
    slip.text('${w("pickup")} ${field(sale, "pickup_number")}');
  }
  marks();
  if (sale['status'] == 'VOIDED') slip.box(w('voided'));
  slip.rule();

  for (final line in receipt.rows('lines')) {
    final discount =
        _number(line['line_discount']) + _number(line['sale_discount']);
    slip.text(field(line, 'description'));
    if (field(line, 'sku').isNotEmpty) {
      slip.text(field(line, 'sku'), scale: .88);
    }
    slip.pair(
      '${_quantity(line["quantity"])} ${field(line, "unit")} × '
              '${_amount(line["unit_price"])} ${field(line, "tax_code")}'
          .trim(),
      _amount(line['amount']),
      scale: .92,
    );
    if (discount != 0) {
      slip.pair(w('discount'), _amount(-discount), scale: .92, indent: 16);
    }
    if (line['serials'] case final List serials when serials.isNotEmpty) {
      final label = line['serial_format'] == 'IMEI' ? 'IMEI' : w('code');
      slip.text('$label: ${serials.join(", ")}', scale: .92, indent: 16);
    }
    if (line['warranty'] case final Json warranty
        when _number(warranty['months']) != 0) {
      final months = _quantity(warranty['months']);
      final type = field(warranty, 'type').toLowerCase();
      final until = field(warranty, 'ends_on');
      slip.text(
        [
          months == '1' ? w('warrantyMonth') : w('warranty', [months]),
          if (type.isNotEmpty) '($type)',
          if (until.isNotEmpty) w('until', [until]),
        ].join(' '),
        scale: .92,
        indent: 16,
      );
    }
  }
  slip
    ..rule()
    ..pair(w('subtotal'), _amount(sale['subtotal']));
  if (_number(sale['discount_total']) != 0) {
    slip.pair(w('discounts'), _amount(-_number(sale['discount_total'])));
  }
  // Offline, only the ERP knows how much of the price is tax.
  if (receipt['offline'] != true || sale['prices_include_tax'] != true) {
    slip.pair(
      w(sale['prices_include_tax'] == true ? 'taxIncluded' : 'tax'),
      _amount(sale['tax_amount']),
    );
  }
  slip
    ..pair(w('total'), _amount(sale['total_amount']), scale: 1.2, bold: true)
    ..rule();
  for (final tender in receipt.rows('tenders')) {
    final cash = tender['type'] == 'CASH' && _number(tender['tendered']) != 0;
    slip.pair(
      field(tender, 'name'),
      _amount(tender[cash ? 'tendered' : 'amount']),
    );
    final detail = [
      if (field(tender, 'card_last4').isNotEmpty)
        '**** ${field(tender, "card_last4")}',
      field(tender, 'reference'),
      field(tender, 'approval_code'),
      // The web prints these in English too.
      switch (tender['transfer_status']) {
        'PENDING' => 'Transfer pending verification',
        'VERIFIED' => 'Transfer verified',
        'REJECTED' || 'EXPIRED' => 'Transfer not received',
        _ => '',
      },
    ].where((text) => text.isNotEmpty).join(' ');
    slip.text(detail, scale: .88);
  }
  if (_number(sale['change_amount']) != 0) {
    slip.pair(w('change'), _amount(sale['change_amount']));
  }
  final tax = receipt.rows('tax');
  if (tax.isNotEmpty) slip.rule();
  for (final row in tax) {
    slip.pair(
      w('taxOn', [field(row, 'code'), _amount(row['net_amount'])]),
      _amount(row['tax_amount']),
      scale: .92,
    );
  }
  marks();
  slip.rule();
  final footer = field(sale, 'footer_text');
  for (final line in (footer.isEmpty ? w('thanks') : footer).split('\n')) {
    slip.text(line, center: true);
  }
  return slip;
}

/// Uses the same way of printing as a receipt, so that a good test means good receipts.
Slip testSlip(String company, int width, String paper) => Slip(width)
  ..text(company, scale: 1.35, bold: true, center: true)
  ..text('Printer test', center: true)
  ..rule()
  ..pair('|<', '>|', bold: true)
  ..text('Both marks above must print. Paper: $paper')
  ..rule()
  ..text('English · සිංහල අකුරු · தமிழ் எழுத்துகள்')
  ..pair('Total', _amount(1234.5), scale: 1.2, bold: true)
  ..box('OK');
