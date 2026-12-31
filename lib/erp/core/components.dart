import 'dart:convert';

import 'package:flutter/material.dart';

import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../theme/app_theme.dart';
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
  Widget build(BuildContext context) => DexCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        Txt(message, color: context.colors.dangerInk),
        TextButton(onPressed: retry, child: const Text('Retry')),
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
        title: Text(title),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void notifyUser(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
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
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final item in items.entries)
          DropdownMenuItem(
            value: item.key,
            child: Text(item.value, overflow: TextOverflow.ellipsis),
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
        Flexible(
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
