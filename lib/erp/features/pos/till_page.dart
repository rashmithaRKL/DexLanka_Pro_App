import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../theme/app_theme.dart';
import '../../../utils/format.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/language.dart';
import '../printing/printers.dart';
import 'cart.dart';
import 'pay_page.dart';
import 'till.dart';
import 'till_store.dart';

String tillMoney(Json user, int cents) => formatMoney(
  cents / 100,
  currency: user.object('tenant').label('currency'),
  cents: true,
);

/// Asks a supervisor for the approval [need] on this device. Null when cancelled.
Future<Json?> askApproval(BuildContext context, Till till, Json need) async {
  try {
    final people = (await till.api.approvers(till.register!)).rows('items');
    if (!context.mounted) return null;
    if (people.isEmpty) {
      notifyUser(context, 'No supervisor has set a PIN. Set one on the web.');
      return null;
    }
    final answers = await askFor(
      context,
      'Supervisor approval',
      need.label('reason', ''),
      [
        Ask(
          'Supervisor',
          required: true,
          initial: people.length == 1 ? people.single['id'] : '',
          options: {for (final row in people) row['id']: row.label('name')},
        ),
        const Ask('PIN', required: true, secret: true),
      ],
      'Approve',
    );
    if (answers == null) return null;
    return await till.approve(need, answers.first, answers.last);
  } on ErpError catch (e) {
    if (context.mounted) notifyUser(context, e.message);
    return null;
  }
}

/// The till: tap products, take the payment, hand over the receipt. It goes on
/// selling when the ERP does not answer.
class TillPage extends StatefulWidget {
  const TillPage(
    this.api,
    this.user, {
    super.key,
    this.alone = false,
    this.till,
  });
  final ErpApi api;
  final Json user;

  /// Opened with the offline code, without a sign-in.
  final bool alone;
  final Till? till;
  @override
  State<TillPage> createState() => _TillPageState();
}

