import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// One maintenance work order with the steps its status and the role allow.
class WorkOrderPage extends StatefulWidget {
  const WorkOrderPage(this.api, this.access, this.id, {super.key});
  final ErpApi api;
  final Access access;
  final String id;
  @override
  State<WorkOrderPage> createState() => _WorkOrderPageState();
}

class _WorkOrderPageState extends State<WorkOrderPage> with Commands {
  final findings = TextEditingController();
  final actions = TextEditingController();
  final results = <int, String>{};
  bool filled = false;
  late Future<Json> data = read();

  Future<Json> read() async {
    final data = await widget.api.workOrder(widget.id);
    final order = data.object('order');
    if (order['id'] != widget.id) throw invalidReply;
    final checklist = data.rows('checklist');
    if (!filled) {
      filled = true;
      findings.text = order.label('findings', '');
      actions.text = order.label('actions', '');
      for (final (i, item) in checklist.indexed) {
        if (item['result'] is String) results[i] = item['result'];
      }
    }
    return data;
  }

  @override
  void reload() => setState(() {
    data = read();
  });

  @override
  void dispose() {
    findings.dispose();
    actions.dispose();
    super.dispose();
  }

  Json get work => {
    'findings': findings.text.trim(),
    'actions': actions.text.trim(),
    'checklist': [
      for (final entry in results.entries)
        {'index': entry.key, 'result': entry.value},
    ],
  };

  Future<void> step(String action, String done, [Json body = const {}]) => send(
    action,
    body,
    (key) => widget.api.repair(widget.id, action, body, key),
    done,
  );

  Future<void> cancel() async {
    final answers = await askFor(
      context,
      'Cancel this work?',
      'The work order is closed without a repair.',
      const [Ask('Reason', required: true)],
      'Cancel work',
    );
    if (answers != null && mounted) {
      await step('cancel', 'Work cancelled', {'reason': answers.single});
    }
  }

  Future<void> logHours() async {
    final answers = await askFor(
      context,
      'Log hours',
      'Your hours are costed at the maintenance labour rate.',
      const [Ask('Hours', required: true, number: true), Ask('Notes')],
      'Log hours',
      check: (a) =>
          quantity(a.first) == null ? 'Enter the hours worked.' : null,
    );
    if (answers != null && mounted) {
      await step('labour', 'Hours logged', {
        'hours': num.parse(answers.first),
        'notes': answers.last,
      });
    }
  }

  Future<void> complete(int items) async {
    if (findings.text.trim().isEmpty || results.length < items) {
      return setState(
        () => error = findings.text.trim().isEmpty
            ? 'Describe what you found before completing the work.'
            : 'Record a result for every checklist item.',
      );
    }
    final answers = await askFor(
      context,
      'Complete this work?',
      'The machine becomes available again and its open downtime is closed.',
      const [Ask('Meter reading (optional)', number: true)],
      'Complete',
    );
    if (answers == null || !mounted) return;
    await step('complete', 'Work completed', {
      ...work,
      if (answers.single.isNotEmpty) 'meterReading': num.parse(answers.single),
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(title: const Words('Maintenance work')),
      body: SafeArea(
        child: FutureBuilder<Json>(
          future: data,
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return RetryCard(message: '${snap.error}', retry: reload);
            }
            return details(snap.requireData);
          },
        ),
      ),
    ),
  );

  Widget details(Json data) {
    final order = data.object('order');
    final checklist = data.rows('checklist');
    final status = order.label('status');
    final working = status == 'IN_PROGRESS' && widget.access.repairs;
    final open = const ['REQUESTED', 'APPROVED', 'SCHEDULED'].contains(status);
    VoidCallback? on(VoidCallback action) => posting ? null : action;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Txt(order.label('title'), size: 22, weight: bold),
        const SizedBox(height: 6),
        Txt(
          '${order.label("number")}  ·  ${status.replaceAll("_", " ")}',
          color: context.colors.text2,
        ),
        if (order.label('description', '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Txt(order.label('description')),
          ),
        InfoSection('Work', [
          InfoPair(
            'Machine',
            '${order.label("machine")} ${order.label("machine_name", "")}',
          ),
          InfoPair('Priority', order.label('priority')),
          if (order['due_date'] != null)
            InfoPair('Due', order.label('due_date')),
          if (order['scheduled_start'] != null)
            InfoPair('Planned', clockText(order.label('scheduled_start'))),
          InfoPair('Requested by', order.label('requested_by_name')),
          if (order['assignee'] != null)
            InfoPair('Assigned to', order.label('assignee')),
          if (order['started_at'] != null)
            InfoPair('Started', clockText(order.label('started_at'))),
          InfoPair('Hours', order.label('labour_hours')),
          if (order['total_cost'] != null)
            InfoPair(
              'Cost',
              moneyText(widget.access.user, order, 'total_cost'),
            ),
        ]),
        if (checklist.isNotEmpty)
          InfoSection('Checklist', [
            for (final (i, item) in checklist.indexed)
              working
                  ? Picker(
                      item.label('task'),
                      const {'PASS': 'Passed', 'FAIL': 'Failed', 'NA': 'N/A'},
                      results[i],
                      (value) => setState(() => results[i] = value!),
                    )
                  : InfoPair(item.label('task'), item.label('result')),
          ]),
        if (working) ...[
          const SizedBox(height: 20),
          TextField(
            controller: findings,
            enabled: !posting,
            minLines: 2,
            maxLines: 6,
            maxLength: 4000,
            decoration: InputDecoration(labelText: tr('What you found')),
          ),
          TextField(
            controller: actions,
            enabled: !posting,
            minLines: 2,
            maxLines: 6,
            maxLength: 4000,
            decoration: InputDecoration(labelText: tr('What you did')),
          ),
        ] else ...[
          if (order.label('findings', '').isNotEmpty)
            InfoSection('What was found', [Txt(order.label('findings'))]),
          if (order.label('actions', '').isNotEmpty)
            InfoSection('What was done', [Txt(order.label('actions'))]),
        ],
        errorLine,
        const SizedBox(height: 16),
        if (status == 'REQUESTED' && widget.access.plansRepairs)
          order['requested_by'] == widget.access.user['id']
              ? const Txt('Another planner must approve work you requested.')
              : FilledButton(
                  onPressed: on(() => step('approve', 'Work approved')),
                  child: const Words('Approve work'),
                ),
        if (open && status != 'REQUESTED' && widget.access.repairs)
          FilledButton(
            onPressed: on(() async {
              if (await confirm(
                    context,
                    'Start this work?',
                    'The machine is marked as under maintenance until you complete the work.',
                    'Start work',
                  ) &&
                  mounted) {
                await step('start', 'Work started');
              }
            }),
            child: const Words('Start work'),
          ),
        if (working) ...[
          OutlinedButton(
            onPressed: on(() => step('progress', 'Progress saved', work)),
            child: const Words('Save progress'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: on(logHours),
            child: const Words('Log hours'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: on(() => complete(checklist.length)),
            child: const Words('Complete work'),
          ),
        ],
        if (open && widget.access.plansRepairs)
          TextButton(onPressed: on(cancel), child: const Words('Cancel work')),
      ],
    );
  }
}
