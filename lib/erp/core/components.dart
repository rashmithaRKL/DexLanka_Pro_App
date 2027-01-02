import 'dart:convert';

import 'package:flutter/material.dart';

import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../theme/app_theme.dart';
import 'language.dart';
import 'api.dart';

enum Section {
  overview('Home', Icons.dashboard_outlined),
  receipts('Sales', Icons.receipt_long_outlined),
  inventory('Stock', Icons.inventory_2_outlined),
  orders('Orders', Icons.assignment_outlined),
  account('Account', Icons.person_outline);

  const Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

class RetryCard extends StatelessWidget {
  const RetryCard({super.key, required this.message, required this.retry});
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // As the whole page it stays a card at the top; in a list it is one row.
    builder: (context, space) => space.hasBoundedHeight
        ? Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: card(context),
            ),
          )
        : card(context),
  );

  Widget card(BuildContext context) => DexCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Txt(message, color: context.colors.dangerInk),
        TextButton(onPressed: retry, child: const Words('Retry')),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Words(title),
        content: SingleChildScrollView(child: Words(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Words('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Words(action),
          ),
        ],
      ),
    ) ??
    false;

void notifyUser(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Words(text)));
}

class LoadPanel<T> extends StatefulWidget {
  const LoadPanel({super.key, required this.load, required this.render});
  final Future<T> Function() load;
  final Widget Function(T, VoidCallback) render;
  @override
  State<LoadPanel<T>> createState() => _LoadPanelState<T>();
}

