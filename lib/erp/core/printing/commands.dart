import 'dart:convert';
import 'dart:typed_data';

/// A black and white picture, 8 dots to a byte, rows from the top, first dot in the
/// highest bit. A 1 is black.
class Raster {
  const Raster(this.data, this.widthBytes, this.height);
  final Uint8List data;
  final int widthBytes, height;
}

/// The command languages of network printers. Each prints the same [Raster], so
/// every script prints without fonts in the printer.
enum PrinterLanguage {
  escpos('Receipt printer (ESC/POS)', 576),
  escposLegacy('Older receipt printer (ESC/POS)', 576),
  star('Star receipt printer', 576),
  zpl('Zebra label printer (ZPL)', 800),
  tspl('TSC or Rongta label printer (TSPL)', 800),
  epl('Eltron label printer (EPL)', 800),
  cpcl('Zebra portable printer (CPCL)', 576);

  const PrinterLanguage(this.label, this.width);
  final String label;

  /// The usual print width. A receipt printer drops a wider picture without an error.
  final int width;

  Uint8List print(Raster picture) => switch (this) {
    escpos => _escpos(picture),
    escposLegacy => _escposLegacy(picture),
    star => _star(picture),
    zpl => _zpl(picture),
    tspl => _tspl(picture),
    epl => _epl(picture),
    cpcl => _cpcl(picture),
  };
}

/// Dots at 203 dpi, and the paper they fill.
const paperWidths = {384: '58 mm', 576: '80 mm', 800: '100 mm'};

const _esc = 0x1b, _gs = 0x1d;
const _resetEscpos = [_esc, 0x40];
const _feedAndCut = [_esc, 0x64, 4, _gs, 0x56, 0];

/// `GS v 0` in bands of 255 dots, the tallest every controller takes.
Uint8List _escpos(Raster r) {
  final out = BytesBuilder()..add(_resetEscpos);
  for (var y = 0; y < r.height; y += 255) {
    final rows = r.height - y < 255 ? r.height - y : 255;
    out.add([_gs, 0x76, 0x30, 0, r.widthBytes, r.widthBytes >> 8, rows, 0]);
    out.add(
      Uint8List.sublistView(
        r.data,
        y * r.widthBytes,
        (y + rows) * r.widthBytes,
      ),
    );
  }
  return (out..add(_feedAndCut)).takeBytes();
}

/// `ESC *`, for printers that print the `GS v 0` picture as letters. It takes 24 rows
/// at a time, column by column.
Uint8List _escposLegacy(Raster r) {
  final width = r.widthBytes * 8;
  final out = BytesBuilder()..add([..._resetEscpos, _esc, 0x33, 24]);
  for (var top = 0; top < r.height; top += 24) {
    out.add([_esc, 0x2a, 33, width & 0xff, width >> 8]);
    final band = Uint8List(width * 3);
    for (var row = 0; row < 24 && top + row < r.height; row++) {
      for (var x = 0; x < width; x++) {
        final dot =
            r.data[(top + row) * r.widthBytes + (x >> 3)] & (0x80 >> (x & 7));
        if (dot != 0) band[x * 3 + (row >> 3)] |= 0x80 >> (row & 7);
      }
    }
    out
      ..add(band)
      ..addByte(0x0a);
  }
  return (out..add([_esc, 0x32, ..._feedAndCut])).takeBytes();
}

Uint8List _star(Raster r) {
  final out = BytesBuilder()
    ..add([_esc, 0x2a, 0x72, 0x41, _esc, 0x2a, 0x72, 0x50, 0x30, 0]);
  for (var y = 0; y < r.height; y++) {
    out
      ..add([0x62, r.widthBytes & 0xff, r.widthBytes >> 8])
      ..add(
        Uint8List.sublistView(r.data, y * r.widthBytes, (y + 1) * r.widthBytes),
      );
  }
  out.add([_esc, 0x2a, 0x72, 0x42, _esc, 0x64, 3, _esc, 0x64, 2]);
  return out.takeBytes();
}

String _hex(Uint8List data) {
  final out = StringBuffer();
  for (final byte in data) {
    out.write(byte.toRadixString(16).padLeft(2, '0').toUpperCase());
  }
  return out.toString();
}

