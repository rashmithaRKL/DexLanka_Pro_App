import 'dart:io';
import 'dart:typed_data';

/// A pretend network receipt printer: `dart run tool/fake_printer.dart <folder>`.
/// Each ESC/POS job on port 9100 is saved as a picture, and port 8081 is its page.
Future<void> main(List<String> args) async {
  final folder = args.first;
  var count = 0;
  final web = await ServerSocket.bind(
    InternetAddress.anyIPv4,
    int.parse(args.elementAtOrNull(1) ?? '8081'),
  );
  web.listen((client) async {
    client.listen((_) {}, onError: (_) {});
    client.write(
      'HTTP/1.0 200 OK\r\n\r\n<title>XP-80C test</title>MAC 00-61-9D-A5-A1-B8',
    );
    await client.close();
  });
  final server = await ServerSocket.bind(InternetAddress.anyIPv4, 9100);
  stdout.writeln('ready');
  await for (final client in server) {
    final bytes = BytesBuilder();
    final from = client.remoteAddress.address;
    client.listen(
      bytes.add,
      onError: (_) {},
      onDone: () async {
        await client.close();
        final job = bytes.takeBytes();
        if (job.length < 50) {
          stdout.writeln('$from asked: $job');
          return;
        }
        final file = File('$folder/job${++count}.png');
        final size = await _save(job, file);
        stdout.writeln('$from printed $size: ${file.path}');
      },
    );
  }
}

Future<String> _save(Uint8List job, File file) async {
  final rows = BytesBuilder();
  var width = 0, height = 0, at = 2;
  while (at + 8 < job.length && job[at] == 0x1d && job[at + 1] == 0x76) {
    width = job[at + 4] | job[at + 5] << 8;
    final band = job[at + 6] | job[at + 7] << 8;
    at += 8;
    for (var y = 0; y < band; y++, at += width) {
      rows
        ..addByte(0)
        ..add([for (final byte in job.sublist(at, at + width)) byte ^ 0xff]);
    }
    height += band;
  }
  List<int> word(int n) => [n >> 24, n >> 16 & 255, n >> 8 & 255, n & 255];
  List<int> chunk(String name, List<int> data) {
    final body = [...name.codeUnits, ...data];
    return [...word(data.length), ...body, ...word(_crc(body))];
  }

  await file.writeAsBytes([
    ...[137, 80, 78, 71, 13, 10, 26, 10],
    ...chunk('IHDR', [...word(width * 8), ...word(height), 1, 0, 0, 0, 0]),
    ...chunk('IDAT', zlib.encode(rows.takeBytes())),
    ...chunk('IEND', const []),
  ]);
  return '${width * 8} x $height dots';
}

int _crc(List<int> data) {
  var crc = 0xffffffff;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = crc & 1 == 1 ? crc >> 1 ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}
