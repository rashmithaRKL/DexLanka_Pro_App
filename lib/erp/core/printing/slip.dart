import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'commands.dart';

/// A paper slip drawn by the phone, so Sinhala and Tamil print on any printer.
class Slip {
  Slip(this.width, {this.local = false});

  /// Dots across the paper.
  final int width;

  /// Sinhala or Tamil wording, which needs more height.
  final bool local;
  final _draw = <(double, double, void Function(Canvas, double))>[];
  double _y = 8;

  static const _side = 8.0;
  double get _room => width - _side * 2;

  /// The web receipt's sizes: 12 px on 80 mm paper and 10 px on 58 mm.
  double get _size => (width <= 384 ? 21 : 25) + (local ? 2 : 0);

  TextPainter _text(
    String text,
    double scale,
    bool bold,
    TextAlign align,
    double room,
  ) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: const Color(0xff000000),
        fontFamily: 'Inter',
        fontSize: _size * scale,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        height: local ? 1.5 : 1.35,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textAlign: align,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: room < 1 ? 1 : room);

  void _add(double height, void Function(Canvas, double) draw) {
    _draw.add((_y, height, draw));
    _y += height;
  }

  void gap(double height) => _y += height;

  void text(
    String text, {
    double scale = 1,
    bool bold = false,
    bool center = false,
    double indent = 0,
  }) {
    if (text.trim().isEmpty) return;
    final painter = _text(
      text,
      scale,
      bold,
      center ? TextAlign.center : TextAlign.left,
      _room - indent,
    );
    _add(
      painter.height,
      (canvas, y) => painter.paint(
        canvas,
        Offset(center ? (width - painter.width) / 2 : _side + indent, y),
      ),
    );
  }

  void pair(
    String left,
    String right, {
    double scale = 1,
    bool bold = false,
    double indent = 0,
  }) {
    final value = _text(right, scale, bold, TextAlign.right, _room * .6);
    final name = _text(
      left,
      scale,
      bold,
      TextAlign.left,
      _room - indent - value.width - 12,
    );
    _add(name.height > value.height ? name.height : value.height, (canvas, y) {
      name.paint(canvas, Offset(_side + indent, y));
      value.paint(canvas, Offset(width - _side - value.width, y));
    });
  }

  void rule() => _add(20, (canvas, y) {
    final paint = Paint()..color = const Color(0xff000000);
    for (var x = _side; x < width - _side; x += 12) {
      canvas.drawRect(Rect.fromLTWH(x, y + 9, 7, 2), paint);
    }
  });

  void box(String text) {
    final painter = _text(text, 1.1, true, TextAlign.center, _room - 20);
    gap(6);
    _add(painter.height + 10, (canvas, y) {
      canvas.drawRect(
        Rect.fromLTWH(_side + 2, y + 2, _room - 4, painter.height + 6),
        Paint()
          ..color = const Color(0xff000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      painter.paint(canvas, Offset((width - painter.width) / 2, y + 5));
    });
    gap(6);
  }

  /// Draws in bands: a phone cannot draw one picture as tall as a long receipt.
  Future<Raster> raster() async {
    final widthBytes = width ~/ 8, height = (_y + 8).ceil();
    final out = Uint8List(widthBytes * height);
    const band = 1024;
    for (var top = 0; top < height; top += band) {
      final rows = height - top < band ? height - top : band;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(const Color(0xffffffff), BlendMode.src)
        ..translate(0, -top.toDouble());
      for (final (y, size, draw) in _draw) {
        if (y < top + rows + 8 && y + size > top - 8) draw(canvas, y);
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, rows);
      final pixels = (await image.toByteData())!;
      image.dispose();
      picture.dispose();
      for (var y = 0; y < rows; y++) {
        for (var x = 0; x < widthBytes * 8; x++) {
          // Everything is grey, so one colour channel is enough.
          if (pixels.getUint8((y * width + x) * 4) < 150) {
            out[(top + y) * widthBytes + (x >> 3)] |= 0x80 >> (x & 7);
          }
        }
      }
    }
    return Raster(out, widthBytes, height);
  }
}
