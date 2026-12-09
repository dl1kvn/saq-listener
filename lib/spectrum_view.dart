import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'l10n.dart';
import 'receiver.dart';
import 'theme.dart';

/// Spectrum display 5 .. 24 kHz, -110 .. 0 dB, with drag-to-tune.
class SpectrumView extends StatefulWidget {
  const SpectrumView({super.key, required this.rx, required this.spanHz});

  final ReceiverController rx;

  /// Visible frequency span; [_SpectrumViewState.fullSpan] shows the full band.
  final double spanHz;

  @override
  State<SpectrumView> createState() => _SpectrumViewState();
}

class _SpectrumViewState extends State<SpectrumView> {
  static const double nyquist = ReceiverController.fs / 2;
  static const double minHz = ReceiverController.minHz;
  static const double fullSpan = nyquist - minHz;

  double _viewStart = 0;
  double? _dragStartLo;
  double _dragDx = 0;

  /// Keeps the passband inside the visible window when zoomed.
  double _visibleStart() {
    final span = widget.spanHz;
    if (span >= fullSpan) return _viewStart = minHz;
    final rx = widget.rx;
    final lo = rx.loHz;
    final hi = rx.loHz + rx.filter.centerHz * 2;
    final margin = span * 0.1;
    var start = _viewStart.clamp(minHz, nyquist - span);
    if (lo < start + margin || hi > start + span - margin) {
      start = rx.rxHz - span / 2; // re-centre on the passband
    }
    return _viewStart = start.clamp(minHz, nyquist - span).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final start = _visibleStart();
      final layout = SpectrumLayout(Size(c.maxWidth, c.maxHeight), start, widget.spanHz,
          waterfall: widget.rx.showWaterfall && c.maxHeight >= 260);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) {
          _dragStartLo = widget.rx.loHz;
          _dragDx = 0;
        },
        onHorizontalDragUpdate: (d) {
          if (_dragStartLo == null) return;
          _dragDx += d.delta.dx;
          final hz = _dragStartLo! + _dragDx * layout.hzPerPixel;
          widget.rx.setLo(hz.roundToDouble());
        },
        onHorizontalDragEnd: (_) => _dragStartLo = null,
        onDoubleTapDown: (d) {
          final x = d.localPosition.dx;
          if (x >= layout.plot.left && x <= layout.plot.right) {
            widget.rx.centreOn(layout.freqAt(x));
          }
        },
        onDoubleTap: () {},
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _SpectrumPainter(
              layout: layout,
              spectrum: widget.rx.spectrum,
              loHz: widget.rx.loHz,
              filter: widget.rx.filter,
              overload: widget.rx.overload,
              waterfall: widget.rx.waterfall.image,
              stations: widget.rx.showStations ? widget.rx.stations : const [],
              c: Palette.of(context),
            ),
          ),
        ),
      );
    });
  }
}

class SpectrumLayout {
  SpectrumLayout(this.size, this.startHz, this.spanHz, {bool waterfall = false})
      : plot = Rect.fromLTRB(34, 12, size.width - 12,
            waterfall ? (size.height * 0.38).roundToDouble() : size.height - 24),
        wf = waterfall
            ? Rect.fromLTRB(0, (size.height * 0.38).roundToDouble() + 24, size.width, size.height)
            : null;

  static const double minDb = -110;
  static const double maxDb = 0;

  final Size size;
  final double startHz;
  final double spanHz;
  final Rect plot;

  /// Waterfall area below the kHz axis (full width), null when hidden.
  final Rect? wf;

