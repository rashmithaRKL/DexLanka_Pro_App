import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../utils/format.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Finance, stock, factory and staff documents waiting for a second person.
/// Purchase orders keep their own review screen under Orders.
class ApprovalsPage extends StatelessWidget {
  const ApprovalsPage(this.api, this.access, {super.key});
  final ErpApi api;
  final Access access;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Approvals')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Txt(
            access.user.object('company').label('name'),
            color: context.colors.text2,
          ),
          for (final kind in ApprovalKind.values.where(access.canDecide))
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: _ApprovalGroup(api, access, kind),
            ),
        ],
      ),
    ),
  );
}

class _ApprovalGroup extends StatefulWidget {
  const _ApprovalGroup(this.api, this.access, this.kind);
  final ErpApi api;
  final Access access;
  final ApprovalKind kind;
  @override
  State<_ApprovalGroup> createState() => _ApprovalGroupState();
}

class _ApprovalGroupState extends State<_ApprovalGroup> {
  ApprovalKind get kind => widget.kind;
  var keys = CommandKeys();
  String? posting, error;
  late Future<(Json, List<Json>)> data = read();

  Future<(Json, List<Json>)> read() async {
    final page = await widget.api.pending(kind);
    page.rows('items');
    final policies =
        kind.document == null || widget.access.user['role'] == 'ADMIN'
        ? <Json>[]
        : (await widget.api.policies()).rows('items');
    return (page, policies);
  }

  void reload() => setState(() {
    data = read();
  });

  Future<void> decide(Json row, {required bool approve}) async {
    if (posting != null) return;
    final id = row['id'];
    if (id is! String) return;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _DecisionDialog(
        kind: kind,
        approve: approve,
        summary: '${title(row)}\n${lines(row).join("\n")}',
      ),
    );
    if (note == null || !mounted) return;
    setState(() {
      posting = id;
      error = null;
    });
    try {
      await widget.api.decide(
        kind,
        id,
        approve: approve,
        note: note,
        key: keys.forBody('$id/$approve', {'note': note}),
      );
      // A document that is returned and submitted again needs a new command.
      keys = CommandKeys();
      if (mounted) {
        notifyUser(
          context,
          '${title(row)}: ${approve ? "approved" : kind.declined}',
        );
      }
    } on ErpError catch (e) {
      error = e.status == null || e.status! >= 500
          ? 'The decision could not be confirmed. Check the list before retrying.'
          : e.message;
    } finally {
      if (mounted) {
        posting = null;
        reload();
      }
    }
  }

  Future<void> cancel(Json row) async {
    final id = row['id'];
    if (posting != null || id is! String) return;
    if (!await confirm(
          context,
          'Cancel ${title(row)}?',
          'This closes the ${kind.singular} for good. A new one is needed to continue.',
          'Cancel it',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      posting = id;
      error = null;
    });
    try {
      await widget.api.cancelDocument(
        kind,
        id,
        keys.forBody('$id/cancel', const {}),
      );
      keys = CommandKeys();
      if (mounted) notifyUser(context, '${title(row)}: cancelled');
    } on ErpError catch (e) {
      error = e.status == null || e.status! >= 500
          ? 'The decision could not be confirmed. Check the list before retrying.'
          : e.message;
    } finally {
      if (mounted) {
        posting = null;
        reload();
      }
    }
  }

  String money(Json row) => formatMoney(
    row.number('amount'),
    currency: widget.access.user.object('tenant').label('currency'),
    cents: true,
  );

  String hours(Json row, String field) =>
      '${(row.number(field) / 60).toStringAsFixed(1)} h';

  String title(Json row) => switch (kind) {
    ApprovalKind.payment => row.label('supplier'),
    ApprovalKind.supplierWriteOff => row.label('supplier'),
    ApprovalKind.customerWriteOff => row.label('customer'),
    ApprovalKind.journal ||
    ApprovalKind.adjustment ||
    ApprovalKind.production => row.label('number'),
    ApprovalKind.leave || ApprovalKind.timesheet => row.label('name'),
  };

  List<String> lines(Json row) => switch (kind) {
    ApprovalKind.payment => [
      money(row),
      '${row.label("number")}  ·  ${row.label("method")}  ·  ${row.label("payment_date")}',
      if (row.label('reference', '').isNotEmpty) row.label('reference'),
    ],
    ApprovalKind.supplierWriteOff || ApprovalKind.customerWriteOff => [
      money(row),
      '${row.label("number")}  ·  ${row.label("write_off_date")}',
      row.label('reason'),
    ],
    ApprovalKind.journal => [
      moneyText(widget.access.user, row, 'total_debit'),
      row.label('narration'),
      '${row.label("posting_date")}  ·  ${row.label("line_count")} lines  ·  ${row.label("submitted_by_name")}',
    ],
    ApprovalKind.adjustment => [
      '${moneyText(widget.access.user, row, "net_value")} stock value',
      '${row.label("reason").replaceAll("_", " ")}  ·  ${row.label("line_count")} lines  ·  ${row.label("submitted_by_name")}',
      if (row.label('notes', '').isNotEmpty) row.label('notes'),
    ],
    ApprovalKind.production => [
      '${row.label("quantity")} ${row.label("uom", "")}  ·  ${row.label("product")}',
      'Due ${row.label("due_date")}  ·  ${row.label("priority")}  ·  ${row.label("machine")}',
      if (row['estimated_cost'] != null)
        'Estimated cost ${moneyText(widget.access.user, row, "estimated_cost")}',
    ],
    ApprovalKind.leave => [
      '${row.label("type_name")}  ·  ${row.label("days")} days',
      '${row.label("start_date")} to ${row.label("end_date")}',
      if (row.label('reason', '').isNotEmpty) row.label('reason'),
    ],
    ApprovalKind.timesheet => [
      'Week of ${row.label("week_start")}',
      '${hours(row, "attended_minutes")} attended  ·  ${hours(row, "overtime_minutes")} overtime',
      row.label('department'),
    ],
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: Txt(kind.title, size: 18, weight: semi)),
          IconButton(
            tooltip: tr('Refresh ${kind.title.toLowerCase()}'),
            onPressed: posting == null ? reload : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Txt(error!, color: context.colors.dangerInk),
        ),
      FutureBuilder(
        future: data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snap.hasError) {
            return RetryCard(message: '${snap.error}', retry: reload);
          }
          final (page, policies) = snap.requireData;
          final rows = page.rows('items');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (rows.isEmpty)
                Txt('Nothing waiting.', color: context.colors.text2),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: card(row, policies),
                ),
              if (page.label('next', '').isNotEmpty ||
                  rows.length >= ErpApi.pendingLimit)
                Txt(
                  'Showing the first ${rows.length}. Decide these to see the rest.',
                  color: context.colors.text2,
                ),
            ],
          );
        },
      ),
    ],
  );

  Widget card(Json row, List<Json> policies) {
    try {
      final [first, ...rest] = lines(row);
      return DexCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt(title(row), size: 16, weight: semi),
            const SizedBox(height: 6),
            Txt(first, weight: bold),
            for (final line in rest)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Txt(line, size: 13, color: context.colors.text2),
              ),
            const SizedBox(height: 10),
            if (!widget.access.mayDecide(kind, row, policies))
              const Txt('A different authorized person must decide this.')
            else
              Row(
                children: [
                  if (kind.decline != null) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: posting == null
                            ? () => decide(row, approve: false)
                            : null,
                        child: Words(kind.decline!),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: posting == null
                          ? () => decide(row, approve: true)
                          : null,
                      child: Words(
                        posting == row['id'] ? 'Submitting…' : 'Approve',
                      ),
                    ),
                  ),
                ],
              ),
            if (kind.cancel != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: posting == null ? () => cancel(row) : null,
                  child: Words('Cancel this ${kind.singular}'),
                ),
              ),
          ],
        ),
      );
    } on ErpError catch (e) {
      return RetryCard(message: e.message, retry: reload);
    }
  }
}

