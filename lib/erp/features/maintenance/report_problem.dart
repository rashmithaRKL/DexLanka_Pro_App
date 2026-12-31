import 'package:flutter/material.dart';

import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

const downtimeReasons = {
  'BREAKDOWN': 'Breakdown',
  'PLANNED_MAINTENANCE': 'Planned maintenance',
  'CHANGEOVER': 'Changeover',
  'MATERIAL_SHORTAGE': 'No material',
  'NO_OPERATOR': 'No operator',
  'QUALITY_HOLD': 'Quality hold',
  'UTILITIES': 'Power, water or air',
  'OTHER': 'Other',
};

/// Asks for a repair, or records that a machine stopped. Pops true when sent.
class ReportProblemPage extends StatefulWidget {
  const ReportProblemPage(this.api, {super.key, required this.downtime});
  final ErpApi api;
  final bool downtime;
  @override
  State<ReportProblemPage> createState() => _ReportProblemPageState();
}

class _ReportProblemPageState extends State<ReportProblemPage> with Commands {
  final title = TextEditingController();
  final notes = TextEditingController();
  String? machine, reason;
  String priority = 'NORMAL';
  bool stopped = false;

  @override
  void reload() => setState(() {});

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  bool get ready =>
      machine != null &&
      (widget.downtime ? reason != null : title.text.trim().isNotEmpty);

  Future<void> submit() async {
    final body = widget.downtime
        ? {'machineId': machine, 'reason': reason, 'notes': notes.text.trim()}
        : {
            'machineId': machine,
            'title': title.text.trim(),
            'description': notes.text.trim(),
            'priority': priority,
            'breakdown': stopped,
          };
    final result = await send(
      'report',
      body,
      (key) => widget.downtime
          ? widget.api.reportDowntime(body, key)
          : widget.api.requestRepair(body, key),
      widget.downtime ? 'Downtime recorded' : 'Repair requested',
    );
    if (result != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(
        title: Words(widget.downtime ? 'Report downtime' : 'Request a repair'),
      ),
      body: SafeArea(
        child: LoadPanel<Json>(
          load: widget.api.machines,
          render: (data, _) => ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Picker(
                'Machine',
                {
                  for (final row in data.rows('items'))
                    row.label('id'):
                        '${row.label("code")} · ${row.label("name")}',
                },
                machine,
                (value) => setState(() => machine = value),
              ),
              if (widget.downtime) ...[
                Picker(
                  'Reason',
                  downtimeReasons,
                  reason,
                  (value) => setState(() => reason = value),
                ),
                const Txt(
                  'The stop starts now and stays open until you close it.',
                ),
              ] else ...[
                TextField(
                  controller: title,
                  maxLength: 160,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: tr('Problem')),
                ),
                Picker(
                  'Priority',
                  const {
                    'NORMAL': 'Normal',
                    'HIGH': 'High',
                    'URGENT': 'Urgent',
                  },
                  priority,
                  (value) => setState(() => priority = value!),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Words('The machine has stopped'),
                  subtitle: const Words('Also records downtime from now'),
                  value: stopped,
                  onChanged: (value) => setState(() => stopped = value),
                ),
              ],
              TextField(
                controller: notes,
                maxLength: 1000,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: tr('Notes (optional)')),
              ),
              errorLine,
              const SizedBox(height: 8),
              FilledButton(
                onPressed: posting || !ready ? null : submit,
                child: Words(posting ? 'Submitting…' : 'Send'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
