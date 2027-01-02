import 'dart:async';

import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../utils/format.dart';
import '../../../widgets/basics.dart';
import '../../../widgets/charts.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../approvals/approvals.dart';
import '../pos/till_page.dart';
import '../pos/till_store.dart';
import '../printing/printers.dart';
import '../records/records.dart';
import '../../core/device.dart';
import '../staff/my_time.dart';
import 'attention.dart';
import '../assistant/assistant.dart';
import '../stock/stock_work.dart';
import '../reports/business.dart';

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.api,
    required this.user,
    required this.signOut,
    required this.changeScope,
    this.appearance = ThemeMode.system,
    this.setAppearance,
    this.setLanguage,
  });
  final ThemeMode appearance;
  final ValueChanged<ThemeMode>? setAppearance;
  final ValueChanged<String>? setLanguage;
  final ErpApi api;
  final Json user;
  final VoidCallback signOut;
  final void Function(String, String) changeScope;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  late Section selected = sections.first;
  int revision = 0;
  String search = '';
  bool pending = false;
  late final access = Access(widget.user);
  late final sections = [
    if (!access.scoped) Section.overview,
    if (access.receipts) Section.receipts,
    if (access.inventory) Section.inventory,
    if (access.orders) Section.orders,
    Section.account,
  ];

  @override
  void initState() {
    super.initState();
    if (!access.sells) return;
    // Sales taken offline go out after the sign-in, also without opening the till.
    unawaited(sendSales());
    if (widget.user['role'] == 'CASHIER') {
      WidgetsBinding.instance.addPostFrameCallback((_) => sell());
    }
  }

  Future<void> sendSales() async {
    try {
      final result = await TillStore(widget.api, widget.user).sync();
      if (mounted && result.message.isNotEmpty) {
        notifyUser(context, result.message);
      }
    } on ErpError {
      // The till shows what still waits.
    }
  }

  Future<void> sell() async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TillPage(widget.api, widget.user),
      ),
    );
    if (mounted) setState(() => revision++);
  }

  void select(Section section, {String query = '', bool awaiting = false}) {
    setState(() {
      selected = section;
      search = query;
      pending = awaiting;
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.user;
    final company = me.object('company');
    final tenant = me.object('tenant');
    final c = context.colors;
    // Android Back returns to the first tab before it leaves the app.
    return PopScope(
      canPop: selected == sections.first,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) select(sections.first);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: c.bg,
          centerTitle: false,
          titleSpacing: 18,
          actions: [
            if (access.assistant)
              IconButton(
                tooltip: tr('Ask DexLanka'),
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AssistantPage(widget.api)),
                ),
              ),
            if (access.canCount || access.branchTransfers || access.canReceive)
              IconButton(
                tooltip: tr('Stock operations'),
                icon: const Icon(Icons.warehouse_outlined),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StockWork(widget.api, me),
                    ),
                  );
                  if (mounted) setState(() => revision++);
                },
              ),
          ],
          title: InkWell(
            onTap: () => select(Section.account),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.hero,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Txt(
                    'D',
                    color: Colors.white,
                    size: 19,
                    weight: bold,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Txt.eyebrow(
                        tenant.label('name'),
                        color: c.text2,
                        size: 10,
                      ),
                      Txt(
                        company.label('name'),
                        size: 16,
                        weight: semi,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.unfold_more, size: 20),
              ],
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: switch (selected) {
                Section.overview => _Overview(
                  key: ValueKey(revision),
                  api: widget.api,
                  access: access,
                  select: select,
                ),
                Section.account => account(),
                _ => Records(
                  key: ValueKey((selected, revision)),
                  section: selected,
                  api: widget.api,
                  user: me,
                  initialSearch: search,
                  pending: pending,
                ),
              },
            ),
          ),
        ),
        floatingActionButton:
            access.sells &&
                const [Section.overview, Section.receipts].contains(selected)
            ? FloatingActionButton.extended(
                onPressed: sell,
                icon: const Icon(Icons.point_of_sale),
                label: const Words('Sell'),
              )
            : null,
        bottomNavigationBar: sections.length < 2
            ? null
            : NavigationBar(
                height: 70,
                backgroundColor: c.surface,
                indicatorColor: c.accentTint,
                selectedIndex: sections.indexOf(selected),
                onDestinationSelected: (index) => select(sections[index]),
                destinations: [
                  for (final section in sections)
                    NavigationDestination(
                      icon: Icon(section.icon, color: c.text2),
                      selectedIcon: Icon(section.icon, color: c.accentInk),
                      label: tr(section.title),
                    ),
                ],
              ),
      ),
    );
  }

  late final unlock = DeviceUnlock(widget.api);
  late Future<bool> hasUnlock = unlock.enabled();
  bool changingLock = false;
  Future<void> toggleUnlock(bool enabled) async {
    setState(() => changingLock = true);
    try {
      if (enabled) {
        await unlock.save();
      } else {
        await unlock.forget();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Words(
              e is ErpError
                  ? e.message
                  : 'Biometrics unavailable or cancelled. Check device settings.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          changingLock = false;
          hasUnlock = unlock.enabled();
        });
      }
    }
  }

  Widget account() {
    final me = widget.user;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Txt('Account', size: 26, weight: bold),
        const SizedBox(height: 16),
        DexCard(
          child: ListTile(
            leading: const IconTile(Icons.person_outline),
            title: Words(me.label('name')),
            subtitle: Words('${me.label("email")}\n${me.label("role")}'),
          ),
        ),
        for (final scope in ['workspace', 'company']) ...[
          const SizedBox(height: 22),
          Txt.eyebrow(scope, color: context.colors.text2),
          const SizedBox(height: 10),
          DexCard(
            child: Column(
              children: [
                for (final row in members(me, scope))
                  ListTile(
                    title: Words(row.label('name')),
                    subtitle: Words(row.label('role', me.label('role'))),
                    trailing: active(me, scope, row)
                        ? Icon(Icons.check_circle, color: context.colors.ok)
                        : const Icon(Icons.chevron_right),
                    onTap:
                        active(me, scope, row) ||
                            (scope == 'company' && access.scoped)
                        ? null
                        : () => widget.changeScope(scope, row['id']),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (access.myTime) ...[
          DexCard(
            child: ListTile(
              leading: const IconTile(Icons.schedule),
              title: const Words('My time and leave'),
              subtitle: const Words('Clock in or out, timesheet, leave'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => MyTimePage(widget.api)),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (BusinessView.values.any(access.canBrowse)) ...[
          DexCard(
            child: ListTile(
              leading: const IconTile(Icons.bar_chart_outlined),
              title: const Words('Reports and directories'),
              subtitle: Words(me.object('company').label('name')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BusinessMenu(widget.api, access),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (access.canReprint) ...[
          DexCard(
            child: ListTile(
              leading: const IconTile(Icons.print_outlined),
              title: const Words('Printers'),
              subtitle: const Words('See which are connected, add or test one'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PrintersPage(me.object('tenant').label('name')),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.setLanguage != null) ...[
          DexCard(
            child: ListTile(
              leading: const Icon(Icons.translate),
              title: const Words('Language'),
              trailing: LanguagePicker(widget.setLanguage!),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.setAppearance != null) ...[
          DexCard(
            child: ListTile(
              leading: const Icon(Icons.contrast),
              title: const Words('Appearance'),
              trailing: DropdownButton<ThemeMode>(
                value: widget.appearance,
                items: const [
                  DropdownMenuItem(
                    value: ThemeMode.system,
                    child: Words('System'),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.light,
                    child: Words('Light'),
                  ),
                  DropdownMenuItem(value: ThemeMode.dark, child: Words('Dark')),
                ],
                onChanged: (mode) {
                  if (mode != null) widget.setAppearance!(mode);
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        FutureBuilder<bool>(
          future: hasUnlock,
          builder: (_, state) => DexCard(
            child: SwitchListTile(
              title: const Words('Biometric unlock'),
              subtitle: const Words(
                'Resume this session after restarting DexLanka Pro. Signing out or switching companies clears it.',
              ),
              value: state.data ?? false,
              onChanged: changingLock || !state.hasData ? null : toggleUnlock,
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: widget.signOut,
          icon: const Icon(Icons.logout),
          label: const Words('Sign out'),
        ),
        const SizedBox(height: 12),
        Txt(
          widget.api.server.authority,
          color: context.colors.text2,
          align: TextAlign.center,
          size: 12,
        ),
      ],
    );
  }

  List<Json> members(Json me, String scope) {
    final key = scope == 'workspace' ? 'workspaces' : 'companies';
    final list = me[key];
    return list is List && list.isNotEmpty
        ? me.rows(key)
        : [me.object(scope == 'workspace' ? 'tenant' : 'company')];
  }

  bool active(Json me, String scope, Json row) =>
      me.object(scope == 'workspace' ? 'tenant' : 'company')['id'] == row['id'];
}

class _Overview extends StatefulWidget {
  const _Overview({
    super.key,
    required this.api,
    required this.access,
    required this.select,
  });
  final ErpApi api;
  final Access access;
  final void Function(Section, {String query, bool awaiting}) select;
  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  late Future<Json> snapshot;
  late Future<Json>? sales;
  late Future<Json>? purchasing;
  late DateTime today;

  @override
  void initState() {
    super.initState();
    load();
  }

  String date(int offset) =>
      today.subtract(Duration(days: offset)).toIso8601String().split('T').first;

  void load() {
    today = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    snapshot = widget.api.state();
    sales = widget.access.reports ? widget.api.sales(date(6), date(0)) : null;
    purchasing = widget.access.orders
        ? widget.api.orders(status: 'SUBMITTED')
        : null;
  }

  Future<void> refresh() async {
    setState(load);
    try {
      await Future.wait([
        snapshot,
        if (sales != null) sales!,
        if (purchasing != null) purchasing!,
      ]);
    } on ErpError {
      // Each panel displays its own error, leaving other permitted reads available.
    }
  }

  Widget panel(Future<Json> request, Widget Function(Json) render) =>
      FutureBuilder<Json>(
        future: request,
        builder: (context, result) {
          if (result.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: LinearProgressIndicator(),
            );
          }
          if (result.hasData) {
            try {
              return render(result.data!);
            } on ErpError {
              return RetryCard(message: invalidReply.message, retry: refresh);
            }
          }
          return RetryCard(message: result.error.toString(), retry: refresh);
        },
      );

  @override
  Widget build(BuildContext context) {
    final me = widget.access.user;
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 88),
        children: [
          Row(
            children: [
              const Expanded(
                child: Txt(
                  'Overview',
                  size: 27,
                  weight: bold,
                  tracking: -0.035,
                ),
              ),
              IconButton(
                tooltip: tr('Refresh'),
                onPressed: refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          Txt(
            '${formatShortDate(today)}  ·  ${me.label("name")}',
            color: context.colors.text2,
          ),
          const SizedBox(height: 18),
          if (sales != null) ...[
            panel(sales!, salesCard),
            const SizedBox(height: 16),
          ],
          if (widget.access.receipts && sales == null) ...[
            DexCard(
              child: ListTile(
                leading: const IconTile(Icons.receipt_long_outlined),
                title: const Words('Your sales receipts'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.select(Section.receipts),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (purchasing != null) ...[
            panel(
              purchasing!,
              (data) => DexCard(
                child: ListTile(
                  leading: const IconTile(
                    Icons.assignment_turned_in_outlined,
                    tone: Tone.warn,
                  ),
                  title: const Txt('Awaiting approval', weight: semi),
                  subtitle: Txt(
                    data.number('total') == 1
                        ? '1 purchase order'
                        : '${data.number("total")} purchase orders',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.select(Section.orders, awaiting: true),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (ApprovalKind.values.any(widget.access.canDecide)) ...[
            ApprovalsCard(key: ValueKey(snapshot), widget.api, widget.access),
            const SizedBox(height: 16),
          ],
          panel(
            snapshot,
            (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AttentionCard(widget.api, widget.access, data),
                const SizedBox(height: 16),
                operations(data),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget salesCard(Json report) {
    final amounts = List<double>.filled(7, 0);
    var count = 0;
    final dates = [for (var i = 6; i >= 0; i--) date(i)];
    for (final day in report.rows('days')) {
      final index = dates.indexOf(day.label('business_date'));
      if (index < 0) throw invalidReply;
      amounts[index] += day.number('net_sales').toDouble();
      count += day.number('receipts').toInt();
    }
    final currency = widget.access.user.object('tenant').label('currency');
    return Tap(
      onTap: () => widget.select(Section.receipts),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            colors: [context.colors.hero, const Color(0xff263973)],
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Txt(
                    'Net POS sales  ·  7 days',
                    color: Color(0xffcbd5ff),
                    weight: semi,
                  ),
                ),
                Icon(Icons.arrow_forward, color: Colors.white, size: 19),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Txt(
                formatMoney(
                  amounts.reduce((a, b) => a + b),
                  currency: currency,
                  cents: true,
                ),
                size: 29,
                weight: bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 20),
            Sparkline(
              values: amounts,
              height: 54,
              color: const Color(0xff66e8c4),
            ),
            const SizedBox(height: 14),
            Txt(
              '$count receipts  ·  ${dates.first} – ${dates.last}',
              color: const Color(0xffcbd5ff),
              size: 12,
            ),
            const SizedBox(height: 6),
            const Txt(
              'All accessible registers in this workspace',
              color: Color(0xffcbd5ff),
              size: 12,
            ),
          ],
        ),
      ),
    );
  }

  Widget operations(Json data) {
    // The ERP leaves these out for a cashier.
    final metrics = data['metrics'] == null
        ? <String, dynamic>{}
        : data.object('metrics');
    final items = data['items'] == null ? <Json>[] : data.rows('items');
    final low = items
        .where(
          (item) =>
              item['active'] != false &&
              !const [
                'SERVICE',
                'NON_STOCK',
                'DIGITAL',
                'KIT',
                'MADE_TO_ORDER',
              ].contains(item['type']) &&
              item['available'] != null &&
              item['reorder_level'] != null &&
              item.number('reorder_level') > 0 &&
              item.number('available') <= item.number('reorder_level'),
        )
        .toList();
    double ratio(Json item) =>
        item.number('available') / item.number('reorder_level');
    low.sort((a, b) => ratio(a).compareTo(ratio(b)));
    final c = context.colors;
    final labels = {
      'pending_qc': 'Pending inspections',
      'active_orders': 'Active production orders',
      'overdue': 'Overdue orders',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (labels.keys.any((key) => metrics[key] != null)) ...[
          const Txt('Operations', size: 18, weight: semi),
          const SizedBox(height: 10),
          DexCard(
            child: Column(
              children: [
                for (final entry in labels.entries)
                  if (metrics[entry.key] != null)
                    ListTile(
                      dense: true,
                      title: Txt(entry.value, color: c.text2),
                      trailing: Txt(
                        metrics.label(entry.key),
                        size: 17,
                        weight: bold,
                      ),
                    ),
              ],
            ),
          ),
        ],
        if (widget.access.inventory) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(child: Txt('Low stock', size: 18, weight: semi)),
              TextButton(
                onPressed: () => widget.select(Section.inventory),
                child: const Words('View stock'),
              ),
            ],
          ),
          if (data['truncated']?['items'] == true || data['items'] == null)
            const Txt('Only items in the available snapshot are shown.'),
          DexCard(
            child: Column(
              children: [
                if (low.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Txt('No low stock in this snapshot.'),
                  ),
                for (final item in low.take(6))
                  ListTile(
                    title: Txt(item.label('name'), weight: semi, maxLines: 2),
                    subtitle: Txt(
                      '${item.label("sku")}  ·  Reorder at ${item.label("reorder_level")}',
                      size: 12,
                      color: c.text2,
                    ),
                    trailing: Txt(
                      '${item.label("available")} ${item.label("uom")}',
                      weight: bold,
                      color: c.warnInk,
                    ),
                    onTap: () => widget.select(
                      Section.inventory,
                      query: item.label('sku', ''),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (!widget.access.inventory &&
            !labels.keys.any((key) => metrics[key] != null))
          const DexCard(
            padding: EdgeInsets.all(18),
            child: Txt(
              'No operational metrics are available for this account.',
            ),
          ),
      ],
    );
  }
}