/// Pops the note to send, or null when the user goes back.
class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.kind,
    required this.approve,
    required this.summary,
  });
  final ApprovalKind kind;
  final bool approve;
  final String summary;
  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final reason = TextEditingController();

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.approve ? 'Approve' : widget.kind.decline!;
    final ready = widget.approve || reason.text.trim().length >= 5;
    return AlertDialog(
      title: Words('$action ${widget.kind.singular}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Words(widget.summary),
            if (widget.approve && widget.kind.document != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Words(widget.kind.effect),
              ),
            if (!widget.approve)
              TextField(
                controller: reason,
                autofocus: true,
                maxLength: 400,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr('Reason'),
                  helperText: tr('At least 5 characters'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Words('Go back'),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.pop(context, reason.text.trim())
              : null,
          child: Words(action),
        ),
      ],
    );
  }
}

/// Home shortcut. Counts what each permitted list returns and says so when one fails.
class ApprovalsCard extends StatefulWidget {
  const ApprovalsCard(this.api, this.access, {super.key});
  final ErpApi api;
  final Access access;
  @override
  State<ApprovalsCard> createState() => _ApprovalsCardState();
}

class _ApprovalsCardState extends State<ApprovalsCard> {
  late Future<String> summary = count();

  Future<String> count() async {
    var failed = false, more = false;
    final counts = await Future.wait([
      for (final kind in ApprovalKind.values.where(widget.access.canDecide))
        widget.api
            .pending(kind)
            .then((page) {
              final found = page.rows('items').length;
              more |=
                  page.label('next', '').isNotEmpty ||
                  found >= ErpApi.pendingLimit;
              return found;
            })
            .onError<ErpError>((_, _) {
              failed = true;
              return 0;
            }),
    ]);
    final total = counts.fold(0, (a, b) => a + b);
    if (failed) return '$total found. Some lists could not be loaded.';
    if (total == 0) return 'Nothing waiting';
    return '$total${more ? "+" : ""} waiting for a decision';
  }

  @override
  Widget build(BuildContext context) => DexCard(
    child: ListTile(
      leading: const IconTile(Icons.fact_check_outlined, tone: Tone.warn),
      title: const Txt('Approvals', weight: semi),
      subtitle: FutureBuilder(
        future: summary,
        builder: (_, snap) => Txt(snap.data ?? 'Checking…'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ApprovalsPage(widget.api, widget.access),
          ),
        );
        if (mounted) {
          setState(() {
            summary = count();
          });
        }
      },
    ),
  );
}
