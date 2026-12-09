import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'waterfall.dart';

/// Filter bandwidths, index-compatible with the native DSP (0-1-2).
enum FilterBw {
  narrow(300, 700, 23000),
  medium(1000, 700, 22650),
  wide(2400, 1500, 21150);

  const FilterBw(this.widthHz, this.centerHz, this.maxLoHz);

  /// Passband width.
  final int widthHz;

  /// Passband centre above the LO (audio pitch).
  final int centerHz;

  /// Highest permitted LO frequency for this filter.
  final double maxLoHz;
}

enum InputSource {
  unprocessed('unprocessed', 'Unbearbeitet (empfohlen)', 'Unprocessed (recommended)'),
  voiceRecognition('voice_recognition', 'Spracherkennung', 'Voice recognition'),
  mic('mic', 'Mikrofon (Standard)', 'Microphone (default)'),
  camcorder('camcorder', 'Camcorder', 'Camcorder');

  const InputSource(this.id, this.labelDe, this.labelEn);
  final String id;
  final String labelDe;
  final String labelEn;
  String get label => tr(labelDe, labelEn);
}

/// A VLF transmitter watched by the native station monitor (StationMonitor.kt).
class VlfStation {
  VlfStation.fromMap(Map m)
      : call = m['call'] as String,
        hz = (m['hz'] as num).toDouble(),
        site = m['site'] as String,
        snr = (m['snr'] as num).toDouble(),
        onAir = m['onAir'] as bool,
        history = m['history'] as Float32List;
  final String call;
  final double hz;
  final String site;

  /// Current SNR in dB, NaN while the receiver is off.
  final double snr;
  final bool onAir;

  /// SNR history, one point per 10 s, oldest first; NaN where nothing was received.
  final Float32List history;
}

class InputDevice {
  const InputDevice(this.id, this.name);
  final int id;
  final String name;
}

/// Talks to the native audio/DSP engine (android/.../MainActivity.kt).
class ReceiverController extends ChangeNotifier {
  static const _control = MethodChannel('saqrx/control');
  static const _events = EventChannel('saqrx/spectrum');

  static const double fs = 48000;

  /// Lowest displayed / tunable frequency.
  static const double minHz = 5000;
  static const int bins = 513;
  static const double saqLo = 16500;
  static const int maxGainStep = 5;

  double loHz = saqLo;
  FilterBw filter = FilterBw.medium;
  int gainStep = 2;
  bool muted = false;
  bool running = false;
  bool overload = false;
  double cpuLoad = 0;
  String? error;
  InputSource source = InputSource.unprocessed;
  int? deviceId;
  bool showCpuLoad = false;
  bool showWaterfall = true;
  bool testSignal = false;
  bool showStations = true;

  /// VLF stations with their current state (no history), refreshed every 2 s.
  List<VlfStation> stations = const [];
  Timer? _stationTimer;

  /// Audio output: auto, speaker or jack.
  String output = 'auto';

  /// CW decoder: off, loading, on or "error: …".
  String decoderState = 'off';
  double pitchHz = 0;
  String cwText = '';
  static const int _maxCwText = 4000;

  late final Waterfall waterfall = Waterfall(onImage: notifyListeners);

  Float32List spectrum = Float32List(bins)..fillRange(0, bins, -200);

