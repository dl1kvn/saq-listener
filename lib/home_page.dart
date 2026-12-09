import 'package:flutter/material.dart';

import 'receiver.dart';
import 'spectrum_view.dart';
import 'main.dart';
import 'texts.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final rx = ReceiverController();
  static const _spans = [19000.0, 9500.0, 4750.0, 2375.0];
  int _spanIdx = 0;

  @override
  void initState() {
    super.initState();
    rx.init();
    rx.addListener(_onRx);
  }

  String? _shownError;

  void _onRx() {
    final err = rx.error;
    if (err != null && err != _shownError && mounted) {
      _shownError = err;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err)));
      rx.clearError();
      _shownError = null;
    }
  }

  @override
  void dispose() {
    rx.removeListener(_onRx);
    rx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ListenableBuilder(
      listenable: rx,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShaderMask(
                shaderCallback: (r) => c.accent.createShader(r),
                child: const Text('SAQ Listener',
                    style: TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
              Text('VLF-Empfänger · 5–24 kHz',
                  style: TextStyle(fontSize: 12, color: c.textDim, fontWeight: FontWeight.w500)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Frequenzbereich zoomen',
              icon: Icon(_spanIdx == 0 ? Icons.zoom_in_rounded : Icons.zoom_out_rounded),
              onPressed: () => setState(() => _spanIdx = (_spanIdx + 1) % _spans.length),
            ),
            IconButton(
              tooltip: dark ? 'Heller Modus' : 'Dunkler Modus',
              icon: Icon(dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
              onPressed: toggleThemeMode,
            ),
            IconButton(
              tooltip: 'Audio-Ein-/Ausgang',
              icon: const Icon(Icons.tune_rounded),
              onPressed: _showInputSettings,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) => switch (v) {
                'help' => _showText('Bedienung', helpText),
                'antenna' => rx.openInfo('antenne.html', dark: dark),
                'about' => _showText('Über SAQ Listener', aboutText),
                'cpu' => rx.setShowCpuLoad(!rx.showCpuLoad),
                'wf' => rx.setShowWaterfall(!rx.showWaterfall),
                'test' => rx.setTestSignal(!rx.testSignal),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'help', child: Text('Hilfe')),
                const PopupMenuItem(value: 'antenna', child: Text('Antenne anschließen')),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                    value: 'wf', checked: rx.showWaterfall, child: const Text('Wasserfall')),
                CheckedPopupMenuItem(
                    value: 'test',
                    checked: rx.testSignal,
                    child: const Text('Testsignal (VVV DE SAQ)')),
                CheckedPopupMenuItem(
                    value: 'cpu', checked: rx.showCpuLoad, child: const Text('DSP-Last anzeigen')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'about', child: Text('Über')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: OrientationBuilder(builder: (context, o) {
            final spectrum = AppCard(
              padding: const EdgeInsets.only(top: 4),
              child: SpectrumView(rx: rx, spanHz: _spans[_spanIdx]),
            );
            final header = _FreqHeader(rx: rx);
            final decoder = _DecoderPanel(rx: rx);
            final controls = _Controls(rx: rx);
            if (o == Orientation.landscape) {
              return Row(children: [
                Expanded(flex: 3, child: Column(children: [header, Expanded(child: spectrum)])),
                SizedBox(
                    width: 360,
                    child: SingleChildScrollView(child: Column(children: [decoder, controls]))),
              ]);
            }
            return Column(children: [
              header,
              Expanded(child: spectrum),
              decoder,
              controls,
            ]);
          }),
        ),
      ),
    );
  }

  void _showText(String title, String text) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(text)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _showInputSettings() async {
    final devices = await rx.inputDevices();
    final unprocessed = await rx.unprocessedSupported();
    final routed = await rx.routedOutput();
    if (!mounted) return;
    var src = rx.source;
    int? dev = rx.deviceId;
    var out = rx.output;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Audio-Ein- und Ausgang'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Gerät', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<int?>(
                  groupValue: dev,
                  onChanged: (v) => setD(() => dev = v),
                  child: Column(children: [
                    const RadioListTile<int?>(value: null, title: Text('Automatisch'), dense: true),
                    for (final d in devices)
                      RadioListTile<int?>(value: d.id, title: Text(d.name), dense: true),
                  ]),
                ),
                const SizedBox(height: 8),
                const Text('Signalverarbeitung', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<InputSource>(
                  groupValue: src,
                  onChanged: (v) => setD(() => src = v!),
                  child: Column(children: [
                    for (final s in InputSource.values)
                      RadioListTile<InputSource>(
                        value: s,
                        title: Text(s.label),
                        subtitle: s == InputSource.unprocessed && !unprocessed
                            ? const Text('Vom Gerät nicht unterstützt – nutzt Spracherkennung')
                            : null,
                        dense: true,
                      ),
                  ]),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Für VLF-Empfang sollte der Eingang möglichst unbearbeitet sein '
                    '(keine Rauschunterdrückung, kein AGC, kein Tiefpass).',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Ausgang', style: TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<String>(
                  groupValue: out,
                  onChanged: (v) => setD(() => out = v!),
                  child: const Column(children: [
                    RadioListTile<String>(value: 'auto', title: Text('Automatisch'), dense: true),
                    RadioListTile<String>(
                      value: 'speaker',
                      title: Text('Lautsprecher'),
                      subtitle: Text('auch wenn ein Kabel an der Klinke steckt'),
                      dense: true,
                    ),
                    RadioListTile<String>(value: 'jack', title: Text('Klinke'), dense: true),
                  ]),
                ),
                if (routed.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Ton läuft gerade über: $routed',
                        style: TextStyle(fontSize: 12, color: Palette.of(ctx).textDim)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (out != rx.output) rx.setOutput(out);
                rx.setInput(src, dev);
              },
              child: const Text('Übernehmen'),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtHz(double hz) {
  final s = hz.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

/// Large frequency readout with status and small info chips.
class _FreqHeader extends StatelessWidget {
  const _FreqHeader({required this.rx});
  final ReceiverController rx;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final khz = (rx.rxHz / 1000).toStringAsFixed(3).replaceAll('.', ',');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(khz,
                  style: TextStyle(
                    fontSize: 40,
                    height: 1.0,
                    fontWeight: FontWeight.w300,
                    color: c.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 4),
                child: Text('kHz',
                    style: TextStyle(fontSize: 16, color: c.textDim, fontWeight: FontWeight.w500)),
              ),
              const Spacer(),
              _LivePill(running: rx.running),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _Chip(color: c.coral, label: 'LO ${_fmtHz(rx.loHz)} Hz'),
            _Chip(color: c.violet, label: 'BW ${rx.filter.widthHz} Hz'),
            _Chip(
                color: rx.muted ? c.textFaint : c.amber,
                label: rx.muted ? 'stumm' : 'Gain +${rx.gainStep * 10} dB'),
            if (rx.testSignal) _Chip(color: c.amber, label: 'Testsignal', filled: true),
            if (rx.overload) _Chip(color: c.coral, label: 'Übersteuerung', filled: true),
            if (rx.showCpuLoad)
              _Chip(color: c.textDim, label: 'DSP ${(rx.cpuLoad * 100).toStringAsFixed(1)} %'),
          ]),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.color, required this.label, this.filled = false});
  final Color color;
  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.18) : c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: filled ? color.withValues(alpha: 0.5) : c.outline),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 12,
                color: c.text,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()])),
      ]),
    );
  }
}

