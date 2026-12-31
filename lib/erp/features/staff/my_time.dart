import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';

String hoursText(Object? minutes) {
  final value = num.tryParse('$minutes');
  if (value == null) return '—';
  return '${value ~/ 60} h ${(value % 60).round()} min';
}

/// The signed-in employee's own clock, timesheet and leave. The ERP stamps the time.
class MyTimePage extends StatefulWidget {
  const MyTimePage(this.api, {super.key});
  final ErpApi api;
  @override
  State<MyTimePage> createState() => _MyTimePageState();
}

class _MyTimePageState extends State<MyTimePage> {
  var keys = CommandKeys();
  bool posting = false;
  String? error;
  late DateTime week = monday();
  late Future<(Json, Json?)> data = read();

  static DateTime monday() {
    final now = colomboTime();
    return DateTime.utc(now.year, now.month, now.day - now.weekday + 1);
  }

  Future<(Json, Json?)> read() async {
    final me = await widget.api.myWork();
    if (me['employee'] is! Json) return (me, null);
    final sheet = await widget.api.timesheet(
      me.object('employee')['id'],
      isoDay(week),
    );
    sheet.object('totals');
    sheet.rows('days');
    return (me, sheet);
  }

  void reload() => setState(() {
    data = read();
  });

  void showWeek(int days) {
    week = week.add(Duration(days: days));
    reload();
  }

  Future<void> send(
    String action,
    Json body,
    Future<Json> Function(String key) command,
    String done,
  ) async {
    if (posting) return;
    setState(() {
      posting = true;
      error = null;
    });
    try {
      final result = await command(keys.forBody(action, body));
      if (result['id'] is! String) throw invalidReply;
      // The same action is valid again later, so it needs a new command.
      keys = CommandKeys();
      if (mounted) notifyUser(context, done);
    } on ErpError catch (e) {
      error = e.status == null || e.status! >= 500
          ? 'This could not be confirmed. Check the latest status before retrying.'
          : e.message;
    } finally {
      if (mounted) {
        posting = false;
        reload();
      }
    }
  }

  Future<void> clockIn() async {
    if (!await confirm(
      context,
      'Clock in?',
      'Your start time is recorded as now.',
      'Clock in',
    )) {
      return;
    }
    await send('clock-in', {}, widget.api.clockIn, 'Clocked in');
  }

  Future<void> clockOut(Json entry) async {
    final id = entry['id'];
    if (id is! String) return;
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _ClockOutDialog(clockText(entry.label('clock_in'))),
    );
    if (minutes == null || !mounted) return;
    await send(
      'clock-out/$id',
      {'breakMinutes': minutes},
      (key) => widget.api.clockOut(id, minutes, key),
      'Clocked out',
    );
  }

  Future<void> submitWeek(String employee) async {
    final day = isoDay(week);
    if (!await confirm(
      context,
      'Submit this week?',
      'Your supervisor will review the week of $day.',
      'Submit',
    )) {
      return;
    }
    await send(
      'submit/$day',
      {},
      (key) => widget.api.submitTimesheet(employee, day, key),
      'Timesheet submitted',
    );
  }

  Future<void> cancelLeave(Json request) async {
    final id = request['id'];
    if (id is! String) return;
    if (!await confirm(
      context,
      'Cancel this leave?',
      '${request.label("type_name")}, ${request.label("start_date")} to ${request.label("end_date")}',
      'Cancel leave',
    )) {
      return;
    }
    await send(
      'cancel/$id',
      {},
      (key) => widget.api.cancelLeave(id, key),
      'Leave cancelled',
    );
  }

  Future<void> requestLeave(List<Json> balances) async {
    final body = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => LeaveForm(balances)),
    );
    if (body == null || !mounted) return;
    await send(
      'leave',
      body,
      (key) => widget.api.requestLeave(body, key),
      'Leave requested',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('My time and leave'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: posting ? null : reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: data,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return RetryCard(message: '${snap.error}', retry: reload);
          }
          final (me, sheet) = snap.requireData;
          if (sheet == null) {
            return const Padding(
              padding: EdgeInsets.all(18),
              child: Txt(
                'Your account is not linked to an employee record. Ask HR to link it on the web.',
              ),
            );
          }
          try {
            return details(me, sheet);
          } on ErpError catch (e) {
            return RetryCard(message: e.message, retry: reload);
          }
        },
      ),
    ),
  );

  Widget details(Json me, Json sheet) {
    final c = context.colors;
    final employee = me.object('employee');
    final entry = me['open_entry'] is Json ? me.object('open_entry') : null;
    final totals = sheet.object('totals');
    final saved = sheet['timesheet'] is Json ? sheet.object('timesheet') : null;
    final status = saved?.label('status');
    final balances = employee['balances'] == null
        ? <Json>[]
        : employee.rows('balances');
    final requests = me['requests'] == null ? <Json>[] : me.rows('requests');
    final worked = totals.number('attended_minutes') > 0;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Txt(employee.label('name'), size: 22, weight: bold),
        const SizedBox(height: 4),
        Txt(
          '${employee.label("position")}  ·  ${employee.label("department")}',
          color: c.text2,
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Txt(error!, color: c.dangerInk),
          ),
        InfoSection('Clock', [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Txt(
              entry == null
                  ? 'You are clocked out.'
                  : 'Clocked in since ${clockText(entry.label("clock_in"))}',
              weight: semi,
            ),
          ),
          FilledButton(
            onPressed: posting
                ? null
                : entry == null
                ? clockIn
                : () => clockOut(entry),
            child: Text(
              posting
                  ? 'Submitting…'
                  : entry == null
                  ? 'Clock in'
                  : 'Clock out',
            ),
          ),
        ]),
        InfoSection('Timesheet', [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                onPressed: posting ? null : () => showWeek(-7),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Txt(
                  'Week of ${isoDay(week)}',
                  weight: semi,
                  align: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: 'Next week',
                onPressed: posting || !week.isBefore(monday())
                    ? null
                    : () => showWeek(7),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          for (final day in sheet.rows('days'))
            if (day.number('attended_minutes') > 0)
              InfoPair(day.label('date'), hoursText(day['attended_minutes'])),
          InfoPair('Worked', hoursText(totals['attended_minutes'])),
          InfoPair('Overtime', hoursText(totals['overtime_minutes'])),
          if (status != null) InfoPair('Status', status),
          if (saved != null && saved.label('decision_note', '').isNotEmpty)
            InfoPair('Supervisor', saved.label('decision_note')),
          if (status == null || status == 'RETURNED')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: posting || totals['open'] == true || !worked
                    ? null
                    : () => submitWeek(employee['id']),
                child: Text(
                  totals['open'] == true
                      ? 'Clock out before submitting'
                      : worked
                      ? 'Submit for approval'
                      : 'No time recorded this week',
                ),
              ),
            ),
        ]),
        InfoSection('Leave', [
          for (final balance in balances)
            InfoPair(
              balance.label('name'),
              '${balance.label("remaining")} of ${balance.label("allowance")} days left',
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              onPressed: posting || balances.isEmpty
                  ? null
                  : () => requestLeave(balances),
              child: const Text('Request leave'),
            ),
          ),
        ]),
        if (requests.isNotEmpty)
          InfoSection('Leave requests', [
            for (final request in requests)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Txt(
                  '${request.label("type_name")}, ${request.label("days")} days',
                  weight: medium,
                ),
                subtitle: Txt(
                  '${request.label("start_date")} to ${request.label("end_date")}\n${request.label("status")}',
                  size: 13,
                  color: c.text2,
                ),
                trailing:
                    const ['PENDING', 'APPROVED'].contains(request['status'])
                    ? TextButton(
                        onPressed: posting ? null : () => cancelLeave(request),
                        child: const Text('Cancel'),
                      )
                    : null,
              ),
          ]),
      ],
    );
  }
}

