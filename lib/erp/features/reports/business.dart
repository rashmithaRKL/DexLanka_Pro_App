import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../maintenance/plan.dart';
import '../maintenance/report_problem.dart';
import '../maintenance/work_order.dart';
import '../production/shop_floor.dart';
import '../purchasing/draft_order.dart';
import '../quality/inspection.dart';
import '../records/records.dart';
import '../sales/till_session.dart';
import 'detail.dart';

class BusinessMenu extends StatelessWidget {
  const BusinessMenu(this.api, this.access, {super.key});
  final ErpApi api;
  final Access access;

  @override
  Widget build(BuildContext context) {
    const groups = {
      'Reports': [
        BusinessView.branches,
        BusinessView.valuation,
        BusinessView.profit,
        BusinessView.balance,
        BusinessView.trial,
        BusinessView.tillSales,
      ],
      'Money owed': [BusinessView.receivables, BusinessView.payables],
      'Shop': [
        BusinessView.sessions,
        BusinessView.pickups,
        BusinessView.expiry,
        BusinessView.waste,
      ],
      'Operations': [
        BusinessView.sales,
        BusinessView.production,
        BusinessView.reorder,
        BusinessView.warehouses,
        BusinessView.products,
      ],
      'Quality and maintenance': [
        BusinessView.inspections,
        BusinessView.nonconformances,
        BusinessView.maintenance,
        BusinessView.plans,
        BusinessView.downtime,
        BusinessView.machines,
      ],
      'People and partners': [
        BusinessView.customers,
        BusinessView.suppliers,
        BusinessView.employees,
      ],
    };
    return Scaffold(
      appBar: AppBar(title: const Words('Reports and directories')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (access.operates) ...[
            DexCard(
              child: ListTile(
                leading: const IconTile(Icons.precision_manufacturing_outlined),
                title: const Words('Shop floor'),
                subtitle: const Words('Start, pause and report operations'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ShopFloorPage(api, access)),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
          for (final group in groups.entries)
            if (group.value.any(access.canBrowse)) ...[
              Txt.eyebrow(group.key, color: context.colors.text2),
              const SizedBox(height: 10),
              DexCard(
                child: Column(
                  children: [
                    for (final view in group.value.where(access.canBrowse))
                      ListTile(
                        title: Words(view.title),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BusinessPage(api, access, view),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
        ],
      ),
    );
  }
}

class BusinessPage extends StatefulWidget {
  const BusinessPage(this.api, this.access, this.view, {super.key});
  final ErpApi api;
  final Access access;
  final BusinessView view;
  @override
  State<BusinessPage> createState() => _BusinessPageState();
}

class _BusinessPageState extends State<BusinessPage> with Commands {
  BusinessView get view => widget.view;
  final query = TextEditingController();
  final scroll = ScrollController();
  final previous = <String?>[];
  String? cursor;
  String search = '';
  bool margin = false;
  DateTimeRange? range;
  DateTime? asOf;
  List<Json> branches = [];
  Json? branch;
  bool openOnly = true;
  late Future<Json> future = load();

  @override
  void initState() {
    super.initState();
    if (view.byBranch && widget.access.inventory) findBranches();
  }

  /// Without the branch list the page still shows the whole company.
  Future<void> findBranches() async {
    try {
      final found = (await widget.api.branches())
          .rows('branches')
          .where((row) => row['active'] != false)
          .where(
            (row) =>
                view == BusinessView.tillSales ||
                row['stock_warehouse_id'] is String,
          )
          .toList();
      if (mounted) setState(() => branches = found);
    } on ErpError {
      // The filter is optional.
    }
  }

  Future<void> show(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) reload();
  }

  Future<void> draft(Json group, String asOf) async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            DraftOrderPage(widget.api, widget.access.user, group, asOf),
      ),
    );
    if (id == null || !mounted) return;
    await show(PurchasePage(api: widget.api, user: widget.access.user, id: id));
  }

  Future<void> closeDowntime(Json row) async {
    final id = row['id'];
    if (id is! String) return;
    final answers = await askFor(
      context,
      'Close this downtime?',
      '${row.label("machine")} is running again from now.',
      const [Ask('Notes (optional)', max: 1000)],
      'Close downtime',
    );
    if (answers == null || !mounted) return;
    final body = {'notes': answers.single};
    await send(
      'close/$id',
      body,
      (key) => widget.api.closeDowntime(id, body, key),
      'Downtime closed',
    );
  }

  Future<void> correctDowntime(Json row) async {
    final id = row['id'];
    if (id is! String) return;
    final answers = await askFor(
      context,
      'Correct this downtime',
      'The corrected record replaces ${row.label("number")}. Both stay in the history.',
      [
        Ask(
          'Reason',
          required: true,
          options: downtimeReasons,
          initial: row.label('reason', ''),
        ),
        Ask(
          'Start',
          required: true,
          moment: true,
          past: true,
          initial: row.label('started_at', ''),
        ),
        Ask(
          'End',
          required: true,
          moment: true,
          past: true,
          initial: row.label('ended_at', ''),
        ),
        const Ask(
          'What happened',
          required: true,
          initial: 'keep',
          options: {
            'keep': 'The machine did stop',
            'withdraw': 'It never stopped, withdraw it',
          },
        ),
        const Ask('Why it is corrected', required: true),
      ],
      'Save correction',
      check: (a) => DateTime.parse(a[2]).isAfter(DateTime.parse(a[1]))
          ? null
          : 'The end must be after the start.',
    );
    if (answers == null || !mounted) return;
    final body = {
      'reason': answers[0],
      // Another reason brings its own default for planned time.
      if (answers[0] == row['reason'] && row['planned'] is bool)
        'planned': row['planned'],
      'startedAt': answers[1],
      'endedAt': answers[2],
      'withdraw': answers[3] == 'withdraw',
      'correctionReason': answers[4],
    };
    await send(
      'correct/$id',
      body,
      (key) => widget.api.correctDowntime(id, body, key),
      'Downtime corrected',
    );
  }

  Future<void> readMeter(Json row) async {
    final id = row['id'];
    if (id is! String) return;
    final answers = await askFor(
      context,
      'Meter reading',
      '${row.label("code")} · ${row.label("name")}\nThe run hours cannot be lower than the last reading.',
      const [
        Ask('Run hours', required: true, number: true),
        Ask('Notes (optional)'),
      ],
      'Save reading',
    );
    if (answers == null || !mounted) return;
    final body = {'reading': num.parse(answers[0]), 'notes': answers[1]};
    final result = await send(
      'meter/$id',
      body,
      (key) => widget.api.readMeter(id, body, key),
      null,
    );
    if (result == null || !mounted) return;
    final due = result['plansDue'];
    notifyUser(
      context,
      due is List && due.isNotEmpty
          ? 'Reading saved. Service is now due: ${due.join(", ")}'
          : 'Reading saved',
    );
  }

  Future<void> generateWork() async {
    final answers = await askFor(
      context,
      'Create due work?',
      'Creates a scheduled work order for each active plan that is due and has none open.',
      const [
        Ask(
          'Due within',
          required: true,
          initial: '7',
          options: {
            '0': 'Today or overdue',
            '7': 'The next 7 days',
            '31': 'The next 31 days',
          },
        ),
      ],
      'Create work',
    );
    if (answers == null || !mounted) return;
    final days = int.parse(answers.single);
    final result = await send(
      'generate',
      {'horizonDays': days},
      (key) => widget.api.generateWork(days, key),
      null,
    );
    if (result != null && mounted) {
      notifyUser(
        context,
        'Work orders created: ${result.rows("created").length}',
      );
    }
  }

  /// The step this role can take on a listed record.
  (String, VoidCallback)? action(Json row, String asOf) {
    final access = widget.access;
    final id = row['id'];
    if (view == BusinessView.reorder) {
      return ('Create draft order', () => draft(row, asOf));
    }
    if (id is! String) return null;
    return switch (view) {
      BusinessView.inspections
          when access.inspects && row['status'] == 'PENDING' =>
        ('Record result', () => show(InspectionPage(widget.api, id))),
      BusinessView.maintenance => (
        'Open work',
        () => show(WorkOrderPage(widget.api, access, id)),
      ),
      BusinessView.downtime
          when access.reportsProblems &&
              row['status'] == 'OPEN' &&
              row['work_order_id'] == null =>
        ('Close downtime', () => closeDowntime(row)),
      BusinessView.downtime
          when access.plansRepairs && row['status'] == 'CLOSED' =>
        ('Correct downtime', () => correctDowntime(row)),
      BusinessView.plans when access.plansRepairs => (
        'Change plan',
        () => show(PlanPage(widget.api, id: id)),
      ),
      BusinessView.plans when row['open_order_id'] is String => (
        'Open work',
        () => show(WorkOrderPage(widget.api, access, row['open_order_id'])),
      ),
      BusinessView.machines when access.reportsProblems => (
        'Record meter reading',
        () => readMeter(row),
      ),
      BusinessView.sessions => (
        'Open details',
        () => show(TillSessionPage(widget.api, access.user, id)),
      ),
      _ when view.detailPath != null => (
        'Open details',
        () => show(DetailPage(widget.api, access.user, view, id)),
      ),
      _ => null,
    };
  }

  Future<Json> load() async {
    if (!widget.access.canBrowse(view)) {
      throw const ErpError('This view is unavailable for this account.');
    }
    final data = await widget.api.browse(
      view,
      search: search,
      cursor: cursor,
      from: range == null ? null : isoDay(range!.start),
      to: range != null
          ? isoDay(range!.end)
          : asOf == null
          ? null
          : isoDay(asOf!),
      branch: branch,
      openOnly: openOnly && view.open != null,
    );
    final records = data.rows(view.collection);
    if (view.collection == 'sections') {
      for (final section in records) {
        section.rows('rows');
      }
    }
    if (view == BusinessView.reorder) {
      for (final group in records) {
        group.rows('lines');
      }
    }
    if (data['next'] != null && data['next'] is! String) throw invalidReply;
    return data;
  }

  @override
  void reload() {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      future = load();
    });
  }

  Future<void> pickPeriod() async {
    final today = DateUtils.dateOnly(colomboTime());
    final first = DateTime(today.year - 5);
    if (view.period == Period.range) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: first,
        lastDate: today,
        initialDateRange: range,
      );
      if (picked == null || !mounted) return;
      range = picked;
    } else {
      final picked = await showDatePicker(
        context: context,
        firstDate: first,
        lastDate: today,
        initialDate: asOf ?? today,
      );
      if (picked == null || !mounted) return;
      asOf = picked;
    }
    restart();
  }

  void restart() {
    previous.clear();
    cursor = null;
    reload();
  }

  void findRecords(String value) {
    search = value.trim();
    restart();
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Words(view.title),
      actions: [
        if (view == BusinessView.plans && widget.access.plansRepairs)
          IconButton(
            onPressed: posting ? null : generateWork,
            icon: const Icon(Icons.playlist_add_check),
            tooltip: tr('Create due work'),
          ),
        IconButton(
          onPressed: reload,
          icon: const Icon(Icons.refresh),
          tooltip: tr('Refresh'),
        ),
      ],
    ),
    floatingActionButton:
        view == BusinessView.plans && widget.access.plansRepairs
        ? FloatingActionButton.extended(
            onPressed: () => show(PlanPage(widget.api)),
            icon: const Icon(Icons.add),
            label: const Words('New plan'),
          )
        : widget.access.reportsProblems &&
              const [
                BusinessView.maintenance,
                BusinessView.downtime,
              ].contains(view)
        ? FloatingActionButton.extended(
            onPressed: () => show(
              ReportProblemPage(
                widget.api,
                downtime: view == BusinessView.downtime,
              ),
            ),
            icon: const Icon(Icons.add),
            label: Words(
              view == BusinessView.downtime
                  ? 'Report downtime'
                  : 'Request a repair',
            ),
          )
        : null,
    body: SafeArea(
      child: Column(
        children: [
          if (branches.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Picker(
                'Branch',
                {
                  '': 'All branches',
                  for (final row in branches)
                    row.label('id'): row.label('name'),
                },
                branch?.label('id') ?? '',
                (value) {
                  branch = branches
                      .where((row) => row['id'] == value)
                      .firstOrNull;
                  restart();
                },
              ),
            ),
          if (view.open != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: true,
                    label: Words(
                      view == BusinessView.plans ? 'Active' : 'Open',
                    ),
                  ),
                  const ButtonSegment(value: false, label: Words('All')),
                ],
                selected: {openOnly},
                onSelectionChanged: (set) {
                  openOnly = set.single;
                  restart();
                },
              ),
            ),
          if (view.paged && view.searchable)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: query,
                textInputAction: TextInputAction.search,
                onSubmitted: findRecords,
                decoration: InputDecoration(
                  hintText: tr('Search ${view.title.toLowerCase()}'),
                  prefixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () => findRecords(query.text),
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      query.clear();
                      findRecords('');
                    },
                  ),
                ),
              ),
            ),
          if (view.period != Period.none)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: pickPeriod,
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Words(
                        range != null
                            ? '${isoDay(range!.start)} to ${isoDay(range!.end)}'
                            : asOf != null
                            ? 'As of ${isoDay(asOf!)}'
                            : view.period == Period.range
                            ? 'Choose dates'
                            : 'Choose date',
                      ),
                    ),
                  ),
                  if (range != null || asOf != null)
                    IconButton(
                      tooltip: tr('Clear dates'),
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        range = null;
                        asOf = null;
                        restart();
                      },
                    ),
                ],
              ),
            ),
          Expanded(
            child: FutureBuilder<Json>(
              future: future,
              builder: (_, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(
                    child: RetryCard(
                      message: snap.error.toString(),
                      retry: reload,
                    ),
                  );
                }
                return results(snap.requireData);
              },
            ),
          ),
        ],
      ),
    ),
  );

  String money(Json row, String field) =>
      moneyText(widget.access.user, row, field);

  Widget results(Json data) {
    final rows = data.rows(view.collection).toList();
    final metric = margin ? 'branch_margin' : 'net_sales';
    if (view == BusinessView.branches) {
      num amount(Json row) => num.tryParse(row.label(metric)) ?? 0;
      rows.sort((a, b) => amount(b).compareTo(amount(a)));
    }
    final totals = data['totals'];
    // The ERP ends some lists with an empty cursor instead of none.
    final cursorText = data.label('next', '');
    final next = cursorText.isEmpty ? null : cursorText;
    final company = widget.access.user.object('company').label('name');
    final contextLine = [
      company,
      if (data['to'] != null)
        data['from'] == null
            ? 'to ${data.label("to")}'
            : '${data.label("from")} to ${data.label("to")}',
      if (data['asOf'] != null) 'as of ${data.label("asOf")}',
      if (view.paged && data['total'] != null) '${data.label("total")} results',
    ].join('  ·  ');
    return ListView(
      controller: scroll,
      // Leaves room for the button over the end of the list.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        errorLine,
        Txt(contextLine, color: context.colors.text2, size: 13),
        const SizedBox(height: 12),
        if (view == BusinessView.branches) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Words('Net sales')),
              ButtonSegment(value: true, label: Words('Margin')),
            ],
            selected: {margin},
            onSelectionChanged: (set) => setState(() => margin = set.single),
          ),
          const SizedBox(height: 12),
        ],
        if (data['balanced'] == false)
          Words(
            'Out of balance. Review the ledger.',
            style: TextStyle(color: context.colors.dangerInk),
          ),
        if (totals is Json || view == BusinessView.valuation) ...[
          DexCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                if (view == BusinessView.valuation)
                  pair('Total stock value', money(data, 'total')),
                if (totals is Json)
                  for (final field in switch (view) {
                    BusinessView.branches => [
                      metric,
                      'waste_value',
                      'loss_value',
                    ],
                    BusinessView.profit => [
                      'revenue',
                      'gross_profit',
                      'net_profit',
                    ],
                    BusinessView.balance => [
                      'assets',
                      'liabilities',
                      'equity',
                      'difference',
                    ],
                    BusinessView.trial => [
                      'debit',
                      'credit',
                      'closing_debit',
                      'closing_credit',
                    ],
                    BusinessView.receivables => [
                      'balance',
                      'overdue',
                      'unapplied',
                    ],
                    BusinessView.payables => ['balance', 'advances', 'grni'],
                    BusinessView.expiry => [
                      'value',
                      'week_value',
                      'expired_value',
                    ],
                    _ => <String>[],
                  })
                    if (totals[field] != null)
                      pair(
                        label(field),
                        // Statements nest the amount, next to a comparison.
                        totals[field] is Json
                            ? money(totals.object(field), 'amount')
                            : money(totals, field),
                      ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (rows.isEmpty) const Center(child: Words('No matching records')),
        for (final row in rows) ...[
          card(row, metric, data.label('asOf', '')),
          const SizedBox(height: 8),
        ],
        if (view.paged && (previous.isNotEmpty || next != null))
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: previous.isEmpty
                    ? null
                    : () {
                        cursor = previous.removeLast();
                        reload();
                      },
                child: const Words('Previous'),
              ),
              Words('Page ${previous.length + 1}'),
              TextButton(
                onPressed: next == null
                    ? null
                    : () {
                        previous.add(cursor);
                        cursor = next;
                        reload();
                      },
                child: const Words('Next'),
              ),
            ],
          ),
      ],
    );
  }

  static const labels = {
    'not_due': 'Not due yet',
    'current': 'Not due yet',
    'days_1_30': '1 to 30 days late',
    'days_31_60': '31 to 60 days late',
    'days_61_90': '61 to 90 days late',
    'days_over_90': 'Over 90 days late',
    'unapplied': 'Unapplied credit',
    'grni': 'Received, not invoiced',
    'week_value': 'Expiring this week',
    'waste_pct': 'Waste %',
    'branch_cogs': 'Cost of sales',
    'branch_margin': 'Margin',
    'branch_margin_pct': 'Margin %',
    'uom': 'Unit',
    'sku': 'SKU',
    'counted_cash': 'Cash counted',
    'expected_cash': 'Cash expected',
    'variance': 'Cash difference',
    'ncr_number': 'Quality problem',
    'raised_by': 'Raised by',
    'reported_by_name': 'Reported by',
    'minutes': 'Minutes down',
    'interval_days': 'Days between services',
    'interval_hours': 'Run hours between services',
    'meter_reading': 'Meter reading',
    'last_completed_at': 'Last done',
    'open_order': 'Open work order',
    'open_orders': 'Open work orders',
    'next_pm_due': 'Next service',
    'overdue_plans': 'Overdue plans',
    'open_downtime_reason': 'Stopped for',
    'down_since': 'Stopped since',
    'corrects': 'Corrects',
  };

  String label(String key) =>
      labels[key] ??
      key[0].toUpperCase() + key.substring(1).replaceAll('_', ' ');
  Widget pair(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Txt(title, color: context.colors.text2, size: 13)),
        const SizedBox(width: 10),
        Expanded(
          child: Txt(value, size: 13, weight: semi, align: TextAlign.end),
        ),
      ],
    ),
  );

  Widget card(Json row, String metric, String asOf) {
    final title = switch (view) {
      BusinessView.production ||
      BusinessView.sales ||
      BusinessView.nonconformances ||
      BusinessView.downtime => row.label('number'),
      BusinessView.tillSales =>
        '${row.label("business_date")} · ${row.label("register_code")}',
      BusinessView.reorder => row.label('supplier', 'No supplier set'),
      BusinessView.inspections => row.label('item'),
      BusinessView.maintenance || BusinessView.plans => row.label('title'),
      BusinessView.profit || BusinessView.balance => row.label('title'),
      BusinessView.receivables => row.label('customer'),
      BusinessView.payables => row.label('supplier'),
      BusinessView.sessions =>
        '${row.label("register_name")} · ${row.label("cashier")}',
      BusinessView.pickups => row.label('customer', row.label('number')),
      _ => row.label('name'),
    };
    final details = switch (view) {
      BusinessView.branches => [
        'till_sales',
        'wholesale_sales',
        'branch_cogs',
        'branch_margin',
        'branch_margin_pct',
        'waste_value',
        'loss_value',
      ],
      BusinessView.valuation => [
        'lots',
        'released_value',
        'quarantine_value',
        'rejected_value',
        'reserved_value',
      ],
      BusinessView.trial => ['type', 'opening', 'debit', 'credit', 'closing'],
      BusinessView.warehouses => [
        'code',
        'kind',
        'active',
        'lots',
        'quarantined_lots',
        'open_counts',
      ],
      BusinessView.products => [
        'description',
        'type',
        'uom',
        'active',
        'reorder_level',
        'lead_time_days',
      ],
      BusinessView.customers || BusinessView.suppliers => [
        'active',
        'email',
        'phone',
        'billing_address',
        'payment_days',
        'open_documents',
        'open_balance',
      ],
      BusinessView.employees => [
        'number',
        'position',
        'employment_type',
        'status',
      ],
      BusinessView.production => [
        'sku',
        'machine',
        'priority',
        'due_date',
        'quantity',
        'good_qty',
        'scrap_qty',
        'uom',
      ],
      BusinessView.sales => [
        'due_date',
        'line_count',
        'quantity',
        'delivered',
        'returned',
        'uom',
        'total',
      ],
      BusinessView.receivables => [
        'not_due',
        'days_1_30',
        'days_31_60',
        'days_61_90',
        'days_over_90',
        'unapplied',
        'credit_limit',
      ],
      BusinessView.payables => [
        'current',
        'days_1_30',
        'days_31_60',
        'days_61_90',
        'days_over_90',
        'advances',
        'grni',
        'oldest_due',
      ],
      BusinessView.waste => [
        'sku',
        'waste_quantity',
        'sold_quantity',
        'uom',
        'waste_pct',
      ],
      BusinessView.expiry => [
        'sku',
        'lot_number',
        'warehouse_name',
        'quantity',
        'reserved',
        'uom',
        'expiry_date',
        'value',
      ],
      BusinessView.sessions => [
        'number',
        'business_date',
        'sales',
        'total_amount',
        'opening_float',
        'expected_cash',
        'counted_cash',
        'variance',
      ],
      BusinessView.pickups => [
        'number',
        'register_name',
        'instructions',
        'quoted_total',
        'paid_total',
        'balance_due',
        'payment_status',
        'fulfilment_status',
      ],
      BusinessView.tillSales => [
        'receipts',
        'sales_amount',
        'returns_amount',
        'discount_total',
        'tax_amount',
        'cost_amount',
        'margin_amount',
      ],
      BusinessView.inspections => [
        'lot',
        'sku',
        'quantity',
        'uom',
        'lot_status',
        'source_number',
        'ncr_number',
        'notes',
      ],
      BusinessView.nonconformances => [
        'status',
        'item',
        'lot',
        'quantity',
        'uom',
        'defect_name',
        'raised_by',
        'containment',
      ],
      BusinessView.maintenance => [
        'number',
        'type',
        'priority',
        'due_date',
        'assignee',
        'labour_hours',
        'total_cost',
        'findings',
      ],
      BusinessView.downtime => [
        'reason',
        'minutes',
        'work_order',
        'reported_by_name',
        'corrects',
        'notes',
      ],
      BusinessView.plans => [
        'number',
        'next_due_date',
        'interval_days',
        'interval_hours',
        'meter_reading',
        'estimated_hours',
        'priority',
        'last_completed_at',
        'open_order',
        'description',
      ],
      BusinessView.machines => [
        'code',
        'kind',
        'open_downtime_reason',
        'down_since',
        'open_orders',
        'next_pm_due',
        'overdue_plans',
      ],
      _ => <String>[],
    };
    final summary = switch (view) {
      BusinessView.branches => money(row, metric),
      BusinessView.valuation => money(row, 'value'),
      BusinessView.profit || BusinessView.balance => money(row, 'total'),
      BusinessView.trial => row.label('code'),
      BusinessView.warehouses => row.label('factory'),
      BusinessView.products => row.label('sku'),
      BusinessView.customers ||
      BusinessView.suppliers => row.label('phone', row.label('email')),
      BusinessView.employees => row.label('department'),
      BusinessView.production =>
        '${row.label("product")} · ${row.label("status")}',
      BusinessView.sales => '${row.label("customer")} · ${row.label("status")}',
      BusinessView.receivables ||
      BusinessView.payables => money(row, 'balance'),
      BusinessView.waste => money(row, 'waste_value'),
      BusinessView.expiry => switch (num.tryParse(row.label('days_left'))) {
        null => row.label('expiry_date'),
        < 0 => 'Expired',
        0 => 'Expires today',
        1 => 'Expires tomorrow',
        final days => '$days days left',
      },
      BusinessView.tillSales => money(row, 'net_sales'),
      BusinessView.reorder =>
        '${row.label("line_count")} ${row["line_count"] == 1 ? "item" : "items"} · ${money(row, "estimated_value")}',
      BusinessView.inspections =>
        '${row.label("type")} · ${row.label("status")}',
      BusinessView.nonconformances =>
        '${row.label("severity")} · ${row.label("title")}',
      BusinessView.maintenance =>
        '${row.label("machine")} · ${row.label("status").replaceAll("_", " ")}',
      BusinessView.downtime =>
        '${row.label("machine")} · ${row.label("status")} · ${clockText(row.label("started_at"))}',
      BusinessView.plans =>
        '${row.label("machine")} · ${row.label("due_state")} · ${row.label("next_due_date")}',
      BusinessView.machines => row.label('status'),
      BusinessView.sessions =>
        '${row.label("status")} · ${money(row, "total_amount")}',
      BusinessView.pickups =>
        '${row.label("pickup_at").replaceFirst("T", " ")} · ${row["overdue"] == true ? "OVERDUE" : row.label("status")}',
    };
    String value(String key) {
      if (const ['last_completed_at', 'down_since'].contains(key)) {
        return clockText(row.label(key));
      }
      if (key == 'active') return row[key] == true ? 'Yes' : 'No';
      if (key == 'branch_margin_pct') return '${row.label(key)}%';
      if (key.startsWith('days_') ||
          key.endsWith('_value') ||
          const [
            'opening',
            'debit',
            'credit',
            'closing',
            'total',
            'open_balance',
            'branch_cogs',
            'branch_margin',
            'till_sales',
            'wholesale_sales',
            'value',
            'not_due',
            'current',
            'unapplied',
            'credit_limit',
            'advances',
            'grni',
            'total_amount',
            'opening_float',
            'expected_cash',
            'counted_cash',
            'variance',
            'quoted_total',
            'paid_total',
            'balance_due',
            'sales_amount',
            'returns_amount',
            'discount_total',
            'tax_amount',
            'cost_amount',
            'margin_amount',
            'total_cost',
          ].contains(key)) {
        return money(row, key);
      }
      return _spaced(row.label(key));
    }

    final step = action(row, asOf);
    return DexCard(
      child: ExpansionTile(
        // The card already has a border.
        shape: const Border(),
        key: ValueKey((
          view,
          row['id'] ?? row['branch_id'] ?? row['key'] ?? title,
        )),
        title: Words(title),
        // Account codes stay as the ERP writes them.
        subtitle: Words(
          view == BusinessView.trial ? summary : _spaced(summary),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final field in details)
            if (row[field] != null) pair(label(field), value(field)),
          if (view.collection == 'sections')
            for (final account in row.rows('rows'))
              pair(account.label('name'), money(account, 'amount')),
          if (view == BusinessView.reorder)
            for (final line in row.rows('lines')) ...[
              pair(
                line.label('name'),
                'Order ${line.label("suggested_purchase_quantity")} ${line.label("purchase_unit", "")}',
              ),
              pair(
                '${line.label("available")} available, reorder at ${line.label("reorder_point")}',
                money(line, 'estimated_value'),
              ),
            ],
          if (step != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: posting ? null : step.$2,
                child: Words(step.$1),
              ),
            ),
        ],
      ),
    );
  }
}

/// "ON_HOLD" as people read it.
String _spaced(String text) => text.replaceAllMapped(
  RegExp(r'\b[A-Z]+(_[A-Z]+)+\b'),
  (code) => code[0]!.replaceAll('_', ' '),
);
