import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'commands.dart';
import 'network.dart';

/// Finds printers on the Wi-Fi without drivers. Questions that cannot disturb a
/// printer go first. The print port is tried last, once for each address, because
/// many printers accept only one connection at a time.
class PrinterFinder {
  PrinterFinder({
    this.hosts,
    this.from,
    this.port = printPort,
    this.webPort = 80,
  });

  /// The addresses to try. The phone's own network when null.
  final List<String>? hosts;
  final InternetAddress? from;
  final int port, webPort;

  final _macs = <String, String>{};
  final _names = <String, String>{};
  final _pages = <String, String>{};
  final _answered = <String>{};
  bool _stopped = false;

  /// Every printer found, again each time one is added. [first] are addresses that
  /// held a printer before.
  Stream<List<Printer>> find({List<String> first = const []}) async* {
    final source = from ?? await wifiAddress();
    final own = source.address;
    final network = own.substring(0, own.lastIndexOf('.'));
    final all =
        hosts ??
        [
          for (var i = 1; i < 255; i++)
            if ('$network.$i' != own) '$network.$i',
        ];
    await _askByDatagram(all, source);
    await _each(all, 40, (ip) => _readPage(ip, source));
    // Cheap network cards serve their page and the print port one at a time.
    await Future<void>.delayed(const Duration(seconds: 2));

    final found = <Printer>[];
    final changes = StreamController<List<Printer>>();
    Future<void> check(String ip, Duration timeout) async {
      if (!await acceptsJobs(ip, port, from: source, timeout: timeout)) return;
      found.add(_printer(ip));
      changes.add([...found]);
    }

    final likely = {...first.where(all.contains), ..._answered};
    final rest = all.where((ip) => !likely.contains(ip));
    final search = () async {
      await _each(likely, 8, (ip) => check(ip, const Duration(seconds: 4)));
      await _each(rest, 32, (ip) => check(ip, const Duration(seconds: 2)));
      await Future<void>.delayed(const Duration(seconds: 2));
      for (final (i, printer) in found.indexed) {
        if (_stopped) return;
        if (printer.mac == null) {
          await _searchPages(printer.ip, source);
          found[i] = _printer(printer.ip);
        }
      }
      changes.add([...found]);
    }();
    unawaited(
      search
          .then((_) {}, onError: changes.addError)
          .whenComplete(changes.close),
    );
    try {
      yield* changes.stream;
    } finally {
      // Someone is about to print: leave the printers alone.
      _stopped = true;
    }
  }

  Printer _printer(String ip) {
    final words = '${_names[ip] ?? ""} ${_pages[ip] ?? ""}';
    final language = languageFrom(words, _macs[ip]);
    return Printer(
      ip: ip,
      port: port,
      mac: _macs[ip],
      name: _names[ip] ?? '',
      language: language,
      width: (language ?? PrinterLanguage.escpos).width,
    );
  }

  /// The number built into the device at [ip] now, or null when it does not say.
  Future<String?> identity(String ip, InternetAddress source) async {
    await _askByDatagram([ip], source);
    if (_macs[ip] == null) await _searchPages(ip, source);
    return _macs[ip];
  }

  Future<void> _each(
    Iterable<String> items,
    int together,
    Future<void> Function(String) work,
  ) async {
    final queue = items.iterator;
    await Future.wait([
      for (var i = 0; i < together; i++)
        () async {
          while (!_stopped && queue.moveNext()) {
            await work(queue.current);
          }
        }(),
    ]);
  }