class _TillPageState extends State<TillPage> with WidgetsBindingObserver {
  late final till =
      widget.till ?? Till(widget.api, widget.user, alone: widget.alone);
  final search = TextEditingController(), float = TextEditingController();
  final searchFocus = FocusNode();
  String? category;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    till.addListener(changed);
    till.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    till.removeListener(changed);
    till.dispose();
    search.dispose();
    float.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !till.busy) till.check();
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    final news = till.news;
    if (news != null) {
      till.news = null;
      notifyUser(context, news);
    }
  }

  /// Runs an action and shows why it failed.
  Future<bool> attempt(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on ErpError catch (e) {
      if (mounted) notifyUser(context, e.message);
      return false;
    }
  }

  // --------------------------------------------------------------------- adding

  /// Adds a product, asking for what it still needs. Answers what was added.
  Future<String?> addRow(
    Json row, {
    int quantity = unit,
    String? serial,
  }) async {
    if (row['serial_tracked'] == true && serial == null) {
      final answer = await askFor(
        context,
        row.label('name', row.label('label')),
        'Each unit has its own code. Scan or type it.',
        const [Ask('Unit code', required: true, max: 60)],
        'Add',
      );
      if (answer == null) return null;
      serial = answer.single;
    }
    int? price;
    if (row['open_price'] == true) {
      if (!mounted) return null;
      final low = cents(row['min_price']), high = cents(row['max_price']);
      final answer = await askFor(
        context,
        row.label('name', row.label('label')),
        '',
        const [Ask('Price', required: true, number: true)],
        'Add',
        check: (values) {
          final value = cents(values.single);
          if (value == null) return 'Enter an amount like 1250.50';
          if ((low != null && value < low) || (high != null && value > high)) {
            return 'The price must be from ${money(low ?? 0)} to ${high == null ? "—" : money(high)}';
          }
          return null;
        },
      );
      if (answer == null) return null;
      price = cents(answer.single);
    }
    if (row['prescription_required'] == true && mounted) {
      notifyUser(context, 'Check the prescription before selling this.');
    }
    await till.add(row, quantity: quantity, price: price, serial: serial);
    return row.label('name', row.label('label'));
  }

  Future<String?> addCode(String code) async {
    final (row, quantity, serial) = await till.find(code);
    if (!mounted) return null;
    return addRow(row, quantity: quantity, serial: serial);
  }

  Future<void> submitSearch(String text) async {
    if (text.trim().isEmpty) return;
    final shown = tiles();
    await attempt(() async {
      try {
        await addCode(text);
      } on ErpError catch (e) {
        // Typing part of a name and pressing enter picks the only match.
        if (shown.length != 1 || e.status != 404) rethrow;
        await addRow(shown.single);
      }
      search.clear();
    });
    searchFocus.requestFocus();
  }

  /// A quick key with what the catalogue knows about its product.
  List<Json> get quick => [
    for (final key
        in till.data?['quick_keys'] is List
            ? till.data!.rows('quick_keys')
            : <Json>[])
      {
        ...key,
        for (final row in till.pack?.rows('items') ?? <Json>[])
          if (row['item_id'] == key['item_id'] &&
              row['charge_code'] == key['charge_code'] &&
              (key['unit'] == null || key['unit'] == row['unit']))
            ...row,
        'label': key['label'],
      },
  ];

  static const quickName = 'Quick keys', other = 'Other';
  List<Json> tiles() {
    final items = till.pack?.rows('items') ?? [];
    final words = search.text.trim().toLowerCase();
    if (words.isNotEmpty) {
      return [
        for (final row in items)
          if (row.label('name').toLowerCase().contains(words) ||
              row.label('sku', '').toLowerCase().contains(words))
            row,
      ];
    }
    final name = category ?? (quick.isEmpty ? null : quickName);
    if (name == quickName) return quick;
    return [
      for (final row in items)
        if (name == null || row.label('category', other) == name) row,
    ];
  }

  // -------------------------------------------------------------------- actions

  Future<void> removeUnits(CartLine? line, int quantity) async {
    if (!till.online) {
      return notifyUser(
        context,
        'Items cannot be removed without the ERP. Set this sale aside and start a new one.',
      );
    }
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Txt(
                line == null
                    ? 'Cancel this sale'
                    : '${line.name} · −${amountOf(quantity)}',
                size: 18,
                weight: bold,
              ),
              const SizedBox(height: 6),
              const Txt('Choose a reason. The ERP records it.'),
              const SizedBox(height: 12),
              // The ERP's own wording, so that its reports group them.
              for (final reason in switch (line) {
                null => const [
                  'Customer left',
                  'Customer changed mind',
                  'Payment declined',
                ],
                _ when quantity >= line.quantity => const [
                  'Scanned in error',
                  'Customer changed mind',
                  'Damaged item',
                  'Price query',
                ],
                _ => const [
                  'Scanned too many',
                  'Customer changed mind',
                  'Damaged item',
                  'Not enough stock',
                ],
              })
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: () => Navigator.pop(sheet, reason),
                    child: Words(reason),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await till.takeOut(line, quantity, reason);
    } on ErpError catch (e) {
      if (!mounted) return;
      if (e.data['code'] != 'OVERRIDE_REQUIRED') {
        return notifyUser(context, e.message);
      }
      final needs = e.data.rows('overrides');
      final given = await askApproval(context, till, needs.first);
      if (given == null || !mounted) return;
      await attempt(
        () => till.takeOut(line, quantity, reason, approval: given['id']),
      );
    }
  }

  Future<void> changeQuantity(CartLine line) async {
    if (line.tracked) {
      return notifyUser(context, 'Scan each unit of this product.');
    }
    final answer = await askFor(context, line.name, '', [
      Ask(
        'Quantity',
        required: true,
        number: true,
        initial: amountOf(line.quantity),
      ),
    ], 'Save');
    final next = answer == null ? null : micros(answer.single);
    if (next == null || next == line.quantity || !mounted) return;
    if (next > line.quantity) {
      await till.more(line, next);
    } else {
      await removeUnits(line, line.quantity - next);
    }
  }

  Future<void> addOne(CartLine line) async {
    if (!line.tracked) return till.more(line, line.quantity + unit);
    await attempt(
      () => addRow({
        'item_id': line.itemId,
        'unit': line.unitCode,
        'name': line.name,
        'sku': line.sku,
        'unit_price': money(line.price),
        'serial_tracked': true,
      }),
    );
  }

  Future<void> editDiscount() async {
    final answer = await askFor(
      context,
      'Discount on the whole sale',
      'Above ${formatNumber(till.discountLimit)}% a supervisor must approve.',
      [
        Ask(
          'Percent',
          number: true,
          initial: till.cart.discount == 0 ? '' : money(till.cart.discount),
        ),
      ],
      'Save',
      check: (values) {
        final value = values.single.isEmpty ? 0 : cents(values.single);
        return value == null || value > 10000
            ? 'Enter a percentage from 0 to 100'
            : null;
      },
    );
    if (answer == null) return;
    await till.discount(answer.single.isEmpty ? 0 : cents(answer.single)!);
  }

  Future<void> hold() async {
    final answer = await askFor(
      context,
      'Set this sale aside',
      till.online
          ? 'Every till of this register can finish it later.'
          : 'It stays on this device. Finish or cancel it when the ERP answers.',
      const [Ask('Name or note (optional)', max: 120)],
      'Set aside',
    );
    if (answer == null || !mounted) return;
    await attempt(() => till.hold(answer.single));
  }

  Future<void> heldSales() async {
    final pick = await showModalBottomSheet<(bool, Json)>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(18),
          children: [
            const Txt('Sales set aside', size: 18, weight: bold),
            if (till.held.isEmpty && till.aside.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Txt('Nothing is set aside.'),
              ),
            for (final row in till.aside)
              ListTile(
                title: Txt(row.label('note', 'No note'), weight: semi),
                subtitle: const Words('On this device'),
                trailing: Txt(
                  tillMoney(widget.user, row['total']),
                  weight: semi,
                ),
                onTap: () => Navigator.pop(sheet, (true, row)),
              ),
            for (final row in till.held)
              ListTile(
                title: Txt(row.label('note', 'No note'), weight: semi),
                subtitle: Words(
                  '${clockText(row.label("parked_at"))} · ${row.label("parked_by_name")}',
                ),
                trailing: Txt(
                  moneyText(widget.user, row, 'total_amount'),
                  weight: semi,
                ),
                onTap: () => Navigator.pop(sheet, (false, row)),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    await attempt(
      () => pick.$1 ? till.resumeAside(pick.$2) : till.resumeHeld(pick.$2),
    );
  }

  Future<void> closeShift() async {
    final why = !till.online
        ? 'Connect to the ERP before closing the shift.'
        : till.queue.isNotEmpty || till.unconfirmed.isNotEmpty
        ? 'Some sales are not in the ERP yet. Send them before closing the shift.'
        : !till.cart.isEmpty || till.aside.isNotEmpty
        ? 'Finish or cancel the open sales first.'
        : null;
    if (why != null) return notifyUser(context, why);
    final methods = [
      for (final type in ['CASH', 'CARD', 'BANK'])
        for (final row in till.data!.rows('methods'))
          if (row['type'] == type) row,
    ];
    final answers = await askFor(
      context,
      'Close the shift',
      'Count the drawer, with the opening cash. The ERP shows what it expected afterwards.',
      [
        for (final row in methods)
          Ask(
            row['type'] == 'CASH'
                ? 'Cash counted'
                : 'Total on ${row["name"]} (optional)',
            required: row['type'] == 'CASH',
            number: true,
          ),
        const Ask('Note (optional)'),
      ],
      'Close shift',
      check: (values) =>
          values
              .take(methods.length)
              .any((v) => v.isNotEmpty && cents(v) == null)
          ? 'Enter an amount like 1250.50'
          : null,
    );
    if (answers == null || !mounted) return;
    await attempt(() async {
      final result = await till.closeShift([
        for (final (i, row) in methods.indexed)
          if (answers[i].isNotEmpty)
            {'methodId': row['id'], 'counted': money(cents(answers[i])!)},
      ], answers.last);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Words(
            result['status'] == 'REVIEW'
                ? 'Shift counted. A manager must review it.'
                : 'Shift closed',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (title, field) in const [
                ('Expected', 'expected_cash'),
                ('Counted', 'counted_cash'),
                ('Difference', 'variance'),
              ])
                InfoPair(title, moneyText(widget.user, result, field)),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Words('Done'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> offlineCode() async {
    final answers = await askFor(
      context,
      'Offline code',
      'Opens this till when the app starts without the ERP. It works on this device only, for a day after the last connection.',
      const [
        Ask('New code, 6 to 12 digits', required: true, secret: true),
        Ask('New code again', required: true, secret: true),
      ],
      'Save',
      check: (values) => values.first != values.last
          ? 'The two codes are different.'
          : TillStore.codeProblem(values.first),
    );
    if (answers == null || !mounted) return;
    final saved = await attempt(
      () => till.store.saveCode(
        answers.first,
        till.register!,
        till.pack!['expires_at'],
      ),
    );
    if (saved && mounted) notifyUser(context, 'Offline code saved');
  }

  Future<void> scan() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => TillScanner(addCode)),
  );

  void pay() =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => PayPage(till)));

  // --------------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final selling = till.step == TillStep.sell;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c.bg,
        titleSpacing: Navigator.canPop(context) ? 0 : 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt(
              till.registerInfo.label('name', 'Till'),
              size: 17,
              weight: bold,
              maxLines: 1,
            ),
            if (till.register != null)
              Txt(
                till.online
                    ? till.pack == null || till.offlineProblem != null
                          ? 'Online'
                          : 'Online · Ready for offline'
                    : 'Offline',
                size: 12,
                color: till.online ? c.okInk : c.warnInk,
              ),
          ],
        ),
        actions: [
          if (selling)
            IconButton(
              tooltip: tr('Sales set aside'),
              onPressed: heldSales,
              icon: Badge(
                isLabelVisible: till.held.length + till.aside.length > 0,
                label: Text('${till.held.length + till.aside.length}'),
                child: const Icon(Icons.pause_circle_outline),
              ),
            ),
          if (till.register != null)
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final (title, action) in [
                  ('Check connection', () => till.check()),
                  if (selling && !till.alone && till.pack?['session'] != null)
                    ('Offline code', offlineCode),
                  (
                    'Printers',
                    () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => PrintersPage(
                          widget.user.object('tenant').label('name'),
                        ),
                      ),
                    ),
                  ),
                  if (till.registers.length > 1 && till.cart.isEmpty)
                    ('Change till', till.leave),
                  if (selling && !till.alone) ('Close shift', closeShift),
                ])
                  PopupMenuItem(value: action, child: Words(title)),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: switch (till.step) {
          TillStep.loading => const Center(child: CircularProgressIndicator()),
          TillStep.failed => RetryCard(
            message: till.problem!,
            retry: till.start,
          ),
          TillStep.blocked => Column(
            children: [
              ...banners(),
              Expanded(
                child: RetryCard(message: till.problem!, retry: till.start),
              ),
            ],
          ),
          TillStep.register => chooseRegister(),
          TillStep.open => openShift(),
          TillStep.sell => LayoutBuilder(
            builder: (_, space) {
              final wide = space.maxWidth >= 760;
              return Column(
                children: [
                  ...banners(),
                  Expanded(
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: products()),
                              VerticalDivider(width: 1, color: c.line),
                              SizedBox(width: 340, child: cartView()),
                            ],
                          )
                        : products(),
                  ),
                  if (!wide && !till.cart.isEmpty) payBar(),
                ],
              );
            },
          ),
        },
      ),
    );
  }

  Widget banner(String text, Tone tone, [String? action, VoidCallback? run]) {
    final c = context.colors;
    final (back, ink) = switch (tone) {
      Tone.danger => (c.dangerTint, c.dangerInk),
      Tone.ok => (c.okTint, c.okInk),
      _ => (c.warnTint, c.warnInk),
    };
    return Container(
      width: double.infinity,
      color: back,
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: Txt(text, color: ink, size: 13, weight: medium),
          ),
          if (action != null)
            TextButton(onPressed: till.busy ? null : run, child: Words(action)),
        ],
      ),
    );
  }

  List<Widget> banners() {
    final waiting = till.queue.length - till.refused;
    final refusedSale = till.queue
        .where((sale) => sale['refused'] != null)
        .firstOrNull;
    final open = till.unconfirmed.where((row) => row['refused'] == null);
    final failed = till.unconfirmed.where((row) => row['refused'] != null);
    final unprinted = till.online
        ? (till.data ?? const {})['unprinted_receipt']
        : null;
    return [
      if (till.alone && till.back)
        banner(
          'The ERP answers again. Sign in to send the sales.',
          Tone.ok,
          'Sign in',
          () => Navigator.pop(context),
        ),
      if (!till.online)
        banner(
          [
            'Selling offline: cash and card',
            if (waiting > 0) '$waiting waiting to be sent',
            '${till.numbersLeft} receipts left',
          ].join(' · '),
          Tone.warn,
        )
      else if (waiting > 0)
        banner(
          '$waiting waiting to be sent',
          Tone.warn,
          'Send now',
          till.check,
        ),
      if (refusedSale != null)
        banner(
          'Refused and kept: ${refusedSale["number"]} · ${refusedSale["refused"]}',
          Tone.danger,
          'Try again',
          () => attempt(till.retryRefused),
        ),
      if (open.isNotEmpty)
        banner(
          '${open.length} payment not confirmed yet · Do not take it again',
          Tone.warn,
          'Check',
          till.check,
        ),
      for (final entry in failed)
        banner(
          'Not recorded: ${tillMoney(widget.user, entry["total"])} · ${entry["refused"]}',
          Tone.danger,
          'Ring up again',
          () => attempt(() => till.ringAgain(entry)),
        ),
      if (unprinted is Json)
        banner(
          'Receipt not printed: ${unprinted["number"]}',
          Tone.warn,
          'Open',
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => DonePage(
                till,
                Sold(
                  cents(unprinted['total_amount']) ?? 0,
                  cents(unprinted['change_amount']) ?? 0,
                  {'sale': unprinted},
                ),
                printNow: false,
              ),
            ),
          ),
        ),
    ];
  }

  Widget chooseRegister() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const Txt('Choose a till', size: 24, weight: bold),
      const SizedBox(height: 14),
      for (final row in till.registers)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DexCard(
            child: ListTile(
              minTileHeight: 72,
              leading: const IconTile(Icons.point_of_sale_outlined),
              title: Txt(row.label('name'), weight: semi, size: 16),
              subtitle: Words(row.label('warehouse_name')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => attempt(() => till.choose(row['id'])),
            ),
          ),
        ),
    ],
  );

  Widget openShift() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      ...banners(),
      const Txt('Open your shift', size: 24, weight: bold),
      const SizedBox(height: 6),
      const Txt('Count the cash in the drawer before the first sale.'),
      const SizedBox(height: 18),
      TextField(
        controller: float,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 28, fontWeight: bold),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr('Opening cash'),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 18),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
        onPressed: till.busy || cents(float.text) == null
            ? null
            : () async {
                final amount = money(cents(float.text)!);
                if (await attempt(() => till.openShift(amount))) float.clear();
              },
        child: Words(till.busy ? 'Opening…' : 'Start selling'),
      ),
    ],
  );

  Widget products() {
    final c = context.colors;
    final items = till.pack?.rows('items') ?? <Json>[];
    final keys = quick;
    final names = [
      if (keys.isNotEmpty) quickName,
      ...({for (final row in items) row.label('category', other)}.toList()
        ..sort(
          (a, b) => a == other
              ? 1
              : b == other
              ? -1
              : a.compareTo(b),
        )),
    ];
    final shown = tiles();
    final current = category ?? (keys.isEmpty ? null : quickName);
    final counts = <(Object?, Object?), int>{};
    for (final line in till.cart.lines) {
      final key = (line.itemId ?? line.chargeCode, line.unitCode);
      counts[key] = (counts[key] ?? 0) + line.quantity;
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  focusNode: searchFocus,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: submitSearch,
                  decoration: InputDecoration(
                    hintText: tr('Product name or code'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr('Clear'),
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(search.clear),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                tooltip: tr('Scan barcode'),
                style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: scan,
                icon: const Icon(Icons.qr_code_scanner),
              ),
            ],
          ),
        ),
        if (search.text.isEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final name in names)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Words(name),
                      selected: name == current,
                      onSelected: (_) => setState(() => category = name),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Txt(
                    till.pack == null
                        ? 'The prices are not on this device yet. Scan a code.'
                        : 'No products found',
                    color: c.text2,
                    align: TextAlign.center,
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    mainAxisExtent: 104,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final row = shown[i];
                    final count =
                        counts[(
                          row['item_id'] ?? row['charge_code'],
                          row['unit'],
                        )];
                    final out = row['availability'] == 'OUT_OF_STOCK';
                    return Tap(
                      onTap: () => attempt(() => addRow(row)),
                      child: DexCard(
                        outline: count == null ? null : c.accent,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      row.label('label', row.label('name')),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Txt.style(
                                        context,
                                        size: 14.5,
                                        weight: semi,
                                        color: c.text,
                                      ),
                                    ),
                                  ),
                                  if (count != null)
                                    Badge(
                                      backgroundColor: c.accent,
                                      label: Text(amountOf(count)),
                                    ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Txt(
                                    row['open_price'] == true
                                        ? 'Enter price'
                                        : moneyText(
                                            widget.user,
                                            row,
                                            'unit_price',
                                          ),
                                    weight: bold,
                                    color: c.accentInk,
                                    maxLines: 1,
                                  ),
                                ),
                                if (out)
                                  Txt('None left', size: 11, color: c.warnInk),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget payBar() {
    final c = context.colors;
    return Container(
      color: c.surface,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 58)),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (sheet) => FractionallySizedBox(
                  heightFactor: .88,
                  child: ListenableBuilder(
                    listenable: till,
                    builder: (_, _) => cartView(() => Navigator.pop(sheet)),
                  ),
                ),
              ),
              icon: const Icon(Icons.shopping_basket_outlined),
              label: Words('Items: ${amountOf(till.cart.units)}'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 58)),
              onPressed: till.busy ? null : pay,
              child: FittedBox(
                child: Text(
                  '${tr("Pay")}  ${tillMoney(widget.user, till.priced.total)}',
                  style: const TextStyle(fontSize: 18, fontWeight: bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The sale being rung up. [close] leaves the sheet it is shown in.
  Widget cartView([VoidCallback? close]) {
    final c = context.colors, cart = till.cart, sale = till.priced;
    void leave(VoidCallback next) {
      close?.call();
      next();
    }

    return Material(
      color: c.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 6, 4),
            child: Row(
              children: [
                const Expanded(child: Txt('This sale', size: 18, weight: bold)),
                TextButton(
                  onPressed: cart.isEmpty || till.busy
                      ? null
                      : () => leave(() => removeUnits(null, 0)),
                  child: const Words('Cancel sale'),
                ),
              ],
            ),
          ),
          Expanded(
            child: cart.isEmpty
                ? Center(child: Txt('Tap a product to add it', color: c.text2))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: cart.lines.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: c.line),
                    itemBuilder: (_, i) {
                      final line = cart.lines[i];
                      return Padding(
                        key: ValueKey(line.key),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    line.name,
                                    style: Txt.style(
                                      context,
                                      weight: semi,
                                      color: c.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Txt(
                                  tillMoney(widget.user, line.gross),
                                  weight: semi,
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Txt(
                                    [
                                      tillMoney(widget.user, line.price),
                                      if (sale.markdowns[i] > 0)
                                        '−${tillMoney(widget.user, sale.markdowns[i])}',
                                      ...line.serials,
                                    ].join(' · '),
                                    size: 12.5,
                                    color: c.text2,
                                  ),
                                ),
                                IconButton(
                                  tooltip: tr('One less'),
                                  onPressed: till.busy
                                      ? null
                                      : () => removeUnits(
                                          line,
                                          line.tracked || line.quantity < unit
                                              ? line.quantity
                                              : unit,
                                        ),
                                  icon: Icon(
                                    line.tracked || line.quantity <= unit
                                        ? Icons.delete_outline
                                        : Icons.remove_circle_outline,
                                  ),
                                ),
                                InkWell(
                                  onTap: till.busy
                                      ? null
                                      : () => changeQuantity(line),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      child: Txt(
                                        amountOf(line.quantity),
                                        size: 17,
                                        weight: bold,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: tr('One more'),
                                  onPressed: till.busy
                                      ? null
                                      : () => addOne(line),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Column(
              children: [
                if (sale.discount > 0)
                  InfoPair('Discounts', tillMoney(widget.user, -sale.discount)),
                if (sale.tax > 0)
                  InfoPair('Tax', tillMoney(widget.user, sale.tax)),
                InfoPair(
                  'Total',
                  tillMoney(widget.user, sale.total),
                  strong: true,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: cart.isEmpty || till.busy
                            ? null
                            : editDiscount,
                        child: const Words('Discount'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: cart.isEmpty || till.busy
                            ? null
                            : () => leave(hold),
                        child: const Words('Set aside'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 58),
                    ),
                    onPressed: cart.isEmpty || till.busy
                        ? null
                        : () => leave(pay),
                    child: Text(
                      tr('Pay'),
                      style: const TextStyle(fontSize: 18, fontWeight: bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps scanning: each code adds one product until the cashier is done.
class TillScanner extends StatefulWidget {
  const TillScanner(this.add, {super.key});
  final Future<String?> Function(String code) add;
  @override
  State<TillScanner> createState() => _TillScannerState();
}

class _TillScannerState extends State<TillScanner> {
  final field = TextEditingController();
  String? last, message;
  DateTime seen = DateTime(2000);
  bool busy = false, failed = false;
  int added = 0;

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  Future<void> take(String code, {bool camera = false}) async {
    if (busy || code.trim().isEmpty) return;
    // The camera reads the same label many times a second.
    final again = code == last && DateTime.now().difference(seen).inSeconds < 2;
    seen = DateTime.now();
    if (camera && again) return;
    last = code;
    setState(() => busy = true);
    try {
      final name = await widget.add(code);
      if (name != null) added++;
      failed = false;
      message = name ?? message;
      field.clear();
    } on ErpError catch (e) {
      failed = true;
      message = e.message;
    }
    seen = DateTime.now();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Words('Scan barcode')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: MobileScanner(
                errorBuilder: (_, _) => const Center(
                  child: Words('Camera unavailable. Enter the code below.'),
                ),
                onDetect: (capture) {
                  final code = capture.barcodes.firstOrNull?.rawValue;
                  if (mounted && code != null) take(code, camera: true);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Txt(
                          failed ? message! : '✓ $message',
                          size: 16,
                          weight: semi,
                          color: failed ? c.dangerInk : c.okInk,
                        ),
                      ),
                    ),
                  TextField(
                    controller: field,
                    autocorrect: false,
                    onSubmitted: take,
                    decoration: InputDecoration(
                      labelText: tr('Barcode'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: Words(added == 0 ? 'Done' : 'Done · $added'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the till with the offline code when nobody can sign in.
Future<void> openOffline(
  BuildContext context,
  ErpApi api,
  List<Json> people,
) async {
  if (await api.answers()) {
    if (context.mounted) {
      notifyUser(context, 'The ERP answers. Sign in with your password.');
    }
    return;
  }
  if (!context.mounted) return;
  final answers = await askFor(
    context,
    'Sell offline',
    'Sales stay on this device and are sent after you sign in again.',
    [
      if (people.length > 1)
        Ask(
          'Cashier',
          required: true,
          options: {
            for (final (i, row) in people.indexed)
              '$i': row.object('user').label('name'),
          },
        ),
      const Ask('Offline code', required: true, secret: true),
    ],
    'Open till',
  );
  if (answers == null || !context.mounted) return;
  final user = people[people.length > 1 ? int.parse(answers.first) : 0].object(
    'user',
  );
  try {
    await TillStore(api, user).unlock(answers.last);
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => TillPage(api, user, alone: true)),
    );
  } on ErpError catch (e) {
    if (context.mounted) notifyUser(context, e.message);
  }
}
