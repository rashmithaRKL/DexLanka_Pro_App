import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Work centers, then the queue of one, then one operation.
class ShopFloorPage extends StatelessWidget {
  const ShopFloorPage(this.api, this.access, {super.key});
  final ErpApi api;
  final Access access;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Shop floor')),
    body: SafeArea(
      child: LoadPanel<Json>(
        load: api.workCenters,
        render: (data, reload) => RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final row in data.rows('items'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DexCard(
                    child: ListTile(
                      title: Words(
                        '${row.label("code")} · ${row.label("name")}',
                      ),
                      subtitle: Words(
                        '${row.label("status")}\n${row.label("ready")} ready · ${row.label("running")} running · ${row.label("paused")} paused',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => _QueuePage(api, access, row),
                          ),
                        );
                        reload();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _QueuePage extends StatelessWidget {
  const _QueuePage(this.api, this.access, this.machine);
  final ErpApi api;
  final Access access;
  final Json machine;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Words(machine.label('name'))),
    body: SafeArea(
      child: LoadPanel<Json>(
        load: () => api.workQueue(machine['id']),
        render: (data, reload) {
          final rows = data.rows('items');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (rows.isEmpty)
                const Center(child: Txt('No operations are waiting here')),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DexCard(
                    child: ListTile(
                      title: Words('${row.label("seq")}. ${row.label("name")}'),
                      subtitle: Words(
                        '${row.label("order_number")} · ${row.label("status").replaceAll("_", " ")}\n${row.label("good_qty")} of ${row.label("planned_quantity")} good',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => OperationPage(
                              api,
                              access,
                              row['id'],
                              machineId: machine['id'],
                            ),
                          ),
                        );
                        reload();
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class OperationPage extends StatefulWidget {
  const OperationPage(
    this.api,
    this.access,
    this.id, {
    super.key,
    required this.machineId,
  });
  final ErpApi api;
  final Access access;
  final String id;

  /// Where the operation starts: its planned work center or an alternate.
  final String machineId;
  @override
  State<OperationPage> createState() => _OperationPageState();
}

class _OperationPageState extends State<OperationPage> with Commands {
  late Future<Json> data = read();

  Future<Json> read() async {
    final data = await widget.api.operation(widget.id);
    if (data.object('operation')['id'] != widget.id) throw invalidReply;
    return data;
  }

  @override
  void reload() => setState(() {
    data = read();
  });

  Future<void> step(String action, String done, [Json body = const {}]) => send(
    action,
    body,
    (key) => widget.api.operate(widget.id, action, body, key),
    done,
  );

  /// Starts or resumes. A planner may name a reason when the skill is missing.
  Future<void> run(bool resume) async {
    final answers = await askFor(
      context,
      resume ? 'Resume this operation?' : 'Start this operation?',
      [
        'Your time on it is recorded from now.',
        if (widget.access.mayOverrideSkill)
          'A reason is needed only without the required skill.',
      ].join('\n'),
      [if (widget.access.mayOverrideSkill) const Ask('Reason (optional)')],
      resume ? 'Resume' : 'Start',
    );
    if (answers == null || !mounted) return;
    final reason = answers.firstOrNull ?? '';
    await step(
      resume ? 'resume' : 'start',
      resume ? 'Operation resumed' : 'Operation started',
      {
        if (!resume) 'machineId': widget.machineId,
        if (reason.isNotEmpty) 'overrideReason': reason,
      },
    );
  }

  Future<void> pause() async {
    final answers = await askFor(context, 'Pause this operation?', '', const [
      Ask('Reason (optional)'),
    ], 'Pause');
    if (answers != null && mounted) {
      await step('pause', 'Operation paused', {'reason': answers.single});
    }
  }

  Future<void> quantities(bool finish, Json operation) async {
    final reported =
        operation.number('good_qty') + operation.number('scrap_qty') > 0;
    final answers = await askFor(
      context,
      finish ? 'Finish this operation?' : 'Report quantity',
      finish
          ? 'Enter only what was not reported yet. The next operation becomes ready.'
          : 'Enter what was made since the last report.',
      const [
        Ask('Good quantity', number: true, initial: '0', required: true),
        Ask('Scrap quantity', number: true, initial: '0', required: true),
        Ask('Notes (required for scrap)', max: 2000),
      ],
      finish ? 'Finish' : 'Report',
      check: (a) {
        final good = num.parse(a[0]), scrap = num.parse(a[1]);
        if (scrap > 0 && a[2].isEmpty) return 'Give a reason for the scrap.';
        if (good + scrap == 0 && !(finish && reported)) {
          return 'Enter a good or scrap quantity.';
        }
        return null;
      },
    );
    if (answers == null || !mounted) return;
    await step(
      finish ? 'finish' : 'report',
      finish ? 'Operation finished' : 'Quantity reported',
      {
        'goodQty': num.parse(answers[0]),
        'scrapQty': num.parse(answers[1]),
        'notes': answers[2],
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(title: const Words('Operation')),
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
            return details(
              snap.requireData.object('operation'),
              snap.requireData.object('order'),
            );
          },
        ),
      ),
    ),
  );

  Widget details(Json op, Json order) {
    final status = op.label('status');
    final open = const ['IN_PROGRESS', 'PAUSED'].contains(status);
    VoidCallback? on(VoidCallback action) => posting ? null : action;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Txt('${op.label("seq")}. ${op.label("name")}', size: 22, weight: bold),
        const SizedBox(height: 6),
        Txt(
          [
            order.label('number'),
            status.replaceAll('_', ' '),
            if (op['activity'] != null) op.label('activity'),
          ].where((text) => text.isNotEmpty).join('  ·  '),
          color: context.colors.text2,
        ),
        InfoSection('Progress', [
          InfoPair('Product', order.label('product')),
          InfoPair('Planned', op.label('planned_quantity')),
          InfoPair('Good', op.label('good_qty')),
          InfoPair('Scrap', op.label('scrap_qty')),
          InfoPair('Work center', op.label('machine_code')),
          InfoPair('Planned minutes', op.label('planned_minutes')),
          if (op['skill_name'] != null)
            InfoPair('Skill', op.label('skill_name')),
          if (op['operator_name'] != null)
            InfoPair('Operator', op.label('operator_name')),
        ]),
        if (op.label('instructions', '').isNotEmpty)
          InfoSection('Instructions', [Txt(op.label('instructions'))]),
        errorLine,
        const SizedBox(height: 16),
        if (widget.access.operates) ...[
          if (status == 'READY')
            FilledButton(
              onPressed: on(() => run(false)),
              child: const Words('Start'),
            ),
          if (status == 'PAUSED')
            FilledButton(
              onPressed: on(() => run(true)),
              child: const Words('Resume'),
            ),
          if (status == 'IN_PROGRESS' && op['activity'] == 'SETUP')
            FilledButton(
              onPressed: on(() => step('setup-done', 'Setup finished')),
              child: const Words('Setup done'),
            ),
          if (open) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: on(() => quantities(false, op)),
              child: const Words('Report quantity'),
            ),
          ],
          if (status == 'IN_PROGRESS') ...[
            const SizedBox(height: 8),
            OutlinedButton(onPressed: on(pause), child: const Words('Pause')),
          ],
          if (open) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: on(() => quantities(true, op)),
              child: const Words('Finish'),
            ),
          ],
          if (status == 'PENDING')
            const Txt(
              'This starts after the materials are issued and the previous operation is finished.',
            ),
        ],
      ],
    );
  }
}
