import 'dart:convert';

import '../api.dart';
import '../device.dart';
import 'commands.dart';
import 'finder.dart';
import 'network.dart';

/// The printers of this phone. The first prints receipts. They stay when another
/// account signs in.
Future<List<Printer>> savedPrinters() async {
  try {
    final text = await deviceStorage.read(key: 'printers');
    if (text == null) return [];
    return [for (final row in jsonDecode(text) as List) Printer.fromJson(row)];
  } catch (_) {
    return [];
  }
}

Future<void> _write(List<Printer> printers) async {
  try {
    await deviceStorage.write(
      key: 'printers',
      value: jsonEncode([for (final printer in printers) printer.toJson()]),
    );
  } catch (_) {
    throw const ErpError('Could not save the printer on this phone.');
  }
}

Future<Printer?> savedPrinter() async => (await savedPrinters()).firstOrNull;

/// Saves [printer] and prints receipts on it from now on.
Future<void> savePrinter(Printer printer) async => _write([
  printer,
  for (final other in await savedPrinters())
    if (other.id != printer.id) other,
]);

/// Changes a saved printer without changing which one prints receipts.
Future<void> updatePrinter(Printer printer) async => _write([
  for (final other in await savedPrinters())
    other.id == printer.id ? printer : other,
]);

Future<void> removePrinter(Printer printer) async => _write([
  for (final other in await savedPrinters())
    if (other.id != printer.id) other,
]);

final _reached = <String, DateTime>{};
String _place(Printer printer) => '${printer.id} ${printer.ip}';

/// Whether this printer, and not another one at its old address, accepts jobs now.
Future<bool> isConnected(Printer printer) async {
  final source = await wifiAddress();
  if (printer.mac != null) {
    final there = await PrinterFinder(
      from: source,
      port: printer.port,
    ).identity(printer.ip, source);
    // Not every printer says who it is.
    if (there != null && there != printer.mac) return false;
  }
  final ready = await readyForJobs(printer, source);
  if (ready) _reached[_place(printer)] = DateTime.now();
  return ready;
}

/// Looks for printers that left their address and saves the new one. Routers hand out
/// new addresses after a restart. Answers the printers found again.
Future<List<Printer>> findMoved(
  List<Printer> missing, {
  bool Function()? stop,
}) async {
  final lost = {for (final printer in missing) ?printer.mac: printer};
  final back = <Printer>[];
  for (final port in {for (final printer in lost.values) printer.port}) {
    await for (final list in PrinterFinder(port: port).find()) {
      if (stop?.call() ?? false) return back;
      for (final other in list) {
        final printer = lost.remove(other.mac);
        if (printer == null) continue;
        final moved = printer.copyWith(ip: other.ip);
        await updatePrinter(moved);
        _reached[_place(moved)] = DateTime.now();
        back.add(moved);
      }
      if (lost.isEmpty) return back;
    }
  }
  return back;
}

/// The saved printer at its present address, before a receipt is printed.
Future<Printer> locatePrinter(
  Printer printer,
  void Function() searching,
) async {
  final last = _reached[_place(printer)];
  if (printer.mac == null ||
      (last != null && DateTime.now().difference(last).inMinutes < 5) ||
      await isConnected(printer)) {
    return printer;
  }
  searching();
  final back = await findMoved([printer]);
  if (back.isEmpty) {
    throw const ErpError(
      'The printer is not on this Wi-Fi. Check that it is on, or find it again under Account.',
    );
  }
  return back.single;
}

/// Prints on the saved printer.
Future<void> printRaster(Printer printer, Raster picture) => sendToPrinter(
  printer,
  (printer.language ?? PrinterLanguage.escpos).print(picture),
);