  StreamSubscription<dynamic>? _sub;
  DateTime _overloadUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void init() {
    _sub = _events.receiveBroadcastStream().listen(_onFrame);
    _call('getState');
    refreshStations();
    _stationTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (running || stations.any((s) => s.onAir)) refreshStations();
    });
    _loadInput();
  }

  Future<void> _loadInput() async {
    final m = await _control.invokeMapMethod<String, Object?>('savedInput');
    if (m == null) return;
    source = InputSource.values.firstWhere((s) => s.id == m['source'],
        orElse: () => InputSource.unprocessed);
    deviceId = m['device'] as int?;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _stationTimer?.cancel();
    super.dispose();
  }

  void _onFrame(dynamic event) {
    final m = event as Map;
    spectrum = m['spectrum'] as Float32List;
    final now = DateTime.now();
    if (m['overload'] == true) {
      _overloadUntil = now.add(const Duration(milliseconds: 300));
    }
    overload = now.isBefore(_overloadUntil);
    cpuLoad = (m['cpu'] as num).toDouble();
    final cw = m['cw'] as String? ?? '';
    if (cw.isNotEmpty) {
      cwText += cw;
      if (cwText.length > _maxCwText) cwText = cwText.substring(cwText.length - _maxCwText);
    }
    decoderState = m['decoder'] as String? ?? 'off';
    pitchHz = (m['pitch'] as num?)?.toDouble() ?? 0;
    final wasRunning = running;
    running = m['running'] as bool;
    if (wasRunning && !running && m['error'] != null) {
      error = '${tr('Audio gestoppt: ', 'Audio stopped: ')}${m['error']}';
    }
    if (running && showWaterfall) waterfall.addRow(spectrum);
    notifyListeners();
  }

  void _apply(Object? state) {
    if (state is! Map) return;
    loHz = (state['lo'] as num).toDouble();
    filter = FilterBw.values[state['bw'] as int];
    gainStep = state['gain'] as int;
    muted = state['muted'] as bool;
    running = state['running'] as bool;
    testSignal = state['test'] as bool? ?? false;
    output = state['output'] as String? ?? 'auto';
    notifyListeners();
  }

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    _apply(await _control.invokeMethod<Object?>(method, args));
  }

  /// Audio frequency in the passband centre = actually received RF frequency.
  double get rxHz => loHz + filter.centerHz;

  Future<void> start() async {
    error = null;
    try {
      await _call('start', {'source': source.id, 'device': deviceId});
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    await _control.invokeMethod<void>('stop');
    running = false;
    notifyListeners();
  }

  Future<void> toggle() => running ? stop() : start();

  /// Restart with new input settings if currently running.
  Future<void> setInput(InputSource src, int? device) async {
    source = src;
    deviceId = device;
    notifyListeners();
    _control.invokeMethod<void>('saveInput', {'source': src.id, 'device': device});
    if (running) {
      await stop();
      await start();
    }
  }

  void setLo(double hz) {
    // Optimistic local update for smooth dragging; native clamps & confirms.
    loHz = hz.clamp(minHz, filter.maxLoHz).toDouble();
    notifyListeners();
    _call('setLo', {'hz': hz});
  }

  void qsy(double deltaHz) => setLo(loHz + deltaHz);

  /// Put the passband centre on [hz].
  void centreOn(double hz) => setLo((hz - filter.centerHz).roundToDouble());

  void setFilter(FilterBw bw) => _call('setFilter', {'bw': bw.index});

  void changeGain(int delta) =>
      _call('setGain', {'step': (gainStep + delta).clamp(0, maxGainStep)});

  void toggleMute() => _call('setMuted', {'muted': !muted});

  /// SAQ nominal 17.2 kHz. Sound card clocks are often a little off, so look for
  /// the strongest carrier within ±300 Hz of 17.2 kHz and centre the passband on it.
  /// Returns the frequency tuned to, or null if no clear carrier was found
  /// (then the default tuning is used).
  Future<double?> tuneSaq() async {
    await _call('saqDefaults');
    if (!running) return null;
    const binHz = fs / 1024;
    final first = ((17200 - 300) / binHz).floor();
    final last = ((17200 + 300) / binHz).ceil();
    var best = first;
    for (var i = first; i <= last; i++) {
      if (spectrum[i] > spectrum[best]) best = i;
    }
    // noise floor: median of 15.6 .. 18.8 kHz
    final around = spectrum.sublist((15600 / binHz).floor(), (18800 / binHz).ceil()).toList()
      ..sort();
    final median = around[around.length ~/ 2];
    if (spectrum[best] - median < 12 || best == first || best == last) return null;
    final a = spectrum[best - 1], b = spectrum[best], c = spectrum[best + 1];
    final den = a - 2 * b + c;
    final frac = den.abs() < 1e-6 ? 0.0 : (0.5 * (a - c) / den).clamp(-0.5, 0.5);
    final hz = (best + frac) * binHz;
    centreOn(hz);
    return hz.roundToDouble();
  }

  bool get decoderOn => decoderState == 'on' || decoderState == 'loading';

  void setDecoder(bool on) => _call('setDecoder', {'on': on});

  void setTestSignal(bool on) => _call('setTestSignal', {'on': on});

  void clearCw() {
    cwText = '';
    notifyListeners();
  }

  void setShowWaterfall(bool v) {
    showWaterfall = v;
    if (!v) waterfall.clear();
    notifyListeners();
  }

  Future<void> refreshStations() async {
    stations = await monitor();
    notifyListeners();
  }

  /// Station monitor state. [points] newest history points (10 s each) per station,
  /// or only for station index [only].
  Future<List<VlfStation>> monitor({int points = 0, int? only}) async {
    final l = await _control.invokeListMethod<Map>('monitor', {'points': points, 'only': only});
    return [for (final m in l ?? const <Map>[]) VlfStation.fromMap(m)];
  }

  void setShowStations(bool v) {
    showStations = v;
    notifyListeners();
  }

  void setShowCpuLoad(bool v) {
    showCpuLoad = v;
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  Future<void> setOutput(String mode) => _call('setOutput', {'mode': mode});

  /// Device the output actually plays on (empty when stopped).
  /// Opens an offline HTML page from assets/docs in a native screen.
  void openInfo(String page, {required bool dark}) =>
      _control.invokeMethod<void>('openInfo', {'page': page, 'dark': dark});

  Future<String> routedOutput() async =>
      await _control.invokeMethod<String>('routedOutput') ?? '';

  Future<List<InputDevice>> inputDevices() async {
    final list = await _control.invokeListMethod<Map>('inputDevices') ?? [];
    return [for (final d in list) InputDevice(d['id'] as int, d['name'] as String)];
  }

  Future<bool> unprocessedSupported() async =>
      await _control.invokeMethod<bool>('unprocessedSupported') ?? false;
}