/// "LIVE" with a pulsing dot while receiving.
class _LivePill extends StatefulWidget {
  const _LivePill({required this.running});
  final bool running;

  @override
  State<_LivePill> createState() => _LivePillState();
}

class _LivePillState extends State<_LivePill> with SingleTickerProviderStateMixin {
  late final AnimationController _a =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    if (widget.running) _a.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_LivePill old) {
    super.didUpdateWidget(old);
    if (widget.running && !_a.isAnimating) _a.repeat(reverse: true);
    if (!widget.running && _a.isAnimating) _a.stop();
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final on = widget.running;
    final color = on ? c.mint : c.textFaint;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        FadeTransition(
          opacity: on ? Tween(begin: 0.3, end: 1.0).animate(_a) : const AlwaysStoppedAnimation(1),
          child: Container(
              width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
        const SizedBox(width: 6),
        Text(on ? 'LIVE' : 'BEREIT',
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: color)),
      ]),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.rx});
  final ReceiverController rx;

  Future<void> _tuneSaq(BuildContext context) async {
    final hz = await rx.tuneSaq();
    if (!context.mounted) return;
    final msg = !rx.running
        ? 'Auf SAQ 17,2 kHz gestellt (Empfang starten, um den Träger zu suchen)'
        : hz == null
            ? 'Kein SAQ-Träger gefunden – auf 17,2 kHz gestellt'
            : 'SAQ-Träger bei ${(hz / 1000).toStringAsFixed(3).replaceAll('.', ',')} kHz eingestellt';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
  }

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    Widget step(String label, double delta) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Material(
              color: c.surfaceHi,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => rx.qsy(delta),
                child: SizedBox(
                  height: 38,
                  child: Center(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
                  ),
                ),
              ),
            ),
          ),
        );

    Widget round(IconData icon, VoidCallback? onTap, {Color? color, String? tooltip}) => IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: c.surfaceHi,
            foregroundColor: color ?? c.text,
            fixedSize: const Size(40, 40),
            minimumSize: const Size(40, 40),
          ),
          icon: Icon(icon, size: 20),
        );

    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            step('−1k', -1000),
            step('−100', -100),
            step('−10', -10),
            step('−1', -1),
            step('+1', 1),
            step('+10', 10),
            step('+100', 100),
            step('+1k', 1000),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<FilterBw>(
              segments: [
                for (final f in FilterBw.values)
                  ButtonSegment(value: f, label: Text('${f.widthHz} Hz')),
              ],
              selected: {rx.filter},
              showSelectedIcon: false,
              onSelectionChanged: (s) => rx.setFilter(s.first),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            round(rx.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, rx.toggleMute,
                color: rx.muted ? c.coral : c.amber,
                tooltip: rx.muted ? 'Ausgang einschalten' : 'Ausgang stummschalten'),
            const SizedBox(width: 6),
            round(Icons.remove_rounded, rx.gainStep > 0 ? () => rx.changeGain(-1) : null),
            SizedBox(
              width: 58,
              child: Text('+${rx.gainStep * 10} dB',
                  textAlign: TextAlign.center,
                  softWrap: false,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: rx.muted ? c.textFaint : c.text)),
            ),
            round(Icons.add_rounded,
                rx.gainStep < ReceiverController.maxGainStep ? () => rx.changeGain(1) : null),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _tuneSaq(context),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  foregroundColor: c.mint,
                  side: BorderSide(color: c.mint.withValues(alpha: 0.6)),
                ),
                icon: const Icon(Icons.my_location_rounded, size: 18),
                label: const FittedBox(child: Text('Tune SAQ')),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          _StartButton(rx: rx),
        ],
      ),
    );
  }
}

