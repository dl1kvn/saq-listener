import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'receiver.dart';
import 'spectrum_view.dart';
import 'l10n.dart';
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
      listenable: Listenable.merge([rx, appLang]),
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
              Text(tr('VLF-Empfänger · 5–24 kHz', 'VLF receiver · 5–24 kHz'),
                  style: TextStyle(fontSize: 12, color: c.textDim, fontWeight: FontWeight.w500)),
            ],
          ),
          actions: [
            const _LangSwitch(),
            IconButton(
              tooltip: dark ? tr('Heller Modus', 'Light mode') : tr('Dunkler Modus', 'Dark mode'),
              icon: Icon(dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
              onPressed: toggleThemeMode,
            ),
            IconButton(
              tooltip: tr('Audio-Ein-/Ausgang', 'Audio input/output'),
              icon: const Icon(Icons.tune_rounded),
              onPressed: _showInputSettings,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) => switch (v) {
                'help' => _showText(tr('Bedienung', 'Help'), helpFor(appLang.value)),
                'antenna' => rx.openInfo(isDe ? 'antenne.html' : isSv ? 'antenn_sv.html' : 'antenna_en.html', dark: dark),
                'about' => _showText(tr('Über SAQ Listener', 'About SAQ Listener'), aboutFor(appLang.value)),
                'cpu' => rx.setShowCpuLoad(!rx.showCpuLoad),
                'wf' => rx.setShowWaterfall(!rx.showWaterfall),
                'test' => rx.setTestSignal(!rx.testSignal),
                _ => null,
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'help', child: Text(tr('Hilfe', 'Help'))),
                PopupMenuItem(value: 'antenna', child: Text(tr('Antenne anschließen', 'Connecting an antenna'))),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                    value: 'wf', checked: rx.showWaterfall, child: Text(tr('Wasserfall', 'Waterfall'))),
                CheckedPopupMenuItem(
                    value: 'test',
                    checked: rx.testSignal,
                    child: Text(tr('Testsignal (VVV DE SAQ)', 'Test signal (VVV DE SAQ)'))),
                CheckedPopupMenuItem(
                    value: 'cpu', checked: rx.showCpuLoad, child: Text(tr('DSP-Last anzeigen', 'Show DSP load'))),
                const PopupMenuDivider(),
                PopupMenuItem(value: 'about', child: Text(tr('Über', 'About'))),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: OrientationBuilder(builder: (context, o) {
            final spectrum = AppCard(
              padding: const EdgeInsets.only(top: 4),
              child: Stack(children: [
                Positioned.fill(child: SpectrumView(rx: rx, spanHz: _spans[_spanIdx])),
                Positioned(
                  top: 6,
                  right: 6,
                  child: IconButton(
                    tooltip: tr('Frequenzbereich zoomen', 'Zoom frequency range'),
                    visualDensity: VisualDensity.compact,
                    style: IconButton.styleFrom(
                      backgroundColor: c.surfaceHi.withValues(alpha: 0.85),
                      foregroundColor: c.text,
                    ),
                    icon: Icon(
                        _spanIdx == 0 ? Icons.zoom_in_rounded : Icons.zoom_out_rounded, size: 20),
                    onPressed: () => setState(() => _spanIdx = (_spanIdx + 1) % _spans.length),
                  ),
                ),
              ]),
            );
            final header = _FreqHeader(rx: rx);
            final Widget decoder = kIsWeb ? const SizedBox.shrink() : _DecoderPanel(rx: rx);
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
    // Windows knows only raw capture or its default processing, and always
    // plays on the default output.
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final linux = kIsWeb || defaultTargetPlatform == TargetPlatform.linux;
    final sources = linux
        ? const [InputSource.unprocessed]
        : windows
            ? const [InputSource.unprocessed, InputSource.mic]
            : InputSource.values;
    var src = sources.contains(rx.source) ? rx.source : InputSource.unprocessed;
    int? dev = rx.deviceId;
    var out = rx.output;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('Audio-Ein- und Ausgang', 'Audio input and output')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Gerät', 'Device'), style: const TextStyle(fontWeight: FontWeight.bold)),
                RadioGroup<int?>(
                  groupValue: dev,
                  onChanged: (v) => setD(() => dev = v),
                  child: Column(children: [
                    RadioListTile<int?>(value: null, title: Text(tr('Automatisch', 'Automatic')), dense: true),
                    for (final d in devices)
                      RadioListTile<int?>(value: d.id, title: Text(d.name), dense: true),
                  ]),
                ),
                const SizedBox(height: 8),
                if (!linux) ...[
                  Text(tr('Signalverarbeitung', 'Signal processing'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  RadioGroup<InputSource>(
                    groupValue: src,
                    onChanged: (v) => setD(() => src = v!),
                    child: Column(children: [
                      for (final s in sources)
                        RadioListTile<InputSource>(
                          value: s,
                          title: Text(windows && s == InputSource.mic
                              ? tr('Standard (mit Windows-Effekten)', 'Default (with Windows effects)')
                              : s.label),
                          subtitle: s == InputSource.unprocessed && !unprocessed
                              ? Text(windows
                                  ? tr('Vom Standard-Eingang nicht unterstützt – nutzt die Standard-Verarbeitung',
                                      'Not supported by the default input – uses the default processing')
                                  : tr('Vom Gerät nicht unterstützt – nutzt Spracherkennung', 'Not supported by this device – uses voice recognition'))
                              : null,
                          dense: true,
                        ),
                    ]),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr('Für VLF-Empfang sollte der Eingang möglichst unbearbeitet sein '
                        '(keine Rauschunterdrückung, kein AGC, kein Tiefpass).',
                        'For VLF reception the input should be as unprocessed as possible '
                        '(no noise suppression, no AGC, no low-pass).'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                if (!windows && !linux) ...[
                  Text(tr('Ausgang', 'Output'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  RadioGroup<String>(
                    groupValue: out,
                    onChanged: (v) => setD(() => out = v!),
                    child: Column(children: [
                      RadioListTile<String>(value: 'auto', title: Text(tr('Automatisch', 'Automatic')), dense: true),
                      RadioListTile<String>(
                        value: 'speaker',
                        title: Text(tr('Lautsprecher', 'Speaker')),
                        subtitle: Text(tr('auch wenn ein Kabel an der Klinke steckt', 'even with a cable in the jack')),
                        dense: true,
                      ),
                      RadioListTile<String>(value: 'jack', title: Text(tr('Klinke', 'Jack')), dense: true),
                    ]),
                  ),
                ],
                if (routed.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(tr('Ton läuft gerade über: $routed', 'Audio currently plays on: $routed',
                            'Ljudet spelas just nu på: $routed'),
                        style: TextStyle(fontSize: 12, color: Palette.of(ctx).textDim)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Abbrechen', 'Cancel'))),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (out != rx.output) rx.setOutput(out);
                rx.setInput(src, dev);
              },
              child: Text(tr('Übernehmen', 'Apply')),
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

/// EN | DE | SV, all always visible, the active one highlighted. Listens to
/// appLang itself: the widget is const, so a rebuild of the page skips it.
class _LangSwitch extends StatelessWidget {
  const _LangSwitch();

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    Widget seg(String code) {
      final on = appLang.value == code;
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: on ? null : () => setLang(code),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: on ? c.mint : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(code.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: on ? Theme.of(context).colorScheme.onPrimary : c.textDim,
              )),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.outline),
      ),
      child: ValueListenableBuilder<String>(
        valueListenable: appLang,
        builder: (context, lang, child) =>
            Row(mainAxisSize: MainAxisSize.min, children: [for (final l in appLangs) seg(l)]),
      ),
    );
  }
}

/// Large frequency readout with status and small info chips.
class _FreqHeader extends StatelessWidget {
  const _FreqHeader({required this.rx});
  final ReceiverController rx;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    final khz = fmtKhz(rx.rxHz);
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
                label: rx.muted ? tr('stumm', 'muted') : 'Gain +${rx.gainStep * 10} dB'),
            if (rx.testSignal) _Chip(color: c.amber, label: tr('Testsignal', 'Test signal'), filled: true),
            if (rx.overload) _Chip(color: c.coral, label: tr('Übersteuerung', 'Overload'), filled: true),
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
        Text(on ? 'LIVE' : tr('BEREIT', 'READY'),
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
        ? tr('Auf SAQ 17,2 kHz gestellt (Empfang starten, um den Träger zu suchen)',
            'Tuned to SAQ 17.2 kHz (start reception to search for the carrier)')
        : hz == null
            ? tr('Kein SAQ-Träger gefunden – auf 17,2 kHz gestellt',
                'No SAQ carrier found – tuned to 17.2 kHz')
            : tr('SAQ-Träger bei ${fmtKhz(hz)} kHz eingestellt',
                'Tuned to SAQ carrier at ${fmtKhz(hz)} kHz',
                'Inställd på SAQ-bärvågen vid ${fmtKhz(hz)} kHz');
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
                tooltip: rx.muted
                    ? tr('Ausgang einschalten', 'Unmute output')
                    : tr('Ausgang stummschalten', 'Mute output')),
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
              Text(on ? tr('Stopp', 'Stop') : tr('Empfang starten', 'Start reception'),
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
      'loading' => tr('lädt Modell …', 'loading model …'),
      'on' => rx.running
          ? tr('Ton ${rx.pitchHz.round()} Hz', 'tone ${rx.pitchHz.round()} Hz', 'ton ${rx.pitchHz.round()} Hz')
          : tr('bereit, Empfang starten', 'ready, start reception'),
      'off' => tr('aus', 'off'),
      _ => state.replaceFirst('error: ', tr('Fehler: ', 'Error: ')),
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
            Text(tr('CW-Decoder', 'CW decoder'),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.text)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(status,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, color: state.startsWith('error') ? c.coral : c.textDim)),
            ),
            IconButton(
              tooltip: tr('Text löschen', 'Clear text'),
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
                    ? (rx.decoderOn ? '…' : tr('Einschalten, um SAQ mitzulesen', 'Switch on to copy SAQ'))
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
