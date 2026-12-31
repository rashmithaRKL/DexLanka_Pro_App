import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';
import '../reports/business.dart';

typedef Notice = ({String title, int count, Tone tone, BusinessView? view});

/// The main groups of the web app's bell, from the counts in the ERP snapshot. The ERP
/// omits sections a role may not see. Approvals decided in this app have their own card.
List<Notice> notices(Json state, Object? role) {
  bool any(List<String> roles) => role == 'ADMIN' || roles.contains(role);
  int count(String section, String field) {
    final data = state[section];
    return data is Json ? (num.tryParse('${data[field]}') ?? 0).toInt() : 0;
  }

  bool flag(String section, String field) {
    final data = state[section];
    return data is Json && data[field] == true;
  }

  final licence = state['licence'];
  final licenceTitle = licence is! Json
      ? null
      : licence['readOnly'] == true
      ? 'Licence ended: the workspace is read-only'
      : licence['state'] == 'GRACE'
      ? 'Licence in its grace period'
      : licence['state'] == 'VALID' && licence['expiringSoon'] == true
      ? 'Licence expires soon'
      : null;
  final plan = state['subscription'];
  final alerts = plan is Json ? plan['attention'] : null;
  bool planFlag(String field) => alerts is Json && alerts[field] == true;
  final trialEnded = plan is Json && plan['readOnly'] == true;

  final close = state['period_close'];
  final closing = close is Json && close['closed'] == false
      ? count('period_close', 'blocking') +
            count('period_close', 'required_open')
      : 0;
  final yearEnd = state['year_end'];
  final overdueYears = yearEnd is Json && yearEnd['overdue'] is List
      ? (yearEnd['overdue'] as List).length
      : 0;
  final now = colomboTime();
  final today = isoDay(now);
  final purchases = state['purchases'];
  final lateDeliveries = purchases is List
      ? purchases
            .whereType<Json>()
            .where(
              (row) =>
                  const ['APPROVED', 'PARTIAL'].contains(row['status']) &&
                  row.label('due_date', '9999').compareTo(today) < 0,
            )
            .length
      : 0;
  final schedule = state['schedule'];
  final stale =
      schedule is Json &&
      schedule['published'] != null &&
      count('schedule', 'changes_since_publish') > 0;
  final servers = state['shop_servers'];
  final shops = servers is List
      ? servers
            .whereType<Json>()
            .where((row) => row['status'] == 'PAIRED')
            .toList()
      : <Json>[];
  // Sales a shop server sent in the last day and the ERP held back or flagged.
  int review(Json shop) {
    final sync = shop['last_sync'];
    if (sync is! Json) return 0;
    final at = DateTime.tryParse(sync.label('finished_at', ''));
    if (at == null || DateTime.now().difference(at).inHours >= 24) return 0;
    return [
      for (final field in ['flagged', 'held'])
        (num.tryParse('${sync[field]}') ?? 0).toInt(),
    ].fold(0, (sum, value) => sum + value);
  }

  final mrp = state['mrp'];
  final short = mrp is List
      ? mrp
            .whereType<Json>()
            .where((row) => (num.tryParse('${row["shortage"]}') ?? 0) > 0)
            .length
      : 0;
  final waste = state['waste'];
  final expiring = waste is Json ? waste['expiring'] : null;
  final left = waste is Json ? waste['leftovers'] : null;
  final leftovers =
      left is Json &&
          (left['due'] == true ||
              (num.tryParse('${left["overdue"]}') ?? 0) > 0 ||
              left['overdue'] == true)
      ? (num.tryParse('${left["lots"]}') ?? 0).toInt()
      : 0;
  int expiry(String field) =>
      expiring is Json ? (num.tryParse('${expiring[field]}') ?? 0).toInt() : 0;
  Notice red(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.danger, view: view);
  Notice amber(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.warn, view: view);
  Notice info(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.accent, view: view);
  return [
    if (licenceTitle != null)
      (licenceTitle.startsWith('Licence ended') ? red : amber)(licenceTitle, 1),
    if (planFlag('trialEnding'))
      trialEnded
          ? red('Workspace trial ended', 1)
          : amber('Workspace trial ends soon', 1),
    amber('Workspace seat limit reached', planFlag('seatsFull') ? 1 : 0),
    amber(
      'Administrator logins changed by your service provider',
      alerts is Json
          ? (num.tryParse('${alerts["providerActions"]}') ?? 0).toInt()
          : 0,
    ),
    red(
      'Shop servers offline',
      shops
          .where((s) => s['connectivity'] == 'OFFLINE' || s['silent'] == true)
          .length,
    ),
    amber(
      'Offline sales to review',
      shops.fold(0, (sum, shop) => sum + review(shop)),
    ),
    info(
      'Shop servers to update',
      shops.where((s) => s['update_required'] == true).length,
    ),
    amber('Restore drill overdue', flag('backups', 'drill_overdue') ? 1 : 0),
    red('Backup overdue', flag('backups', 'backup_overdue') ? 1 : 0),
    if (!flag('backups', 'backup_overdue'))
      amber('Last backup failed', flag('backups', 'last_failed') ? 1 : 0),
    red('Recalls not contained', count('recalls', 'open')),
    red(
      'Machine breakdowns',
      count('maintenance', 'open_breakdowns'),
      BusinessView.downtime,
    ),
    red(
      'Orders that will finish late',
      count('schedule', 'late_orders'),
      BusinessView.production,
    ),
    red(
      'Overdue manufacturing orders',
      count('metrics', 'overdue'),
      BusinessView.production,
    ),
    red(
      'Critical quality problems',
      count('qualityAlerts', 'open_critical_ncrs'),
      BusinessView.nonconformances,
    ),
    red('Lots past expiry', expiry('expired_lots'), BusinessView.expiry),
    amber(
      'Lots near expiry',
      expiry('lots') - expiry('expired_lots'),
      BusinessView.expiry,
    ),
    amber('Materials running short', short),
    amber(
      'Items below reorder point',
      count('replenishment', 'below_reorder_point'),
      BusinessView.reorder,
    ),
    amber(
      'Recalled customers to notify',
      count('recalls', 'pending_customers'),
    ),
    amber(
      'Overdue maintenance plans',
      count('maintenance', 'overdue_plans'),
      BusinessView.maintenance,
    ),
    amber(
      'Overdue quality actions',
      count('qualityAlerts', 'overdue_capa_actions'),
    ),
    amber(
      'Overdue customer invoices',
      count('receivables', 'overdue_invoices'),
      BusinessView.receivables,
    ),
    amber(
      'Overdue supplier invoices',
      count('payables', 'overdue'),
      BusinessView.payables,
    ),
    amber(
      'Till shifts to review',
      count('pos', 'review_sessions'),
      BusinessView.sessions,
    ),
    amber(
      'Till shifts left open',
      count('pos', 'stale_sessions'),
      BusinessView.sessions,
    ),
    amber('Online cake requests', count('cake_portal', 'requested')),
    amber(
      'Backdating requests to approve on the web',
      count('backdating', 'awaiting_my_approval'),
    ),
    amber(
      'Bank reconciliations to approve on the web',
      count('banking', 'awaiting_my_approval'),
    ),
    amber(
      'Year-end closes to approve on the web',
      count('year_end', 'awaiting_my_approval'),
    ),
    info(
      'Inspections waiting',
      count('metrics', 'pending_qc'),
      BusinessView.inspections,
    ),
    amber('Items blocking the period close', closing),
    amber('Fiscal years not closed', overdueYears),
    amber(
      'Customers due for a reminder letter',
      count('dunning', 'due_customers'),
    ),
    info('Credit holds to review', count('dunning', 'holds_clearable')),
    amber(
      'Orders over their standard cost',
      count('costing', 'unfavourable_orders'),
    ),
    info(
      'Items without a standard cost',
      count('costing', 'items_without_standard'),
    ),
    amber(
      'Products below their target margin',
      count('bakery', 'below_margin'),
    ),
    amber('Leftover lots to record', any(['SALES']) ? leftovers : 0),
    info(
      'Products to mark down',
      any(['SALES']) ? count('waste', 'markdown_hints') : 0,
    ),
    info('Shifts short of crew', count('workforce', 'roster_gaps')),
    info(
      'Cake deposits to verify',
      any(['FINANCE']) ? count('cake_portal', 'transfers_reported') : 0,
    ),
    amber('Bank accounts not reconciled', count('banking', 'stale_count')),
    amber('Supplier deliveries late', lateDeliveries),
    amber('Production schedule out of date', stale && any(['PLANNER']) ? 1 : 0),
    info('Old supplier advances', count('payables_settlement', 'old_advances')),
    info(
      'Customer advances not applied',
      count('receivables_settlement', 'refundable_advances'),
    ),
    info('Ledger accounts to review', count('accounting', 'needs_review')),
    info('Tax items to review', count('tax_compliance', 'attention')),
    info(
      'Starter drafts to review',
      count('industry_packages', 'waiting_drafts'),
    ),
    info('Bank lines to match', count('banking', 'unmatched_lines')),
    info(
      'Deliveries ready to invoice',
      count('receivables', 'ready_to_invoice'),
    ),
  ].where((notice) => notice.count > 0).toList();
}