  /// NetBIOS, Lantronix and SNMP: one small datagram each, no connection.
  Future<void> _askByDatagram(List<String> all, InternetAddress source) async {
    final RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(source, 0);
    } on IOException {
      return;
    }
    final asked = all.toSet();
    final replies = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var packet = socket.receive(); packet != null;) {
        final ip = packet.address.address;
        if (asked.contains(ip)) {
          _answered.add(ip);
          _readReply(ip, packet.port, packet.data);
        }
        packet = socket.receive();
      }
    }, onError: (_) {});
    for (var i = 0; i < all.length; i += 32) {
      for (final ip in all.skip(i).take(32)) {
        for (final (port, question) in _questions) {
          try {
            socket.send(question, InternetAddress(ip), port);
          } on IOException {
            // Nobody at this address.
          }
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    await Future<void>.delayed(const Duration(milliseconds: 2000));
    await replies.cancel();
    socket.close();
  }

  void _readReply(String ip, int port, Uint8List data) {
    String? mac;
    if (port == 137 && data.length > 57) {
      mac = macFromBytes(data, 57 + data[56] * 18);
    } else if (port == 30718) {
      mac = macFromBytes(data, 24);
    } else if (port == 161) {
      final value = snmpValue(data);
      if (value == null) return;
      if (value.length == 6 && value.any((byte) => byte < 32 || byte > 126)) {
        mac = macFromBytes(value, 0);
      } else {
        final text = latin1.decode(value).trim();
        if (text.contains(RegExp('[A-Za-z]{2}'))) _names[ip] = _short(text);
      }
    }
    if (mac != null) _macs[ip] = mac;
  }

  Future<void> _readPage(String ip, InternetAddress source) async {
    final page = await _get(ip, '/', source);
    if (page == null) return;
    _answered.add(ip);
    if (page.isNotEmpty) _keepPage(ip, page);
  }

  void _keepPage(String ip, String page) {
    _pages[ip] =
        '${_pages[ip] ?? ""} ${page.replaceAll(RegExp("<[^>]*>"), " ")}';
    final title = RegExp(
      r'<title[^>]*>([^<]{2,80})',
      caseSensitive: false,
    ).firstMatch(page)?[1]?.trim();
    // Titles like "Ethernet port configuration" name a page, not a printer.
    if (title != null &&
        title.isNotEmpty &&
        !RegExp(
          r'config|setting|index|home|login|welcome|untitled|web|status|network',
          caseSensitive: false,
        ).hasMatch(title)) {
      _names.putIfAbsent(ip, () => _short(title));
    }
    final mac = macFromPage(page);
    if (mac != null) _macs.putIfAbsent(ip, () => mac);
  }

  /// Follows the links and frames of a printer's own pages to its network number.
  Future<void> _searchPages(String ip, InternetAddress source) async {
    final queue = ['/'], seen = <String>{};
    while (queue.isNotEmpty && seen.length < 10 && _macs[ip] == null) {
      final path = queue.removeAt(0);
      if (!seen.add(path)) continue;
      final page = await _get(ip, path, source, const Duration(seconds: 4));
      if (page == null) {
        if (path == '/') return;
        continue;
      }
      _keepPage(ip, page);
      final links = [
        for (final match in RegExp(
          r'''(?:src|href)\s*=\s*["']?([^"'\s>]+)''',
          caseSensitive: false,
        ).allMatches(page))
          match[1]!,
      ];
      for (final link in links) {
        final Uri target;
        try {
          target = Uri.parse('http://$ip$path').resolve(link);
        } on FormatException {
          continue;
        }
        if (target.host != ip ||
            // A link can also restart or reset the printer.
            RegExp(
              r'\.(gif|png|jpe?g|ico|css|js|svg|pdf)$|reset|reboot|restart|default|delete|logout|upgrade|test|print|save|set\b|[?]',
              caseSensitive: false,
            ).hasMatch(target.toString().substring(7 + ip.length))) {
          continue;
        }
        final next = target.path;
        RegExp('tcp|net|ip|status|info|config').hasMatch(next.toLowerCase())
            ? queue.insert(0, next)
            : queue.add(next);
      }
    }
  }

  /// A page, an empty text when the device refuses, or null when nothing answers.
  /// HTTP/1.0 by hand: old print servers drop a modern request.
  Future<String?> _get(
    String ip,
    String path,
    InternetAddress source, [
    Duration timeout = const Duration(milliseconds: 1500),
  ]) async {
    Socket? socket;
    final bytes = BytesBuilder();
    try {
      socket = await Socket.connect(
        ip,
        webPort,
        sourceAddress: source,
        timeout: timeout,
      );
      unawaited(socket.done.then((_) {}, onError: (_) {}));
      socket.write('GET $path HTTP/1.0\r\nHost: $ip\r\n\r\n');
      await socket
          .takeWhile((part) {
            bytes.add(part);
            return bytes.length < 40000;
          })
          .drain<void>()
          .timeout(timeout * 2);
    } on SocketException catch (e) {
      // Linux, and iPhone: "connection refused" means that a device is there.
      if (socket == null) {
        return const [111, 61].contains(e.osError?.errorCode) ? '' : null;
      }
    } on TimeoutException {
      // Keep what arrived.
    } finally {
      socket?.destroy();
    }
    final reply = latin1.decode(bytes.takeBytes());
    return RegExp(r'^HTTP/\S+ 2').hasMatch(reply) ? reply : '';
  }
}

String _short(String text) {
  final line = text.replaceAll(RegExp(r'[^\x20-\x7e]+'), ' ').trim();
  return line.length > 48 ? '${line.substring(0, 48)}…' : line;
}

/// A hardware address as AA:BB:CC:DD:EE:FF, or null for a placeholder.
String? macFromBytes(List<int> data, int at) {
  if (data.length < at + 6) return null;
  final text = [
    for (final byte in data.skip(at).take(6))
      byte.toRadixString(16).padLeft(2, '0').toUpperCase(),
  ].join(':');
  const placeholders = [
    '00:00:00:00:00:00',
    'FF:FF:FF:FF:FF:FF',
    '02:00:00:00:00:00',
  ];
  return placeholders.contains(text) ? null : text;
}

/// The hardware address on a printer's page, in its text or in a form field. Twelve
/// digits in a row count only after a label: they can also be a serial number.
String? macFromPage(String page) {
  for (final text in [page.replaceAll(RegExp('<[^>]*>'), ' '), page]) {
    final matches = [
      ...RegExp(
        r'\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b',
      ).allMatches(text).map((match) => match[0]!),
      ...RegExp(
        r'(?:mac|physical|hardware|ethernet)[^0-9A-Za-z]{0,10}(?:addr(?:ess)?)?[^0-9A-Fa-f]{0,20}([0-9A-Fa-f]{12})\b',
        caseSensitive: false,
      ).allMatches(text).map((match) => match[1]!),
    ];
    for (final match in matches) {
      final hex = match.replaceAll(RegExp('[:-]'), '');
      final mac = macFromBytes([
        for (var i = 0; i < 12; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ], 0);
      if (mac != null) return mac;
    }
  }
  return null;
}

final _questions = [
  (
    137,
    Uint8List.fromList([
      ...[0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0x20, 0x43, 0x4b],
      ...List.filled(30, 0x41),
      ...[0, 0, 0x21, 0, 1],
    ]),
  ),
  (30718, Uint8List.fromList([0, 0, 0, 0xf6])),
  // What the device calls itself, and the address of its first network card.
  (161, _snmp(0xa0, [0x2b, 6, 1, 2, 1, 1, 1, 0])),
  (161, _snmp(0xa0, [0x2b, 6, 1, 2, 1, 2, 2, 1, 6, 1])),
  (161, _snmp(0xa0, [0x2b, 6, 1, 2, 1, 2, 2, 1, 6, 2])),
];

Uint8List _snmp(int kind, List<int> name) {
  List<int> part(int tag, List<int> value) => [tag, value.length, ...value];
  return Uint8List.fromList(
    part(0x30, [
      ...part(2, [0]),
      ...part(4, ascii.encode('public')),
      ...part(kind, [
        ...part(2, [1]),
        ...part(2, [0]),
        ...part(2, [0]),
        ...part(0x30, part(0x30, [...part(6, name), 5, 0])),
      ]),
    ]),
  );
}

/// The text value of an SNMP reply, or null when it has none.
Uint8List? snmpValue(Uint8List data) {
  var at = 0;
  (int, Uint8List) next(Uint8List from) {
    final tag = from[at++];
    var size = from[at++];
    if (size > 127) {
      final digits = size & 0x7f;
      size = 0;
      for (var i = 0; i < digits; i++) {
        size = size << 8 | from[at++];
      }
    }
    final value = Uint8List.sublistView(from, at, at + size);
    at += size;
    return (tag, value);
  }

  Uint8List inside(Uint8List from, int index) {
    at = 0;
    var value = next(from);
    for (var i = 0; i < index; i++) {
      value = next(from);
    }
    return value.$2;
  }

  try {
    final body = inside(inside(data, 0), 2);
    final first = inside(inside(body, 3), 0);
    at = 0;
    next(first);
    final (tag, value) = next(first);
    return tag == 4 && value.isNotEmpty ? value : null;
  } on RangeError {
    return null;
  }
}
