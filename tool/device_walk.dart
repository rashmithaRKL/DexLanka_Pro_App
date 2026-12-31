// Opens every screen of the real app on a simulator against the local demo ERP,
// saves a picture of each and lists layout errors. Never used by main.dart.
//
// Build with --dart-define=DEXLANKA_QA_DIR=<folder on this Mac> and
// --dart-define=ERP_ORIGIN=http://127.0.0.1:18742. The folder holds account.json:
// {"email": "", "password": "", "language": "en", "out": "admin"}, read once at
// launch. The existing subfolder "out" receives the pictures and walk.txt.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dexlanka_pro/erp/core/api.dart';
import 'package:dexlanka_pro/erp/core/language.dart';
import 'package:dexlanka_pro/erp/features/session/connected_app.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const base = String.fromEnvironment('DEXLANKA_QA_DIR');
final account =
    jsonDecode(File('$base/account.json').readAsStringSync()) as Json;
final folder = '$base/${account["out"]}';
final walk = LiveWidgetController(WidgetsBinding.instance);
final report = File('$folder/walk.txt');
String place = 'start';
int shots = 0;

void note(String line) =>
    report.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final origin = ErpApi().server;
  if (!kDebugMode || base.isEmpty || origin.host != '127.0.0.1') {
    throw StateError('Only for a simulator and the local demo.');
  }
  report.writeAsStringSync('');
  FlutterError.onError = (details) =>
      note('ERROR at $place: ${details.exceptionAsString().split("\n").first}');
  PlatformDispatcher.instance.onError = (error, _) {
    note('ERROR at $place: $error');
    return true;
  };
  runApp(const ConnectedApp());
  run();
}

