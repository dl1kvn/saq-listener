import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'l10n.dart';
import 'receiver.dart';
import 'theme.dart';

/// VLF station monitor: which known transmitters are received, how strong, and since when.
class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key, required this.rx});
  final ReceiverController rx;

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  static const _sparkPoints = 360; // 1 h at 10 s per point
  List<VlfStation> _stations = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = await widget.rx.monitor(points: _sparkPoints);
    if (mounted) setState(() => _stations = s);
  }

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.rx, appLang]),
      builder: (context, _) {
        final onAir = _stations.where((s) => s.onAir).length;
        return Scaffold(
          appBar: AppBar(title: Text(tr('VLF-Sender', 'VLF stations'))),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    tr(
                        'Die Militärsender auf VLF senden verschlüsselt (MSK, 200 Baud). Die App zeigt, '
                            'welche gerade empfangen werden und wie stark (Signal/Rauschen). Verlauf: letzte Stunde.',
                        'The military VLF stations transmit encrypted data (MSK, 200 baud). The app shows '
                            'which of them are received right now and how strongly (signal/noise). Trace: last hour.'),
                    style: TextStyle(color: c.textDim, fontSize: 13, height: 1.35),
                  ),
                ),
                if (!widget.rx.running)
                  AppCard(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Row(children: [
                      Icon(Icons.info_outline_rounded, color: c.amber),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('Empfänger ist aus. Starte ihn, um die Sender zu messen.',
                            'The receiver is off. Start it to measure the stations.')),
                      ),
                    ]),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      tr('$onAir von ${_stations.length} Sendern empfangen',
                          '$onAir of ${_stations.length} stations received'),
                      style: TextStyle(color: c.mint, fontWeight: FontWeight.w600),
                    ),
                  ),
                for (final (i, st) in _stations.indexed)
                  _StationRow(st: st, onTap: () => _showDetail(i)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showDetail(int index) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StationDetail(rx: widget.rx, index: index),
    );
  }
}

String _snrText(double snr) => snr.isNaN ? '–' : '${snr.round()} dB';

class _StationRow extends StatelessWidget {
  const _StationRow({required this.st, required this.onTap});
  final VlfStation st;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: st.onAir ? c.mint.withValues(alpha: 0.5) : c.outline),
            ),
            child: Row(children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: st.onAir ? c.mint : c.textFaint,
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 150,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(
                        text: st.call,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.text)),
                    TextSpan(
                        text: '  ${fmtKhz(st.hz)} kHz',
                        style: TextStyle(color: c.textDim, fontSize: 13)),
                  ])),
                  Text(st.site,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textDim, fontSize: 12)),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: CustomPaint(painter: SnrChart(st.history, c, detailed: false)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 52,
                child: Text(_snrText(st.snr),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: st.onAir ? c.mint : c.textDim,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _StationDetail extends StatefulWidget {
  const _StationDetail({required this.rx, required this.index});
  final ReceiverController rx;
  final int index;

  @override
  State<_StationDetail> createState() => _StationDetailState();
}

class _StationDetailState extends State<_StationDetail> {
  static const _ranges = [1, 6, 24]; // hours
  int _hours = 1;
  VlfStation? _st;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await widget.rx.monitor(points: _hours * 360, only: widget.index);
    if (mounted && widget.index < l.length) setState(() => _st = l[widget.index]);
  }

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final st = _st;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: st == null
            ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${st.call}  ${fmtKhz(st.hz)} kHz',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.text)),
                      Text(st.site, style: TextStyle(color: c.textDim)),
                    ]),
                  ),
                  Text(_snrText(st.snr),
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: st.onAir ? c.mint : c.textDim)),
                ]),
                const SizedBox(height: 14),
                SegmentedButton<int>(
                  segments: [
                    for (final h in _ranges) ButtonSegment(value: h, label: Text('$h h')),
                  ],
                  selected: {_hours},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) {
                    setState(() => _hours = s.first);
                    _load();
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 200,
                  width: double.infinity,
                  child: CustomPaint(painter: SnrChart(st.history, c, detailed: true, hours: _hours)),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('Signal/Rauschen in dB, ein Punkt pro 10 s. Gestrichelt: Empfangsschwelle 6 dB. '
                      'Der Verlauf bleibt erhalten, solange die App läuft.',
                      'Signal/noise in dB, one point per 10 s. Dashed: reception threshold 6 dB. '
                      'The history is kept while the app is running.'),
                  style: TextStyle(color: c.textDim, fontSize: 12),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.my_location_rounded),
                    label: Text(tr('Abstimmen und anhören', 'Tune and listen')),
                    onPressed: () {
                      widget.rx.centreOn(st.hz);
                      Navigator.of(context)
                        ..pop()
                        ..pop();
                    },
                  ),
                ),
              ]),
      ),
    );
  }
}