class _ClockOutDialog extends StatefulWidget {
  const _ClockOutDialog(this.since);
  final String since;
  @override
  State<_ClockOutDialog> createState() => _ClockOutDialogState();
}

class _ClockOutDialogState extends State<_ClockOutDialog> {
  String minutes = '0';
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Clock out?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Clocked in since ${widget.since}. Your end time is now.'),
        const SizedBox(height: 8),
        Picker(
          'Break taken',
          const {
            '0': 'No break',
            '15': '15 minutes',
            '30': '30 minutes',
            '45': '45 minutes',
            '60': '1 hour',
            '90': '1 hour 30 minutes',
          },
          minutes,
          (value) => setState(() => minutes = value ?? '0'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Go back'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, int.parse(minutes)),
        child: const Text('Clock out'),
      ),
    ],
  );
}

/// Pops the request to send. The ERP counts the leave days and checks the balance.
class LeaveForm extends StatefulWidget {
  const LeaveForm(this.balances, {super.key});
  final List<Json> balances;
  @override
  State<LeaveForm> createState() => _LeaveFormState();
}

class _LeaveFormState extends State<LeaveForm> {
  final reason = TextEditingController();
  String? type;
  DateTimeRange? dates;
  bool startHalf = false, endHalf = false;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final today = DateUtils.dateOnly(colomboTime());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 1, 12, 31),
      initialDateRange: dates,
    );
    if (picked != null && mounted) setState(() => dates = picked);
  }

  @override
  Widget build(BuildContext context) {
    final range = dates;
    final splitYear = range != null && range.start.year != range.end.year;
    return Scaffold(
      appBar: AppBar(title: const Text('Request leave')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Picker(
              'Leave type',
              {
                for (final row in widget.balances)
                  row.label(
                    'leave_type_id',
                  ): '${row.label("name")} (${row.label("remaining")} days left)',
              },
              type,
              (value) => setState(() => type = value),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: pick,
              icon: const Icon(Icons.date_range),
              label: Text(
                range == null
                    ? 'Choose dates'
                    : '${isoDay(range.start)} to ${isoDay(range.end)}',
              ),
            ),
            if (splitYear)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Txt(
                  'Send one request for each year.',
                  color: context.colors.dangerInk,
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('First day starts at midday'),
              value: startHalf,
              onChanged: (value) => setState(() => startHalf = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Last day ends at midday'),
              value: endHalf,
              onChanged: (value) => setState(() => endHalf = value),
            ),
            TextField(
              controller: reason,
              maxLength: 400,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: type == null || range == null || splitYear
                  ? null
                  : () => Navigator.pop(context, <String, dynamic>{
                      'leaveTypeId': type,
                      'startDate': isoDay(range.start),
                      'endDate': isoDay(range.end),
                      'startHalf': startHalf,
                      'endHalf': endHalf,
                      'reason': reason.text.trim(),
                    }),
              child: const Text('Send request'),
            ),
          ],
        ),
      ),
    );
  }
}
