import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../api.dart';
import 'commands.dart';

const printPort = 9100;

/// A printer on the local network. Routers hand out new addresses, so [mac], the
/// number built into the printer, is what identifies it.
class Printer {
  const Printer({
    required this.ip,
    this.port = printPort,
    this.mac,
    this.name = '',
    this.language,
    this.width = 576,
  });
  final String ip, name;
  final int port, width;
  final String? mac;

  /// Null until it is known or chosen.
  final PrinterLanguage? language;

  /// What stays the same when the address changes.
  String get id => mac ?? '$ip:$port';

  String get title => name.isEmpty ? 'Network printer' : name;

  Printer copyWith({String? ip, PrinterLanguage? language, int? width}) =>
      Printer(
        ip: ip ?? this.ip,
        port: port,
        mac: mac,
        name: name,
        language: language ?? this.language,
        width: width ?? this.width,
      );

  Json toJson() => {
    'ip': ip,
    'port': port,
    'mac': mac,
    'name': name,
    'language': language?.name,
    'width': width,
  };

  static Printer fromJson(Json row) => Printer(
    ip: row['ip'],
    port: row['port'],
    mac: row['mac'],
    name: row['name'],
    language: PrinterLanguage.values.asNameMap()[row['language']],
    width: row['width'],
  );
}

/// This device's address on the Wi-Fi. Connections start from it, because a phone
/// with mobile data on sends them over the mobile network when the printer's Wi-Fi
/// has no internet.
Future<InternetAddress> wifiAddress() async {
  final found = <(int, InternetAddress)>[];
  var unassigned = false;
  for (final link in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: true,
  )) {
    final name = link.name.toLowerCase();
    if (RegExp(r'^(pdp|rmnet|ccmni|utun|tun|ppp|ipsec|lo)').hasMatch(name)) {
      continue;
    }
    for (final address in link.addresses) {
      final [a, b, ...] = address.rawAddress;
      if (a == 169 && b == 254) {
        unassigned = true;
      } else if (a == 10 ||
          (a == 172 && b >= 16 && b < 32) ||
          (a == 192 && b == 168)) {
        final wifi = name.startsWith('wlan') || name == 'en0';
        found.add((wifi ? 0 : 1, address));
      }
    }
  }
  if (found.isEmpty) {
    throw ErpError(
      unassigned
          ? 'This Wi-Fi did not give the phone an address. Reconnect to it and try again.'
          : 'Connect this phone to the same Wi-Fi as the printer.',
    );
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return found.first.$2;
}

// Most receipt printers accept one connection at a time and need a moment after it.
Future<void> _line = Future.value();
DateTime _free = DateTime(0);

Future<T> _alone<T>(Future<T> Function() work) {
  final result = _line.then((_) async {
    final wait = _free.difference(DateTime.now());
    if (!wait.isNegative) await Future<void>.delayed(wait);
    try {
      return await work();
    } finally {
      _free = DateTime.now().add(const Duration(seconds: 2));
    }
  });
  _line = result.then((_) {}, onError: (_) {});
  return result;
}

/// Ends the connection politely and waits for the printer to let go. Cutting it
/// leaves many printers busy until they are switched off.
Future<void> _finish(Socket socket, Future<void> ended, Duration grace) async {
  try {
    unawaited(socket.close().then((_) {}, onError: (_) {}));
    await ended.timeout(grace, onTimeout: () {});
  } finally {
    socket.destroy();
  }
}

Future<void> _ended(Socket socket, [void Function(Uint8List)? read]) {
  final done = Completer<void>();
  void end([Object? _]) {
    if (!done.isCompleted) done.complete();
  }

  socket.listen(read ?? (_) {}, onDone: end, onError: end, cancelOnError: true);
  unawaited(socket.done.then((_) {}, onError: (_) {}));
  return done.future;
}

/// Sends a finished job. A sleeping printer can take half a minute to answer.
Future<void> sendToPrinter(
  Printer printer,
  Uint8List bytes, {
  InternetAddress? from,
}) => _alone(() async {
  final source = from ?? await wifiAddress();
  final Socket socket;
  try {
    socket = await Socket.connect(
      printer.ip,
      printer.port,
      sourceAddress: source,
      timeout: const Duration(seconds: 35),
    );
  } on IOException {
    throw const ErpError(
      'The printer did not answer. Check that it is on and on the same Wi-Fi.',
    );
  }
  final ended = _ended(socket);
  try {
    socket.add(bytes);
    await socket.flush().timeout(const Duration(seconds: 60));
  } catch (_) {
    socket.destroy();
    throw const ErpError(
      'The connection to the printer broke. Look at the paper before printing again.',
    );
  }
  // Everything is sent. What happens now is only the printer closing its side.
  await _finish(socket, ended, const Duration(seconds: 6));
});

/// Whether something accepts print jobs at the address.
Future<bool> acceptsJobs(
  String ip,
  int port, {
  InternetAddress? from,
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final socket = await Socket.connect(
      ip,
      port,
      sourceAddress: from,
      timeout: timeout,
    );
    await _finish(socket, _ended(socket), const Duration(seconds: 1));
    return true;
  } on IOException {
    return false;
  }
}

/// Like [acceptsJobs], in turn with the other work on printers. A sleeping printer is
/// given time to answer.
Future<bool> readyForJobs(Printer printer, InternetAddress from) => _alone(
  () => acceptsJobs(
    printer.ip,
    printer.port,
    from: from,
    timeout: const Duration(seconds: 10),
  ),
);

/// Asks an unidentified printer what it is. Only for the one the user chose: a
/// question in the wrong language can print a few characters.
Future<PrinterLanguage?> askLanguage(Printer printer, {InternetAddress? from}) {
  Future<String> ask(List<int> question) => _alone(() async {
    final answer = StringBuffer();
    try {
      final socket = await Socket.connect(
        printer.ip,
        printer.port,
        sourceAddress: from,
        timeout: const Duration(seconds: 35),
      );
      final ended = _ended(
        socket,
        (bytes) => answer.write(latin1.decode(bytes)),
      );
      socket.add(question);
      await socket.flush();
      await ended.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
      // Clear what a receipt printer kept as text.
      if (answer.isEmpty) socket.add([0x1b, 0x40]);
      await _finish(socket, ended, const Duration(seconds: 1));
    } on IOException {
      // No answer is the usual answer.
    }
    return answer.toString();
  });

  return () async {
    // GS I 67 prints nothing on any printer, so it goes first.
    final model = await ask([0x1d, 0x49, 0x43]);
    if (model.isNotEmpty) return languageFrom(model) ?? PrinterLanguage.escpos;
    final zebra = await ask(ascii.encode('~HI'));
    if (RegExp(r'[\w -]+,V\d').hasMatch(zebra)) {
      return languageFrom(zebra) ?? PrinterLanguage.zpl;
    }
    final label = await ask(ascii.encode('~!T\r\n'));
    return label.isEmpty ? null : languageFrom(label) ?? PrinterLanguage.tspl;
  }();
}