class _LoadPanelState<T> extends State<LoadPanel<T>> {
  late Future<T> data = widget.load();
  void reload() {
    if (mounted) {
      setState(() {
        data = widget.load();
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: data,
    builder: (_, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return RetryCard(message: snap.error.toString(), retry: reload);
      }
      return widget.render(snap.requireData, reload);
    },
  );
}

class Picker extends StatelessWidget {
  const Picker(this.label, this.items, this.value, this.change, {super.key});
  final String label;
  final Map<String, String> items;
  final String? value;
  final ValueChanged<String?> change;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: DropdownButtonFormField<String>(
      key: ValueKey(value),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: tr(label),
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final item in items.entries)
          DropdownMenuItem(
            value: item.key,
            child: Words(item.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: change,
    ),
  );
}

String? quantity(String raw, {bool zero = false}) {
  final text = raw.trim();
  if (!RegExp(r'^[0-9]{1,12}(\.[0-9]{1,6})?$').hasMatch(text)) return null;
  if (!zero && !RegExp('[1-9]').hasMatch(text)) return null;
  return text;
}

/// Keep retries of an unchanged command on one key, even after a lost response.
class CommandKeys {
  final _keys = <String, String>{};
  String forBody(String action, Map<String, dynamic> body) =>
      _keys.putIfAbsent(jsonEncode([action, body]), commandKey);
}

/// Sends commands from a screen: one at a time, with a safe key for a retry.
mixin Commands<T extends StatefulWidget> on State<T> {
  var keys = CommandKeys();
  bool posting = false;
  String? error;

  /// Reads the record again after every command.
  void reload();

  /// The changed record, or null when the ERP did not confirm the command.
  Future<Json?> send(
    String action,
    Json body,
    Future<Json> Function(String key) command,
    String? done,
  ) async {
    if (posting) return null;
    setState(() {
      posting = true;
      error = null;
    });
    Json? result;
    try {
      result = await command(keys.forBody(action, body));
      // The same action is valid again later, so it needs a new command.
      keys = CommandKeys();
      if (mounted && done != null) notifyUser(context, done);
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
    return result;
  }

  /// The last failure, or nothing.
  Widget get errorLine => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Semantics(
            liveRegion: true,
            child: Txt(error!, color: context.colors.dangerInk),
          ),
        );
}

class Ask {
  const Ask(
    this.label, {
    this.required = false,
    this.number = false,
    this.initial = '',
    this.max = 400,
    this.options,
    this.moment = false,
    this.past = false,
    this.secret = false,
  });
  final String label, initial;
  final bool required, number;
  final int max;

  /// Values to choose from, with their wording. The answer is the value.
  final Map<String, String>? options;

  /// A date and time in the ERP's time zone, answered as an ISO time.
  final bool moment;

  /// A [moment] that has already happened.
  final bool past;

  /// A PIN or code: digits, hidden while typing.
  final bool secret;
}

/// Asks for a few values. Pops the trimmed answers, or null when cancelled.
Future<List<String>?> askFor(
  BuildContext context,
  String title,
  String text,
  List<Ask> fields,
  String action, {
  String? Function(List<String> answers)? check,
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _AskDialog(title, text, fields, action, check),
);

class _AskDialog extends StatefulWidget {
  const _AskDialog(this.title, this.text, this.fields, this.action, this.check);
  final String title, text, action;
  final List<Ask> fields;
  final String? Function(List<String>)? check;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final inputs = [
    for (final field in widget.fields)
      TextEditingController(text: field.initial),
  ];
  String? problem;

  @override
  void dispose() {
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> pickMoment(int i) async {
    final now = colomboTime();
    final at = DateTime.tryParse(inputs[i].text);
    final start = at == null ? now : colomboTime(at);
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      firstDate: widget.fields[i].past
          ? DateTime(start.year - 1, start.month, start.day)
          : start.isBefore(today)
          ? DateTime(start.year, start.month, start.day)
          : today,
      lastDate: widget.fields[i].past ? today : DateTime(now.year + 2, 12, 31),
      initialDate: DateTime(start.year, start.month, start.day),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: start.hour, minute: start.minute),
    );
    if (time == null || !mounted) return;
    String two(int n) => '$n'.padLeft(2, '0');
    setState(
      () => inputs[i].text =
          '${isoDay(day)}T${two(time.hour)}:${two(time.minute)}:00+05:30',
    );
  }

  Widget input(int i, Ask field) {
    if (field.options != null) {
      return Picker(
        field.label,
        field.options!,
        field.options!.containsKey(inputs[i].text) ? inputs[i].text : null,
        (value) => setState(() => inputs[i].text = value ?? ''),
      );
    }
    if (field.moment) {
      return OutlinedButton.icon(
        onPressed: () => pickMoment(i),
        icon: const Icon(Icons.event_outlined),
        label: Words(
          inputs[i].text.isEmpty
              ? field.label
              : '${field.label}  ·  ${clockText(inputs[i].text)}',
        ),
      );
    }
    return TextField(
      controller: inputs[i],
      maxLength: field.number || field.secret ? null : field.max,
      minLines: 1,
      maxLines: field.number || field.secret ? 1 : 3,
      obscureText: field.secret,
      enableSuggestions: !field.secret,
      keyboardType: field.secret
          ? TextInputType.number
          : field.number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(labelText: tr(field.label)),
    );
  }

  void submit() {
    final answers = [for (final input in inputs) input.text.trim()];
    String? found;
    for (final (i, field) in widget.fields.indexed) {
      if (field.required && answers[i].isEmpty) {
        found = 'Fill in: ${field.label}';
      } else if (field.number &&
          answers[i].isNotEmpty &&
          quantity(answers[i], zero: true) == null) {
        found = 'Enter a valid number: ${field.label}';
      }
      if (found != null) break;
    }
    found ??= widget.check?.call(answers);
    if (found != null) return setState(() => problem = found);
    Navigator.pop(context, answers);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Words(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.text.isNotEmpty) Words(widget.text),
          for (final (i, field) in widget.fields.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: input(i, field),
            ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Txt(problem!, color: context.colors.dangerInk),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Words('Go back'),
      ),
      FilledButton(onPressed: submit, child: Words(widget.action)),
    ],
  );
}

/// Money in the workspace currency, or a dash when the ERP hides or omits it.
String moneyText(Json user, Json row, String field) {
  final amount = num.tryParse(row.label(field));
  if (amount == null || !amount.isFinite) return '—';
  return formatMoney(
    amount,
    currency: user.object('tenant').label('currency'),
    cents: true,
  );
}

/// The ERP's business dates and clock times are Asia/Colombo.
DateTime colomboTime([DateTime? at]) =>
    (at ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));
String isoDay(DateTime day) => day.toIso8601String().split('T').first;
String clockText(String value) {
  final at = DateTime.tryParse(value);
  if (at == null) return '—';
  final local = colomboTime(at).toIso8601String();
  return '${local.substring(0, 10)} ${local.substring(11, 16)}';
}

class InfoPair extends StatelessWidget {
  const InfoPair(this.title, this.value, {super.key, this.strong = false});
  final String title, value;
  final bool strong;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Txt(title, color: strong ? null : context.colors.text2),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Txt(
            value,
            weight: strong ? bold : semi,
            size: strong ? 17 : 14,
            align: TextAlign.end,
          ),
        ),
      ],
    ),
  );
}

class InfoSection extends StatelessWidget {
  const InfoSection(this.title, this.rows, {super.key});
  final String title;
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Txt.eyebrow(title, color: context.colors.text2),
        const SizedBox(height: 10),
        DexCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ],
    ),
  );
}
