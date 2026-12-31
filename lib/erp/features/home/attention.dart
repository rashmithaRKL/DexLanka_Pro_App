import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../reports/business.dart';

typedef Notice = ({String title, int count, Tone tone, BusinessView? view});

/// The main groups of the web app's bell, from the counts in the ERP snapshot. The ERP
/// omits sections a role may not see. Approvals decided in this app have their own card.
List<Notice> notices(Json state) {
  int count(String section, String field) {
    final data = state[section];
    return data is Json ? (num.tryParse('${data[field]}') ?? 0).toInt() : 0;
  }

  bool flag(String section, String field) {
    final data = state[section];
    return data is Json && data[field] == true;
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
  int expiry(String field) =>
      expiring is Json ? (num.tryParse('${expiring[field]}') ?? 0).toInt() : 0;
  Notice red(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.danger, view: view);
  Notice amber(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.warn, view: view);
  Notice info(String title, int count, [BusinessView? view]) =>
      (title: title, count: count, tone: Tone.accent, view: view);
  return [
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
    amber('Overdue maintenance plans', count('maintenance', 'overdue_plans')),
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
    final found = notices(state);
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
    appBar: AppBar(title: const Text('Needs attention')),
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
