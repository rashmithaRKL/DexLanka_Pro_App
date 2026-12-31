import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Creates a preventive maintenance plan, or changes the plan [id]. Pops true when saved.
class PlanPage extends StatefulWidget {
  const PlanPage(this.api, {super.key, this.id});
  final ErpApi api;
  final String? id;
  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> with Commands {
  final title = TextEditingController();
  final description = TextEditingController();
  final tasks = TextEditingController();
  final days = TextEditingController();
  final runHours = TextEditingController();
  final hours = TextEditingController(text: '2');
  String? machine;
  String priority = 'NORMAL';
  DateTime? due;
  bool active = true;

  /// The machines to choose from, or the plan being changed.
  Future<Json> read() async {
    final id = widget.id;
    if (id == null) return widget.api.machines();
    final plan = (await widget.api.plan(id)).object('plan');
    if (plan['id'] != id || plan['checklist'] is! List) throw invalidReply;
    title.text = plan.label('title');
    description.text = plan.label('description', '');
    tasks.text = (plan['checklist'] as List).join('\n');
    days.text = plan.label('interval_days');
    runHours.text = plan.label('interval_hours', '');
    hours.text = plan.label('estimated_hours', '');
    priority = plan.label('priority');
    due = DateTime.tryParse(plan.label('next_due_date'));
    active = plan['active'] == true;
    return plan;
  }

  @override
  void reload() => setState(() {});

  @override
  void dispose() {
    for (final field in [title, description, tasks, days, runHours, hours]) {
      field.dispose();
    }
    super.dispose();
  }

  List<String> get checklist => [
    for (final line in tasks.text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  String? get problem {
    final interval = int.tryParse(days.text.trim());
    if (widget.id == null && machine == null) return 'Choose a machine.';
    if (title.text.trim().isEmpty) return 'Give the plan a title.';
    if (interval == null || interval < 1 || interval > 3650) {
      return 'Enter the days between services, 1 to 3650.';
    }
    if ([runHours, hours].any(
      (field) =>
          field.text.trim().isNotEmpty && quantity(field.text.trim()) == null,
    )) {
      return 'Enter hours above zero, or leave them empty.';
    }
    if (due == null) return 'Choose the next due date.';
    if (checklist.length > 40 || checklist.any((task) => task.length > 200)) {
      return 'Use up to 40 checklist lines of 200 characters.';
    }
    return null;
  }

  Future<void> pickDue() async {
    final today = DateUtils.dateOnly(colomboTime());
    final start = due ?? today;
    final picked = await showDatePicker(
      context: context,
      firstDate: start.isBefore(today) ? start : today,
      lastDate: DateTime(today.year + 10, 12, 31),
      initialDate: start,
    );
    if (picked != null && mounted) setState(() => due = picked);
  }

  Future<void> save() async {
    final found = problem;
    if (found != null) return setState(() => error = found);
    final body = {
      if (widget.id == null) 'machineId': machine,
      'title': title.text.trim(),
      'description': description.text.trim(),
      'checklist': checklist,
      'intervalDays': int.parse(days.text.trim()),
      if (runHours.text.trim().isNotEmpty)
        'intervalHours': num.parse(runHours.text.trim()),
      if (hours.text.trim().isNotEmpty)
        'estimatedHours': num.parse(hours.text.trim()),
      'nextDueDate': isoDay(due!),
      'priority': priority,
      if (widget.id != null) 'active': active,
    };
    final result = await send(
      'plan',
      body,
      (key) => widget.api.savePlan(widget.id, body, key),
      'Plan saved',
    );
    if (result != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(
        title: Words(
          widget.id == null ? 'New maintenance plan' : 'Change plan',
        ),
      ),
      body: SafeArea(
        child: LoadPanel<Json>(load: read, render: (data, _) => form(data)),
      ),
    ),
  );

  Widget form(Json data) {
    Widget text(
      String label,
      TextEditingController field, {
      int? max,
      int lines = 1,
      bool number = false,
      String? help,
    }) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: field,
        enabled: !posting,
        maxLength: max,
        minLines: lines,
        maxLines: lines == 1 ? 1 : 12,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : null,
        decoration: InputDecoration(
          labelText: tr(label),
          helperText: help == null ? null : tr(help),
          helperMaxLines: 3,
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        if (widget.id == null)
          Picker(
            'Machine',
            {
              for (final row in data.rows('items'))
                row.label('id'): '${row.label("code")} · ${row.label("name")}',
            },
            machine,
            (value) => setState(() => machine = value),
          )
        else ...[
          Txt(data.label('number'), size: 20, weight: bold),
          Txt(
            '${data.label("machine")} ${data.label("machine_name", "")}',
            color: context.colors.text2,
          ),
        ],
        text('Title', title, max: 160),
        text('Description', description, max: 2000, lines: 2),
        text('Checklist', tasks, lines: 4, help: 'One task on each line.'),
        text('Days between services', days, number: true),
        text(
          'Run hours between services (optional)',
          runHours,
          number: true,
          help: 'Meter readings bring the service forward when it is reached.',
        ),
        text('Estimated hours', hours, number: true),
        const SizedBox(height: 12),
        Picker(
          'Priority',
          const {'NORMAL': 'Normal', 'HIGH': 'High', 'URGENT': 'Urgent'},
          priority,
          (value) => setState(() => priority = value!),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: posting ? null : pickDue,
          icon: const Icon(Icons.event_outlined),
          label: Words(
            due == null ? 'Next due date' : 'Next due  ·  ${isoDay(due!)}',
          ),
        ),
        if (widget.id != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Words('Active'),
            subtitle: const Words('An inactive plan creates no work'),
            value: active,
            onChanged: posting
                ? null
                : (value) => setState(() => active = value),
          ),
        errorLine,
        const SizedBox(height: 16),
        FilledButton(
          onPressed: posting ? null : save,
          child: Words(posting ? 'Submitting…' : 'Save plan'),
        ),
      ],
    );
  }
}
