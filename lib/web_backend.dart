// Browser build: serves the "saqrx/control" and "saqrx/spectrum" channels
// from Dart, backed by web/saq_audio.js (microphone + AudioWorklet DSP), so
// receiver.dart works unchanged.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

@JS('saqAudio')
external _SaqAudio get _audio;

extension type _SaqAudio._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> invoke(JSString method, JSAny? args);
  external _Frame frame();
}

extension type _Frame._(JSObject _) implements JSObject {
  external JSFloat32Array get spectrum;
  external bool get overload;
  external double get cpu;
  external bool get running;
  external String? get error;
  external String get cw;
  external String get decoder;
  external double get pitch;
}

/// Keys whose values the Dart side reads as int (JS has only doubles).
const _intKeys = {'bw', 'gain', 'id', 'device'};

Object? _fromJs(Object? v, [String? key]) {
  if (v is double && key != null && _intKeys.contains(key) && v == v.roundToDouble()) {
    return v.toInt();
  }
  if (v is Map) {
    return {for (final e in v.entries) e.key.toString(): _fromJs(e.value, e.key.toString())};
  }
  if (v is List) return [for (final x in v) _fromJs(x, key)];
  return v;
}

/// Registers the web counterparts of the native channels. Call before runApp.
void registerWebBackend() {
  final registrar = webPluginRegistrar;
  const codec = StandardMethodCodec();

  MethodChannel('saqrx/control', codec, registrar).setMethodCallHandler((call) async {
    try {
      final r = await _audio.invoke(call.method.toJS, (call.arguments as Object?).jsify()).toDart;
      return _fromJs(r.dartify());
    } catch (e) {
      // a rejected JS promise arrives as the JS Error: "Error: <message>"
      final text = '$e'.replaceFirst(RegExp(r'^(Error|JavaScriptError): ?'), '');
      throw PlatformException(code: 'AUDIO', message: text);
    }
  });

  Timer? ticker;
  late final StreamController<Object?> controller;
  controller = StreamController<Object?>(
    onListen: () {
      ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
        final f = _audio.frame();
        controller.add({
          'spectrum': Float32List.fromList(f.spectrum.toDart),
          'overload': f.overload,
          'cpu': f.cpu,
          'running': f.running,
          'error': f.error,
          'cw': f.cw,
          'decoder': f.decoder,
          'pitch': f.pitch,
        });
      });
    },
    onCancel: () => ticker?.cancel(),
  );
  PluginEventChannel<Object?>('saqrx/spectrum', codec, registrar).setController(controller);

  // route the framework's platform messages to the handlers above (normally
  // done by the generated web_plugin_registrant.dart, which needs plugins)
  registrar.registerMessageHandler();
}