Future<void> wait([int ms = 500]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// Waits for loading to end.
Future<void> settle() async {
  await wait(400);
  for (var i = 0; i < 60; i++) {
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    await wait(250);
  }
  await wait(150);
}

Future<void> shot(String name) async {
  place = name;
  await settle();
  final view = RendererBinding.instance.renderViews.first;
  // ignore: invalid_use_of_protected_member
  final layer = view.layer! as OffsetLayer;
  final image = await layer.toImage(Offset.zero & view.paintBounds.size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = name.replaceAll(RegExp('[^A-Za-z0-9]+'), '-');
  final number = '${++shots}'.padLeft(3, '0');
  File(
    '$folder/$number-$file.png',
  ).writeAsBytesSync(data!.buffer.asUint8List());
  if (language != 'en') english(name);
  final failed = find.text(tr('Retry')).evaluate().isNotEmpty;
  note('${failed ? "FAILED" : "opened"} $number $name');
}

final _english = <String>{};

/// Lists text shown without a Sinhala or Tamil letter. Names from the ERP belong
/// here too, so a person decides which of these are missing translations.
void english(String name) {
  for (final widget in walk.widgetList<RichText>(find.byType(RichText))) {
    final text = widget.text.toPlainText().replaceAll('\n', ' | ');
    if (RegExp('[A-Za-z]{2}').hasMatch(text) &&
        !RegExp('[\u0B80-\u0BFF\u0D80-\u0DFF]').hasMatch(text) &&
        _english.add(text)) {
      File(
        '$folder/english.txt',
      ).writeAsStringSync('$name\t$text\n', mode: FileMode.append);
    }
  }
}

Future<void> tap(Finder finder) async {
  await walk.ensureVisible(finder);
  await wait(300);
  await walk.tap(finder);
  await settle();
}

Future<void> back() async {
  walk.state<NavigatorState>(find.byType(Navigator).first).pop();
  await settle();
}

Future<void> guard(String name, Future<void> Function() step) async {
  try {
    place = name;
    await step();
  } catch (e) {
    note('STOPPED at $name: ${"$e".split("\n").first}');
    walk
        .state<NavigatorState>(find.byType(Navigator).first)
        .popUntil((route) => route.isFirst);
    await settle();
  }
}

/// Shows the lower part of a long page too.
Future<void> both(String name) async {
  await shot(name);
  final list = find.byType(Scrollable).hitTestable();
  for (final element in list.evaluate()) {
    final position = (element as StatefulElement).state as ScrollableState;
    if (position.position.axis != Axis.vertical ||
        position.position.maxScrollExtent < 40) {
      continue;
    }
    position.position.jumpTo(position.position.maxScrollExtent);
    await shot('$name end');
    position.position.jumpTo(0);
    await settle();
    break;
  }
}

/// Some roles have one section and so no bar.
Future<void> tab(int index) async {
  final bar = find.byType(NavigationDestination);
  if (bar.evaluate().isNotEmpty) await tap(bar.at(index));
}

Future<void> run() async {
  try {
    await settle();
    final picked = account['language'] as String;
    if (picked != language) await tap(find.text(languages[picked]!));
    await shot('Sign in');
    final fields = find.byType(TextField);
    walk.widget<TextField>(fields.at(0)).controller!.text = account['email'];
    walk.widget<TextField>(fields.at(1)).controller!.text = account['password'];
    await wait();
    await tap(find.byType(FilledButton).first);
    await wait(1500);
    final tabs = find.byType(NavigationDestination).evaluate().length;
    for (var i = 0; i < tabs; i++) {
      await guard('Tab $i', () async {
        await tab(i);
        await both('Tab $i');
      });
    }
    for (final card in ['Approvals', 'Needs attention']) {
      await guard(card, () async {
        await tab(0);
        final item = find.text(tr(card));
        if (item.evaluate().isEmpty) return note('hidden $card');
        await tap(item);
        await both(card);
        await back();
      });
    }
    await tab(0);
    final icons = find
        .descendant(of: find.byType(AppBar), matching: find.byType(IconButton))
        .evaluate()
        .length;
    for (var i = 0; i < icons; i++) {
      await guard('Header button $i', () async {
        await tap(
          find
              .descendant(
                of: find.byType(AppBar),
                matching: find.byType(IconButton),
              )
              .at(i),
        );
        await both('Header button $i');
        await back();
      });
    }
    await tab(tabs - 1);
    await guard('My time', () async {
      final item = find.text(tr('My time and leave'));
      if (item.evaluate().isEmpty) return;
      await tap(item);
      await both('My time');
      await back();
    });
    await menu();
    note('FINISHED');
  } catch (e) {
    note('STOPPED at $place: $e');
  }
}

Future<void> menu() async {
  final entry = find.text(tr('Reports and directories'));
  if (entry.evaluate().isEmpty) return note('hidden Reports menu');
  Future<bool> open(String title) async {
    walk
        .state<NavigatorState>(find.byType(Navigator).first)
        .popUntil((route) => route.isFirst);
    await settle();
    await tap(entry);
    if (title.isEmpty) return true;
    final row = find.widgetWithText(ListTile, tr(title));
    final list = walk
        .stateList<ScrollableState>(find.byType(Scrollable).hitTestable())
        .firstWhere((s) => s.position.axis == Axis.vertical);
    while (row.evaluate().isEmpty) {
      final p = list.position;
      if (p.pixels >= p.maxScrollExtent) return false;
      p.jumpTo((p.pixels + 300).clamp(0, p.maxScrollExtent));
      await wait(150);
    }
    await tap(row);
    return true;
  }

  await open('');
  await both('Reports menu');
  for (final title in [
    'Shop floor',
    for (final view in BusinessView.values) view.title,
  ]) {
    await guard(title, () async {
      if (!await open(title)) return note('hidden $title');
      await both(title);
      final record = find.byType(ExpansionTile);
      if (record.evaluate().isNotEmpty) {
        await tap(record.first);
        await shot('$title - first record');
      }
      // Reads only: these buttons open a record or a form.
      for (final label in [
        'Open details',
        'Open work',
        'Record result',
        'Create draft order',
        'Request a repair',
        'Report downtime',
        'Change plan',
        'New plan',
        'Record meter reading',
      ]) {
        final button = find.text(tr(label));
        if (button.evaluate().isEmpty) continue;
        await tap(button.first);
        await both('$title - $label');
        for (final form in [
          'Schedule work',
          'Issue a spare part',
          'Log hours',
          'Complete work',
        ]) {
          final open = find.text(tr(form));
          if (open.evaluate().isEmpty) continue;
          await tap(open);
          await shot('$title - $form');
          final leave = find.text(tr('Go back'));
          if (leave.evaluate().isNotEmpty) await tap(leave);
        }
        await back();
      }
    });
  }
}
