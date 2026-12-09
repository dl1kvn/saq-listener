import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Scrolling waterfall (newest line on top) built from spectrum frames.
/// Keeps an RGBA pixel buffer, one column per FFT bin, and turns it into a
/// [ui.Image] for painting.
class Waterfall {
  Waterfall({this.height = 220, required this.onImage});

  static const int width = 513;
  final int height;
  final VoidCallback onImage;

  late final Uint8List _px = Uint8List(width * height * 4)
    ..buffer.asUint32List().fillRange(0, width * height, _palette[0]);

  ui.Image? image;
  bool _busy = false;
  double? _floor;
  int _rows = 0;

  /// dB above the noise floor that maps to the hottest colour.
  static const double range = 45;

  void addRow(Float32List db) {
    // Auto level: track the median (noise floor) slowly.
    final sorted = Float32List.fromList(db)..sort();
    final median = sorted[sorted.length ~/ 2].toDouble();
    if (median < -150) return; // no real data yet (empty start frame)
    // Settle quickly during the first rows, then follow slowly.
    final k = _rows < 20 ? 0.3 : 0.05;
    _rows++;
    _floor = _floor == null ? median : _floor! + k * (median - _floor!);
    final lo = _floor! - 3;

    // Scroll down by one line, then write the new line at the top.
    final row = width * 4;
    _px.setRange(row, _px.length, _px, 0);
    final px32 = _px.buffer.asUint32List();
    final n = db.length < width ? db.length : width;
    for (var i = 0; i < n; i++) {
      var v = (db[i] - lo) / range;
      if (v < 0) v = 0;
      if (v > 1) v = 1;
      px32[i] = _palette[(v * 255).round()];
    }

    if (_busy) return; // previous image still decoding: this line shows next time
    _busy = true;
    ui.decodeImageFromPixels(_px, width, height, ui.PixelFormat.rgba8888, (img) {
      image?.dispose();
      image = img;
      _busy = false;
      onImage();
    });
  }

  void clear() {
    _px.buffer.asUint32List().fillRange(0, width * height, _palette[0]);
    _floor = null;
    _rows = 0;
  }

  /// night blue -> indigo -> violet -> magenta -> coral -> amber -> cream,
  /// stored as little-endian RGBA words.
  static final List<int> _palette = _makePalette();

  static List<int> _makePalette() {
    const stops = <(double, int, int, int)>[
      (0.00, 7, 10, 20),
      (0.20, 20, 24, 72),
      (0.40, 70, 40, 150),
      (0.58, 150, 50, 160),
      (0.74, 240, 90, 110),
      (0.88, 255, 180, 80),
      (1.00, 255, 250, 220),
    ];
    return List<int>.generate(256, (i) {
      final t = i / 255;
      var k = 0;
      while (k < stops.length - 2 && t > stops[k + 1].$1) {
        k++;
      }
      final a = stops[k], b = stops[k + 1];
      final f = ((t - a.$1) / (b.$1 - a.$1)).clamp(0.0, 1.0);
      int mix(int x, int y) => (x + (y - x) * f).round();
      final r = mix(a.$2, b.$2), g = mix(a.$3, b.$3), bl = mix(a.$4, b.$4);
      return 0xFF000000 | (bl << 16) | (g << 8) | r;
    });
  }
}