/// Wide start/stop button: gradient when idle, coral while receiving.
class _StartButton extends StatelessWidget {
  const _StartButton({required this.rx});
  final ReceiverController rx;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final on = rx.running;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: on ? null : c.accent,
        color: on ? c.coral : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: rx.toggle,
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Text(on ? 'Stopp' : 'Empfang starten',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// CW decoder (DeepCW): on/off, status, decoded text.
class _DecoderPanel extends StatelessWidget {
  const _DecoderPanel({required this.rx});
  final ReceiverController rx;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final state = rx.decoderState;
    final status = switch (state) {
      'loading' => 'lädt Modell …',
      'on' => rx.running ? 'Ton ${rx.pitchHz.round()} Hz' : 'bereit, Empfang starten',
      'off' => 'aus',
      _ => state.replaceFirst('error: ', 'Fehler: '),
    };
    return AppCard(
      glow: rx.decoderOn,
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.graphic_eq_rounded, size: 18, color: rx.decoderOn ? c.mint : c.textDim),
            const SizedBox(width: 8),
            Text('CW-Decoder',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.text)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(status,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, color: state.startsWith('error') ? c.coral : c.textDim)),
            ),
            IconButton(
              tooltip: 'Text löschen',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
              color: c.textDim,
              onPressed: rx.cwText.isEmpty ? null : rx.clearCw,
            ),
            Switch(
              value: rx.decoderOn,
              onChanged: rx.setDecoder,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ]),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: SingleChildScrollView(
              reverse: true,
              child: Text(
                rx.cwText.isEmpty
                    ? (rx.decoderOn ? '…' : 'Einschalten, um SAQ mitzulesen')
                    : rx.cwText,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 16,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: rx.cwText.isEmpty ? c.textFaint : c.cwText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