  double get hzPerPixel => spanHz / plot.width;
  double xOf(double hz) => plot.left + (hz - startHz) / spanHz * plot.width;
  double freqAt(double x) => startHz + (x - plot.left) / plot.width * spanHz;
  double yOf(double db) =>
      plot.bottom - (db.clamp(minDb, maxDb) - minDb) / (maxDb - minDb) * plot.height;
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.layout,
    required this.spectrum,
    required this.loHz,
    required this.filter,
    required this.overload,
    this.waterfall,
    this.stations = const [],
    required this.c,
  });

  final List<VlfStation> stations;

  final SpectrumLayout layout;
  final Float32List spectrum;
  final double loHz;
  final FilterBw filter;
  final bool overload;
  final ui.Image? waterfall;
  final Palette c;

  /// Passband in Hz above the LO: stopband start, passband start, passband end, stopband end
  /// (the DSP's band-pass: -6 dB width = filter width, transition 120/200/250 Hz).
  static List<double> shape(FilterBw f) {
    final tr = switch (f) { FilterBw.narrow => 120.0, FilterBw.medium => 200.0, _ => 250.0 };
    final half = f.widthHz / 2;
    final c = f.centerHz.toDouble();
    return [c - half - tr / 2, c - half + tr / 2, c + half - tr / 2, c + half + tr / 2];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final l = layout;
    final p = l.plot;
    final grid = Paint()
      ..color = c.grid
      ..strokeWidth = 1;

    // dB grid and labels
    for (var i = 0; i <= 11; i++) {
      final db = -10.0 * i;
      final y = l.yOf(db);
      canvas.drawLine(Offset(p.left, y), Offset(p.right, y), grid);
      if (i.isEven && i > 0 && i < 11) {
        _text(canvas, '${db.toInt()}', Offset(p.left - 6, y), c.textFaint,
            align: TextAlign.right, anchorY: 0.5, size: 10);
      }
    }

    // kHz grid and labels
    final kHzStep = _niceStep(l.spanHz / 1000, p.width);
    final firstK = (l.startHz / 1000 / kHzStep).ceil() * kHzStep;
    for (var k = firstK; k * 1000 <= l.startHz + l.spanHz + 0.1; k += kHzStep) {
      final x = l.xOf(k * 1000);
      if (x > p.left + 1 && x < p.right - 1) {
        canvas.drawLine(Offset(x, p.top), Offset(x, p.bottom), grid);
      }
      if (x < size.width - 36) {
        _text(canvas, _fmtK(k, kHzStep), Offset(x, p.bottom + 6), c.textDim,
            align: TextAlign.center, size: 10);
      }
    }
    _text(canvas, 'kHz', Offset(size.width - 8, p.bottom + 6), c.textFaint,
        align: TextAlign.right, size: 10);

    canvas.save();
    canvas.clipRect(p);

    // filter passband: soft violet column
    final s = shape(filter);
    final pb = Path()
      ..moveTo(l.xOf(loHz + s[0]), p.bottom)
      ..lineTo(l.xOf(loHz + s[1]), p.top)
      ..lineTo(l.xOf(loHz + s[2]), p.top)
      ..lineTo(l.xOf(loHz + s[3]), p.bottom)
      ..close();
    canvas.drawPath(
        pb,
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, p.top), Offset(0, p.bottom), [
            c.violet.withValues(alpha: 0.35),
            c.violet.withValues(alpha: 0.06),
          ]));

    // LO marker
    final xLo = l.xOf(loHz);
    canvas.drawLine(Offset(xLo, p.top), Offset(xLo, p.bottom), Paint()
      ..color = c.coral
      ..strokeWidth = 1.5);

    // spectrum: line with a gradient fill underneath
    final binHz = ReceiverController.fs / 1024;
    final first = math.max(0, (l.startHz / binHz).floor() - 1);
    final last = math.min(spectrum.length - 1, ((l.startHz + l.spanHz) / binHz).ceil() + 1);
    final trace = Path();
    for (var i = first; i <= last; i++) {
      final o = Offset(l.xOf(i * binHz), l.yOf(spectrum[i]));
      i == first ? trace.moveTo(o.dx, o.dy) : trace.lineTo(o.dx, o.dy);
    }
    final fill = Path.from(trace)
      ..lineTo(l.xOf(last * binHz), p.bottom)
      ..lineTo(l.xOf(first * binHz), p.bottom)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, p.top), Offset(0, p.bottom), [
            c.mint.withValues(alpha: 0.40),
            c.mint.withValues(alpha: 0.0),
          ]));
    canvas.drawPath(trace, Paint()
      ..color = c.mint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round);

    // VLF station markers: tick and call sign at the top, bright when received
    // (received stations get their label first; labels that do not fit in two rows are left out)
    final placed = <(VlfStation, double, int)>[];
    final order = [...stations]..sort((a, b) => a.onAir == b.onAir ? a.hz.compareTo(b.hz) : (a.onAir ? -1 : 1));
    final taken = <List<double>>[[], []];
    for (final st in order) {
      final x = l.xOf(st.hz);
      if (x < p.left || x > p.right) continue;
      final col = st.onAir ? c.amber : c.textFaint;
      canvas.drawLine(Offset(x, p.top), Offset(x, p.top + 6), Paint()
        ..color = col
        ..strokeWidth = 1.5);
      final w = _layout(st.call, col, 9).width + 6;
      for (var row = 0; row < 2; row++) {
        final free = taken[row].every((t) => (t - x).abs() >= w);
        if (free) {
          taken[row].add(x);
          placed.add((st, x, row));
          break;
        }
      }
    }
    for (final (st, x, row) in placed) {
      _text(canvas, st.call, Offset(x, p.top + 7 + row * 11), st.onAir ? c.amber : c.textFaint,
          align: TextAlign.center, size: 9);
    }

    canvas.restore();

    final wf = l.wf;
    if (wf != null) {
      canvas.save();
      canvas.clipRect(wf);
      canvas.drawRect(wf, Paint()..color = c.waterfallBg);
      final img = waterfall;
      if (img != null) {
        // map the plot's frequency range onto the full-width waterfall
        final hzPerPx = l.spanHz / p.width;
        final startHz = l.startHz - (p.left - wf.left) * hzPerPx;
        final spanHz = wf.width * hzPerPx;
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(startHz / binHz + 0.5, 0, spanHz / binHz, img.height.toDouble()),
          wf,
          Paint()..filterQuality = FilterQuality.low,
        );
      }
      final guide = Paint()
        ..color = c.violet.withValues(alpha: 0.8)
        ..strokeWidth = 1;
      for (final hz in [loHz + s[1], loHz + s[2]]) {
        _dashedV(canvas, l.xOf(hz), wf.top, wf.bottom, guide);
      }
      canvas.drawLine(Offset(xLo, wf.top), Offset(xLo, wf.bottom), Paint()
        ..color = c.coral.withValues(alpha: 0.7)
        ..strokeWidth = 1);
      canvas.restore();
    }

    if (overload) {
      final tp = _layout(tr('ÜBERSTEUERUNG', 'OVERLOAD'), Colors.white, 13, bold: true);
      final r = Rect.fromCenter(
          center: Offset(p.center.dx, p.top + 24), width: tp.width + 28, height: tp.height + 12);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(20)),
          Paint()..color = c.coral);
      tp.paint(canvas, Offset(r.left + 14, r.top + 6));
    }
  }

  static double _niceStep(double spanK, double width) {
    final maxLabels = width / 34;
    for (final s in [0.1, 0.2, 0.25, 0.5, 1.0, 2.0, 5.0]) {
      if (spanK / s <= maxLabels) return s;
    }
    return 10;
  }

  static String _fmtK(double k, double step) => step >= 1
      ? k.round().toString()
      : k.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  void _dashedV(Canvas c, double x, double y0, double y1, Paint paint) {
    for (var y = y0; y < y1; y += 6) {
      c.drawLine(Offset(x, y), Offset(x, math.min(y + 3, y1)), paint);
    }
  }

  TextPainter _layout(String s, Color color, double size, {bool bold = false}) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: bold ? 1.2 : 0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void _text(Canvas c, String s, Offset at, Color color,
      {TextAlign align = TextAlign.left, double anchorY = 0, double size = 11}) {
    final tp = _layout(s, color, size);
    final dx = switch (align) {
      TextAlign.right => at.dx - tp.width,
      TextAlign.center => at.dx - tp.width / 2,
      _ => at.dx,
    };
    tp.paint(c, Offset(dx, at.dy - tp.height * anchorY));
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter old) => true;
}