class AttentionCard extends StatelessWidget {
  const AttentionCard(this.api, this.access, this.state, {super.key});
  final ErpApi api;
  final Access access;
  final Json state;

  @override
  Widget build(BuildContext context) {
    final found = notices(state, access.user['role']);
    final urgent = found.where((n) => n.tone == Tone.danger).length;
    return DexCard(
      child: ListTile(
        leading: IconTile(
          Icons.notifications_none,
          tone: urgent > 0
              ? Tone.danger
              : found.isEmpty
              ? Tone.ok
              : Tone.warn,
        ),
        title: const Txt('Needs attention', weight: semi),
        subtitle: Txt(
          found.isEmpty
              ? 'Nothing needs attention'
              : urgent == 0
              ? '${found.length} to look at'
              : '${found.length} to look at, $urgent urgent',
        ),
        trailing: found.isEmpty ? null : const Icon(Icons.chevron_right),
        onTap: found.isEmpty
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AttentionPage(api, access, found),
                ),
              ),
      ),
    );
  }
}

class AttentionPage extends StatelessWidget {
  const AttentionPage(this.api, this.access, this.found, {super.key});
  final ErpApi api;
  final Access access;
  final List<Notice> found;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Needs attention')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (tone, title) in const [
            (Tone.danger, 'Urgent'),
            (Tone.warn, 'Soon'),
            (Tone.accent, 'To do'),
          ])
            if (found.any((n) => n.tone == tone))
              InfoSection(title, [
                for (final notice in found.where((n) => n.tone == tone))
                  row(context, notice),
              ]),
        ],
      ),
    ),
  );

  Widget row(BuildContext context, Notice notice) {
    final view = notice.view;
    final open = view != null && access.canBrowse(view);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Txt(notice.title, weight: medium),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Txt('${notice.count}', size: 17, weight: bold),
          SizedBox(
            width: 28,
            child: open ? const Icon(Icons.chevron_right) : null,
          ),
        ],
      ),
      onTap: open
          ? () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => BusinessPage(api, access, view),
              ),
            )
          : null,
    );
  }
}