/// `^MNN` is continuous paper: without it a Zebra looks for label gaps and feeds
/// blank paper. `^POI` turns the receipt so that its top comes out first.
Uint8List _zpl(Raster r) => ascii.encode(
  '^XA\n^POI\n^MNN\n^PW${r.widthBytes * 8}\n^LL${r.height + 24}\n^LH0,0\n'
  '^FO0,0\n^GFA,${r.data.length},${r.data.length},${r.widthBytes},'
  '${_hex(r.data)}\n^XZ\n',
);

/// TSPL and EPL read a 0 as black.
Uint8List _inverted(Raster r) {
  final out = Uint8List(r.data.length);
  for (var i = 0; i < out.length; i++) {
    out[i] = r.data[i] ^ 0xff;
  }
  return out;
}

Uint8List _tspl(Raster r) =>
    (BytesBuilder()
          ..add(
            ascii.encode(
              'SIZE ${r.widthBytes} mm,${(r.height / 8).ceil() + 3} mm\r\n'
              'GAP 0 mm,0 mm\r\nDIRECTION 1\r\nREFERENCE 0,0\r\n'
              'SET CUTTER 1\r\nCLS\r\n'
              'BITMAP 0,0,${r.widthBytes},${r.height},0,',
            ),
          )
          ..add(_inverted(r))
          ..add(ascii.encode('\r\nPRINT 1,1\r\n')))
        .takeBytes();

Uint8List _epl(Raster r) =>
    (BytesBuilder()
          ..add(ascii.encode('\nN\nGW0,0,${r.widthBytes},${r.height},'))
          ..add(_inverted(r))
          ..add(ascii.encode('\nP1\n')))
        .takeBytes();

Uint8List _cpcl(Raster r) => ascii.encode(
  '! 0 200 200 ${r.height + 24} 1\r\n'
  'EG ${r.widthBytes} ${r.height} 0 0 ${_hex(r.data)}\r\nFORM\r\nPRINT\r\n',
);

/// Model names, most exact first: a "ZTC ZQ520" is a Zebra that wants CPCL, and a
/// "Zebra LP2844" cannot read ZPL. Star printers leave the factory in ESC/POS mode.
final _models = [
  (RegExp(r'\beltron\b|\bepl2?\b|\bt?lp\s?2[678]\d{2}'), PrinterLanguage.epl),
  (
    RegExp(r'\bqln\d?|\bzq\s?\d{3}|\bcpcl\b|\brw\s?\d{3}|\bmz\s?\d{3}'),
    PrinterLanguage.cpcl,
  ),
  (
    RegExp(
      r'\bzbr\d|\bztc\b|\bzebra|\bzpl\b|\bgx\d{3}|\bgk\d{3}|\bzd\d{3}|\bzt\d{3}',
    ),
    PrinterLanguage.zpl,
  ),
  (
    RegExp(
      r'\btsc\b|\bttp-|\btdp-|\bxp-?[34]\d{2}|\brp4\d\d|\bgodex\b|\bargox\b',
    ),
    PrinterLanguage.tspl,
  ),
  (
    RegExp(
      r'\bbixolon\b|\bsrp-|\btsp\d|\bmc-print|\bsp7\d\d|\bepson\b|\btm-[a-z]?\d|\bxprinter\b|\bxp-?[a-z]?[58]\d|\besc/?pos\b',
    ),
    PrinterLanguage.escpos,
  ),
];

const _makers = {
  '00:07:4D': PrinterLanguage.zpl,
  '00:15:70': PrinterLanguage.zpl,
  '00:22:58': PrinterLanguage.zpl,
  '00:0D:70': PrinterLanguage.tspl,
  '00:26:AB': PrinterLanguage.escpos,
  '00:00:48': PrinterLanguage.escpos,
  '00:15:94': PrinterLanguage.escpos,
};

/// What the printer's own words or its maker say about its language. Null when
/// nothing does: most cheap receipt printers say nothing.
PrinterLanguage? languageFrom(String description, [String? mac]) {
  final text = description.toLowerCase();
  for (final (pattern, language) in _models) {
    if (pattern.hasMatch(text)) return language;
  }
  return mac == null || mac.length < 8 ? null : _makers[mac.substring(0, 8)];
}
