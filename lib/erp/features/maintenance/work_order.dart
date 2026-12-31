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
  final notes = <TextEditingController>[];

  /// The checklist as first read, so that only changes made here are sent.
  List<Json> loaded = const [];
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
      loaded = checklist;
      results.clear();
      for (final (i, item) in checklist.indexed) {
        if (item['result'] is String) results[i] = item['result'];
        if (i == notes.length) notes.add(TextEditingController());
        notes[i].text = item.label('note', '');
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
    for (final note in notes) {
      note.dispose();
    }
    super.dispose();
  }

  Json get work => {
    'findings': findings.text.trim(),
    'actions': actions.text.trim(),
    'checklist': [
      for (final (i, item) in loaded.indexed)
        if (results[i] != item['result'] ||
            notes[i].text.trim() != item.label('note', ''))
          {'index': i, 'result': ?results[i], 'note': notes[i].text.trim()},
    ],
  };

  Future<void> step(String action, String done, [Json body = const {}]) =>
      send(action, body, (key) async {
        final result = await widget.api.repair(widget.id, action, body, key);
        // The saved notes are the ERP's again; read them back with the order.
        if (action == 'progress') filled = false;
        return result;
      }, done);

  /// Choices for a form, or null when they could not be read.
  Future<List<Json>?> choices(Future<Json> Function() read) async {
    setState(() {
      posting = true;
      error = null;
    });
    try {
      return (await read()).rows('items');
    } on ErpError catch (e) {
      error = e.message;
      return null;
    } finally {
      if (mounted) setState(() => posting = false);
    }
  }

  Map<String, String> names(List<Json> people) => {
    for (final person in people) person['id'] as String: person.label('name'),
  };

  Future<void> schedule(Json order) async {
    final people = await choices(widget.api.technicians);
    if (people == null || !mounted) return;
    final answers = await askFor(
      context,
      'Schedule work',
      'The machine is planned to be unavailable for production during this time.',
      [
        Ask(
          'Start',
          required: true,
          moment: true,
          initial: order.label('scheduled_start', ''),
        ),
        Ask(
          'End',
          required: true,
          moment: true,
          initial: order.label('scheduled_end', ''),
        ),
        Ask(
          'Technician',
          options: names(people),
          initial: order.label('assignee_id', ''),
        ),
      ],
      'Save schedule',
      check: (a) => DateTime.parse(a[1]).isAfter(DateTime.parse(a[0]))
          ? null
          : 'The end must be after the start.',
    );
    if (answers == null || !mounted) return;
    await step('schedule', 'Work scheduled', {
      'scheduledStart': answers[0],
      'scheduledEnd': answers[1],
      if (answers[2].isNotEmpty) 'assigneeId': answers[2],
    });
  }

  Future<void> issuePart() async {
    final parts = await choices(widget.api.spareParts);
    if (parts == null || !mounted) return;
    final stocked = {
      for (final part in parts)
        if ((num.tryParse(part.label('available', '')) ?? 0) > 0)
          part['id'] as String:
              '${part.label("name")} (${part.label("available")} ${part.label("uom", "")})',
    };
    if (stocked.isEmpty) {
      return setState(() => error = 'No spare parts are in stock.');
    }
    final answers = await askFor(
      context,
      'Issue a spare part',
      'The part leaves stock now, oldest lots first.',
      [
        Ask('Spare part', required: true, options: stocked),
        const Ask('Quantity', required: true, number: true),
        const Ask('Notes'),
      ],
      'Issue part',
      check: (a) => quantity(a[1]) == null ? 'Enter a quantity.' : null,
    );
    if (answers == null || !mounted) return;
    await step('parts', 'Part issued', {
      'itemId': answers[0],
      'quantity': num.parse(answers[1]),
      'notes': answers[2],
    });
  }

  Future<void> returnPart(Json part) async {
    final answers = await askFor(
      context,
      'Return unused parts',
      'They go back to the lot they came from.',
      [
        Ask(
          'Quantity',
          required: true,
          number: true,
          initial: part.label('returnable'),
        ),
        const Ask('Notes'),
      ],
      'Return',
      check: (a) => quantity(a.first) == null ? 'Enter a quantity.' : null,
    );
    if (answers == null || !mounted) return;
    await step(
      'parts/${Uri.encodeComponent(part["id"])}/return',
      'Part returned',
      {'quantity': num.parse(answers.first), 'notes': answers.last},
    );
  }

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
    final people = await choices(widget.api.technicians);
    if (people == null || !mounted) return;
    final answers = await askFor(
      context,
      'Log hours',
      'Hours are costed at the maintenance labour rate.',
      [
        const Ask('Hours', required: true, number: true),
        Ask(
          'Technician',
          options: names(people),
          initial: '${widget.access.user["id"]}',
        ),
        const Ask('Notes'),
      ],
      'Log hours',
      check: (a) =>
          quantity(a.first) == null ? 'Enter the hours worked.' : null,
    );
    if (answers != null && mounted) {
      await step('labour', 'Hours logged', {
        'hours': num.parse(answers.first),
        if (answers[1].isNotEmpty) 'technicianId': answers[1],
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
    final issuable =
        widget.access.repairs &&
        const ['APPROVED', 'SCHEDULED', 'IN_PROGRESS'].contains(status);
    final parts = data.rows('parts');
    final labour = data.rows('labour');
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
            InfoPair(
              'Planned',
              '${clockText(order.label("scheduled_start"))} to ${clockText(order.label("scheduled_end", ""))}',
            ),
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
              if (working) ...[
                Picker(
                  item.label('task'),
                  const {'PASS': 'Passed', 'FAIL': 'Failed', 'NA': 'N/A'},
                  results[i],
                  (value) => setState(() => results[i] = value!),
                ),
                TextField(
                  controller: notes[i],
                  enabled: !posting,
                  maxLength: 400,
                  decoration: InputDecoration(labelText: tr('Note')),
                ),
              ] else
                InfoPair(
                  item.label('task'),
                  [
                    item.label('result'),
                    if (item.label('note', '').isNotEmpty) item.label('note'),
                  ].join('  ·  '),
                ),
          ]),
        if (parts.isNotEmpty)
          InfoSection('Spare parts', [
            for (final part in parts) ...[
              InfoPair(
                '${part.label("item")}  ·  ${part.label("lot")}',
                '${part['kind'] == 'ISSUE' ? 'Issued' : 'Returned'}  ·  ${part.label("quantity")} ${part.label("uom", "")}',
              ),
              if (issuable &&
                  (num.tryParse(part.label('returnable', '')) ?? 0) > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: on(() => returnPart(part)),
                    child: const Words('Return unused parts'),
                  ),
                ),
            ],
          ]),
        if (labour.isNotEmpty)
          InfoSection('Hours', [
            for (final entry in labour)
              InfoPair(entry.label('technician'), entry.label('hours')),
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
        if (open && status != 'REQUESTED' && widget.access.plansRepairs) ...[
          OutlinedButton(
            onPressed: on(() => schedule(order)),
            child: const Words('Schedule work'),
          ),
          const SizedBox(height: 8),
        ],
        if (issuable) ...[
          OutlinedButton(
            onPressed: on(issuePart),
            child: const Words('Issue a spare part'),
          ),
          const SizedBox(height: 8),
        ],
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
