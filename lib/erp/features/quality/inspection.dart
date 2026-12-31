import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

/// Records the quality decision on one lot, with the readings its plan asks for.
class InspectionPage extends StatefulWidget {
  const InspectionPage(this.api, this.id, {super.key});
  final ErpApi api;
  final String id;
  @override
  State<InspectionPage> createState() => _InspectionPageState();
}

class _InspectionPageState extends State<InspectionPage> with Commands {
  final notes = TextEditingController();
  final inputs = <String, List<TextEditingController>>{};
  final remarks = <String, TextEditingController>{};
  late Future<Json> plan = read();

  Future<Json> read() async {
    final data = await widget.api.inspection(widget.id);
    if (data.object('inspection')['id'] != widget.id) throw invalidReply;
    for (final item in data.rows('characteristics')) {
      final id = item['id'];
      final sample = item.number('sample_size').toInt();
      if (id is! String || sample < 1) throw invalidReply;
      // A failed command reads the plan again and must keep what was typed.
      remarks.putIfAbsent(id, TextEditingController.new);
      inputs.putIfAbsent(
        id,
        () => List.generate(
          item['kind'] == 'VARIABLE' ? sample : 1,
          (_) => TextEditingController(),
        ),
      );
    }
    return data;
  }

  @override
  void reload() => setState(() {
    plan = read();
  });

  @override
  void dispose() {
    notes.dispose();
    for (final input in [
      ...remarks.values,
      ...inputs.values.expand((e) => e),
    ]) {
      input.dispose();
    }
    super.dispose();
  }

  /// Readings may be negative, unlike stock quantities.
  num? reading(String text) =>
      RegExp(r'^-?[0-9]{1,14}(\.[0-9]{1,6})?$').hasMatch(text.trim())
      ? num.parse(text.trim())
      : null;

  bool outside(Json item) {
    final values = [
      for (final input in inputs[item['id']]!) reading(input.text),
    ];
    if (item['kind'] != 'VARIABLE') return (values.first ?? 0) > 0;
    final low = num.tryParse('${item["lower_limit"]}');
    final high = num.tryParse('${item["upper_limit"]}');
    return values.any(
      (v) =>
          v != null && ((low != null && v < low) || (high != null && v > high)),
    );
  }

  /// One entry per characteristic, or null while a reading is missing.
  List<Json>? measurements(List<Json> items) {
    final out = <Json>[];
    for (final item in items) {
      final values = [
        for (final input in inputs[item['id']]!) reading(input.text),
      ];
      if (values.contains(null)) return null;
      final variable = item['kind'] == 'VARIABLE';
      final sample = item.number('sample_size');
      if (!variable &&
          (values.first is! int ||
              values.first! < 0 ||
              values.first! > sample)) {
        return null;
      }
      final note = remarks[item['id']]!.text.trim();
      out.add({
        'characteristicId': item['id'],
        if (variable) 'values': values else 'nonconforming': values.first,
        if (note.isNotEmpty) 'note': note,
      });
    }
    return out;
  }

  Future<void> decide(List<Json> items, bool pass) async {
    final readings = measurements(items);
    final text = notes.text.trim();
    if (readings == null || text.isEmpty) {
      return setState(
        () => error = readings == null
            ? 'Enter every reading of the plan.'
            : 'Add a note about this decision.',
      );
    }
    if (!await confirm(
      context,
      pass ? 'Pass this lot?' : 'Fail this lot?',
      pass
          ? 'The stock is released for use.'
          : 'The stock is rejected and a quality problem is opened. A lot received from a supplier is returned to the supplier.',
      pass ? 'Pass' : 'Fail',
    )) {
      return;
    }
    final result = await send(
      'inspect',
      {
        'result': pass ? 'PASSED' : 'FAILED',
        'notes': text,
        if (readings.isNotEmpty) 'measurements': readings,
      },
      (key) => widget.api.inspect(widget.id, {
        'result': pass ? 'PASSED' : 'FAILED',
        'notes': text,
        if (readings.isNotEmpty) 'measurements': readings,
      }, key),
      null,
    );
    if (result == null || !mounted) return;
    // A critical reading outside its limits fails the lot whatever was chosen.
    notifyUser(
      context,
      result['status'] == 'PASSED'
          ? 'Lot passed'
          : result['ncrNumber'] == null
          ? 'Lot failed'
          : 'Lot failed. ${result.label("ncrNumber")} was opened',
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !posting,
    child: Scaffold(
      appBar: AppBar(title: const Words('Inspection')),
      body: SafeArea(
        child: FutureBuilder<Json>(
          future: plan,
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return RetryCard(message: '${snap.error}', retry: reload);
            }
            final data = snap.requireData;
            return form(
              data.object('inspection'),
              data.rows('characteristics'),
            );
          },
        ),
      ),
    ),
  );

  Widget form(Json lot, List<Json> items) {
    final waiting = lot['status'] == 'PENDING';
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Txt(lot.label('item'), size: 22, weight: bold),
        const SizedBox(height: 6),
        Txt(
          '${lot.label("lot")}  ·  ${lot.label("type")}  ·  ${lot.label("status")}',
          color: context.colors.text2,
        ),
        if (waiting)
          for (final item in items) characteristic(item),
        if (waiting) ...[
          const SizedBox(height: 20),
          TextField(
            controller: notes,
            enabled: !posting,
            maxLength: 2000,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: tr('Notes (required)')),
          ),
          errorLine,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: posting ? null : () => decide(items, false),
                  child: const Words('Fail'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: posting ? null : () => decide(items, true),
                  child: const Words('Pass'),
                ),
              ),
            ],
          ),
        ] else
          errorLine,
      ],
    );
  }

  Widget characteristic(Json item) {
    final variable = item['kind'] == 'VARIABLE';
    final unit = item.label('unit', '');
    final limits = [
      if (item['lower_limit'] != null) 'from ${item.label("lower_limit")}',
      if (item['upper_limit'] != null) 'to ${item.label("upper_limit")}',
      if (unit.isNotEmpty) unit,
    ].join(' ');
    final out = outside(item);
    return InfoSection(item.label('name'), [
      if (item['critical'] == true)
        Txt('Critical', color: context.colors.dangerInk, weight: semi),
      if (limits.isNotEmpty) Txt('Accept $limits'),
      if (item.label('method', '').isNotEmpty)
        Txt(item.label('method'), color: context.colors.text2, size: 13),
      const SizedBox(height: 8),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, input) in inputs[item['id']]!.indexed)
            SizedBox(
              width: variable ? 92 : 240,
              child: TextField(
                controller: input,
                enabled: !posting,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.numberWithOptions(
                  decimal: variable,
                  signed: variable,
                ),
                decoration: InputDecoration(
                  labelText: variable
                      ? '${i + 1}'
                      : 'Bad units out of ${item.label("sample_size")}',
                ),
              ),
            ),
        ],
      ),
      if (out)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Txt(
            item['critical'] == true
                ? 'Outside the limits. This fails the lot.'
                : 'Outside the limits. Explain it to pass the lot.',
            color: context.colors.dangerInk,
          ),
        ),
      TextField(
        controller: remarks[item['id']],
        enabled: !posting,
        maxLength: 500,
        decoration: InputDecoration(
          labelText: tr(out ? 'Explanation' : 'Note (optional)'),
        ),
      ),
    ]);
  }
}