/// SNR history as a line; [detailed] adds a dB scale, time labels and the threshold.
class SnrChart extends CustomPainter {
  SnrChart(this.history, this.c, {required this.detailed, this.hours = 1});
  final Float32List history;
  final Palette c;
  final bool detailed;
  final int hours;

  static const double _minDb = -10;

  @override
  void paint(Canvas canvas, Size size) {
    var maxDb = 30.0;
    for (final v in history) {
      if (!v.isNaN) maxDb = math.max(maxDb, v + 5);
    }
    final left = detailed ? 34.0 : 0.0;
    final bottom = detailed ? size.height - 18 : size.height;
    final w = size.width - left;
    double y(double db) => bottom - (db.clamp(_minDb, maxDb) - _minDb) / (maxDb - _minDb) * bottom;

    if (detailed) {
      final grid = Paint()
        ..color = c.grid
        ..strokeWidth = 1;
      final step = maxDb > 60 ? 20 : 10;
      for (var db = 0; db <= maxDb; db += step) {
        canvas.drawLine(Offset(left, y(db.toDouble())), Offset(size.width, y(db.toDouble())), grid);
        _label(canvas, '$db', Offset(left - 6, y(db.toDouble())), alignRight: true);
      }
      final th = Paint()
        ..color = c.amber.withValues(alpha: 0.8)
        ..strokeWidth = 1;
      for (var x = left; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y(6)), Offset(math.min(x + 4, size.width), y(6)), th);
      }
      for (var k = 0; k <= 4; k++) {
        final x = left + w * k / 4;
        final mins = hours * 60 * (4 - k) ~/ 4;
        final t = k == 4
            ? tr('jetzt', 'now')
            : mins >= 60
                ? '−${(mins / 60).toStringAsFixed(mins % 60 == 0 ? 0 : 1)} h'
                : '−$mins min';
        _label(canvas, t, Offset(x, size.height - 8), center: true);
      }
    } else {
      canvas.drawLine(
          Offset(0, y(6)), Offset(size.width, y(6)), Paint()..color = c.outline.withValues(alpha: 0.6));
    }

    if (history.isEmpty) return;
    final n = history.length;
    final line = Paint()
      ..color = c.mint
      ..style = PaintingStyle.stroke
      ..strokeWidth = detailed ? 1.6 : 1.3
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    var open = false;
    for (var i = 0; i < n; i++) {
      final v = history[i];
      if (v.isNaN) {
        open = false;
        continue;
      }
      final x = left + (n == 1 ? w : w * i / (n - 1));
      if (open) {
        path.lineTo(x, y(v));
      } else {
        path.moveTo(x, y(v));
        open = true;
      }
    }
    canvas.drawPath(path, line);
  }

  void _label(Canvas canvas, String s, Offset at, {bool alignRight = false, bool center = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: c.textDim, fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = alignRight ? at.dx - tp.width : (center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(canvas, Offset(dx.clamp(0, double.infinity), at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant SnrChart old) => true;
}
