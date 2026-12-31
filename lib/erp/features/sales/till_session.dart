import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Till report of one shift. A manager accepts or recounts a cash difference here;
/// opening, cash movements and closing stay on the till.
class TillSessionPage extends StatefulWidget {
  const TillSessionPage(this.api, this.user, this.id, {super.key});
  final ErpApi api;
  final Json user;
  final String id;
  @override
  State<TillSessionPage> createState() => _TillSessionPageState();
}

class _TillSessionPageState extends State<TillSessionPage> {
  var keys = CommandKeys();
  bool posting = false;
  String? error;

  Future<Json> read() async {
    final data = await widget.api.detail(BusinessView.sessions, widget.id);
    if (data.object('session')['id'] != widget.id) throw invalidReply;
    data.object('sales');
    data.object('cash');
    data.rows('methods');
    return data;
  }

  String money(Json row, String field) => moneyText(widget.user, row, field);

  Future<void> review(Json session, VoidCallback reload) async {
    final body = await showDialog<Json>(
      context: context,
      builder: (_) => _ReviewDialog(
        '${session.label("number")} · ${session.label("cashier")}\n'
        'Expected ${money(session, "expected_cash")}\n'
        'Counted ${money(session, "counted_cash")}\n'
        'Difference ${money(session, "variance")}',
      ),
    );
    if (body == null || !mounted) return;
    setState(() {
      posting = true;
      error = null;
    });
    try {
      await widget.api.reviewSession(
        widget.id,
        body,
        keys.forBody('review', body),
      );
      keys = CommandKeys();
      if (mounted) notifyUser(context, 'Shift reviewed and closed');
    } on ErpError catch (e) {
      error = e.status == null || e.status! >= 500
          ? 'The review could not be confirmed. Check the shift before retrying.'
          : e.message;
    } finally {
      if (mounted) {
        setState(() => posting = false);
        reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Till session')),
    body: SafeArea(
      child: LoadPanel<Json>(load: read, render: details),
    ),
  );

  Widget details(Json data, VoidCallback reload) {
    final session = data.object('session');
    final sales = data.object('sales');
    final cash = data.object('cash');
    final c = context.colors;
    final status = session.label('status');
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Expanded(
              child: Txt(session.label('number'), size: 22, weight: bold),
            ),
            const SizedBox(width: 10),
            StatusBadge(
              status,
              tone: status == 'REVIEW' ? Tone.warn : Tone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Txt(
          '${session.label("business_date")}  ·  ${session.label("cashier")}',
          color: c.text2,
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Txt(error!, color: c.dangerInk),
          ),
        if (data['stale'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Txt(
              'This shift was left open after its business day.',
              color: c.warnInk,
            ),
          ),
        InfoSection('Cash', [
          InfoPair('Opening float', money(session, 'opening_float')),
          InfoPair('Cash in', money(cash, 'cash_in')),
          InfoPair('Cash out', money(cash, 'cash_out')),
          if (session['expected_cash'] != null)
            InfoPair('Expected', money(session, 'expected_cash')),
          if (session['counted_cash'] != null)
            InfoPair('Counted', money(session, 'counted_cash')),
          if (session['variance'] != null)
            InfoPair('Difference', money(session, 'variance'), strong: true),
        ]),
        InfoSection('Sales', [
          InfoPair('Receipts', sales.label('completed')),
          InfoPair('Voided', sales.label('voided')),
          InfoPair('Discounts', money(sales, 'discount_total')),
          InfoPair('Tax', money(sales, 'tax_amount')),
          InfoPair('Total', money(sales, 'total_amount'), strong: true),
        ]),
        InfoSection('Payment methods', [
          for (final method in data.rows('methods'))
            InfoPair(method.label('name'), money(method, 'net')),
        ]),
        if (session.label('close_note', '').isNotEmpty ||
            session.label('review_note', '').isNotEmpty)
          InfoSection('Notes', [
            if (session.label('close_note', '').isNotEmpty)
              InfoPair('Cashier', session.label('close_note')),
            if (session.label('review_note', '').isNotEmpty)
              InfoPair(
                session.label('reviewed_by_name'),
                session.label('review_note'),
              ),
          ]),
        if (data['can_review'] == true) ...[
          const SizedBox(height: 20),
          FilledButton(
            onPressed: posting ? null : () => review(session, reload),
            child: Words(posting ? 'Submitting…' : 'Review cash difference'),
          ),
        ] else if (status == 'REVIEW')
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Txt('Another manager must review this shift.'),
          ),
      ],
    );
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog(this.summary);
  final String summary;
  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  final note = TextEditingController(), recount = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    recount.dispose();
    super.dispose();
  }

  bool get validCount =>
      recount.text.trim().isEmpty ||
      RegExp(r'^[0-9]{1,12}(\.[0-9]{1,2})?$').hasMatch(recount.text.trim());

  @override
  Widget build(BuildContext context) {
    final ready = note.text.trim().length >= 3 && validCount;
    return AlertDialog(
      title: const Words('Close this shift?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Words(widget.summary),
            const SizedBox(height: 12),
            const Words('Closing posts any cash difference to the ledger.'),
            TextField(
              controller: recount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Recounted cash (optional)'),
                helperText: tr('Leave empty to accept the cashier\'s count'),
                errorText: validCount ? null : 'Enter an amount like 1250.50',
              ),
            ),
            TextField(
              controller: note,
              maxLength: 400,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Review note')),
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
              ? () => Navigator.pop(context, <String, dynamic>{
                  'note': note.text.trim(),
                  if (recount.text.trim().isNotEmpty)
                    'recountedCash': recount.text.trim(),
                })
              : null,
          child: const Words('Close shift'),
        ),
      ],
    );
  }
}
