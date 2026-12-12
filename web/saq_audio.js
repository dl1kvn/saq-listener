// Audio side of the browser build: microphone -> AudioWorklet (saq_worklet.js)
// -> speakers. Answers the same calls as the "saqrx/control" channel of the
// native builds (windows/runner/saq_channels.cpp); lib/web_backend.dart
// forwards them here. The CW decoder DeepCW runs in web/cw_worker.js and is
// loaded only when it is switched on.
'use strict';

(() => {
  const kFs = 48000;
  const kMinLo = 5000;
  const kStartLo = 16500;
  const kBandwidth = [300, 1000, 2400];
  const kCentre = [700, 700, 1500];
  const kMaxGainStep = 5;
  const kBins = 513;
  const prefix = 'saq-listener.';

  const maxLo = (bw) => kFs / 2 - (kCentre[bw] + kBandwidth[bw] / 2) - 150;
  const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
  // UI language 'en' (default), 'de' or 'sv'; Swedish falls back to English.
  const tr = (d, e, s) => {
    const lang = getPref('ui.lang');
    return lang === 'de' ? d : lang === 'sv' && s ? s : e;
  };

  // ---- settings (localStorage, the counterpart of settings.txt) ----
  function getPref(key) {
    try {
      return localStorage.getItem(prefix + key);
    } catch (_) {
      return null;
    }
  }
  function setPref(key, value) {
    try {
      if (value == null) localStorage.removeItem(prefix + key);
      else localStorage.setItem(prefix + key, String(value));
    } catch (_) {}
  }

  // ---- receiver state; the worklet gets a copy on every change ----
  const state = { lo: kStartLo, bw: 1, gain: 2, muted: false, test: false };
  let ctx = null, node = null, stream = null, running = false;
  let lastError = null;
  let spectrum = new Float32Array(kBins).fill(-200);
  let overload = false;
  let cpu = 0;

  function push() {
    if (node) node.port.postMessage({ ...state, decoder: decoderState === 'on' });
  }

  // ---- CW decoder DeepCW (web/cw_worker.js), loaded on first use ----
  let worker = null;
  let decoderState = 'off'; // off, loading, on or 'error: …' (as in the native builds)
  let cwText = '';
  let pitch = 0;
  let smoothedPitch = NaN;

  function stopWorker() {
    if (worker) worker.terminate();
    worker = null;
    pitch = 0;
    smoothedPitch = NaN;
  }

  function setDecoder(on) {
    if (!on) {
      stopWorker();
      decoderState = 'off';
      push();
      return;
    }
    if (worker) return; // already loading or on
    decoderState = 'loading';
    pitch = state.bw === 2 ? 1500 : 700;
    try {
      worker = new Worker('cw_worker.js');
    } catch (e) {
      decoderState = 'error: ' + ((e && e.message) || String(e));
      return;
    }
    worker.onmessage = (e) => {
      const m = e.data;
      if (m.type === 'state') {
        decoderState = m.state;
        if (m.state !== 'on') stopWorker();
        push();
      } else if (m.type === 'text') {
        cwText += m.text;
        if (cwText.length > 4096) cwText = cwText.slice(-4096);
      }
    };
    worker.onerror = (e) => {
      decoderState = 'error: ' + ((e && e.message) || 'worker');
      stopWorker();
      push();
    };
    worker.postMessage({ type: 'init', pitch });
  }

  // Strongest line in the filter, as PitchTracker::Update in saq_dsp.cpp:
  // keeps the decoder on the signal's pitch.
  function trackPitch(db, lo, bw) {
    const lowOff = bw === 0 ? 560 : bw === 1 ? 200 : 300;
    const highOff = bw === 0 ? 860 : bw === 1 ? 1200 : 2700;
    const centre = (lowOff + highOff) / 2;
    const binHz = kFs / 1024;
    const first = clamp(Math.trunc((lo + lowOff) / binHz), 1, kBins - 1);
    const last = clamp(Math.trunc((lo + highOff) / binHz), first, kBins - 2);
    let best = first;
    for (let i = first; i <= last; i++) if (db[i] > db[best]) best = i;
    const floor = Float32Array.from(db).sort()[kBins >> 1];
    if (db[best] - floor < 12) {
      if (Number.isNaN(smoothedPitch)) smoothedPitch = centre;
      return smoothedPitch;
    }
    // parabola through the three neighbours: peak finer than one bin
    const a = db[best - 1], b = db[best], c = db[best + 1];
    const den = a - 2 * b + c;
    const frac = den !== 0 ? clamp((0.5 * (a - c)) / den, -0.5, 0.5) : 0;
    const tone = (best + frac) * binHz - lo;
    smoothedPitch = Number.isNaN(smoothedPitch) || Math.abs(tone - smoothedPitch) > 150
      ? tone
      : smoothedPitch + 0.2 * (tone - smoothedPitch);
    return smoothedPitch;
  }

  function stateMap() {
    return { ...state, running, output: 'auto' };
  }

  // ---- devices: browser ids are strings, the app wants stable ints ----
  function idOf(s) {
    let h = 2166136261; // FNV-1a
    for (let i = 0; i < s.length; i++) {
      h ^= s.charCodeAt(i);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return h & 0x7fffffff;
  }

  async function listInputs() {
    if (!navigator.mediaDevices?.enumerateDevices) return [];
    let all = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'audioinput');
    // names only appear after the microphone permission was granted once
    if (all.length > 0 && all.every((d) => !d.label)) {
      try {
        const s = await navigator.mediaDevices.getUserMedia({ audio: true });
        s.getTracks().forEach((t) => t.stop());
        all = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'audioinput');
      } catch (_) {}
    }
    // Chrome adds "default" and "communications" aliases of real devices
    return all
      .filter((d) => d.deviceId && d.deviceId !== 'default' && d.deviceId !== 'communications')
      .map((d, i) => ({ id: idOf(d.deviceId), deviceId: d.deviceId, name: d.label || `${tr('Eingang', 'Input', 'Ingång')} ${i + 1}` }));
  }

  async function deviceIdFor(id) {
    if (id == null) return null;
    const d = (await listInputs()).find((x) => x.id === id);
    return d ? d.deviceId : null;
  }

  // ---- start / stop ----
  function errorText(e) {
    const name = e && e.name;
    if (name === 'NotAllowedError' || name === 'SecurityError') {
      return tr('Kein Zugriff auf das Mikrofon (im Browser erlauben)',
        'No access to the microphone (allow it in the browser)',
        'Ingen åtkomst till mikrofonen (tillåt den i webbläsaren)');
    }
    if (name === 'NotFoundError' || name === 'OverconstrainedError') {
      return tr('Kein Audioeingang gefunden', 'No audio input found', 'Ingen ljudingång hittades');
    }
    if (name === 'NotReadableError') {
      return tr('Audioeingang wird von einem anderen Programm benutzt',
        'Audio input is used by another program',
        'Ljudingången används av ett annat program');
    }
    return (e && e.message) || String(e);
  }

  // Every start and stop bumps the generation. A start that finds a newer
  // generation after one of its awaits (permission prompt, worklet load) was
  // overtaken by a stop or another start: it closes its own context and
  // stream and returns, so no orphaned AudioContext keeps playing.
  let generation = 0;
  let starting = null;

  function start(args) {
    if (running) return Promise.resolve(stateMap());
    if (starting) return starting;
    const p = startNow(args).finally(() => {
      if (starting === p) starting = null;
    });
    starting = p;
    return p;
  }

  async function startNow(args) {
    if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) {
      throw new Error(tr('Mikrofonzugriff braucht eine HTTPS-Seite', 'Microphone access needs an HTTPS page',
        'Mikrofonåtkomst kräver en HTTPS-sida'));
    }
    if (typeof AudioWorkletNode === 'undefined') {
      throw new Error(tr('Dieser Browser kann kein AudioWorklet', 'This browser has no AudioWorklet support',
        'Den här webbläsaren saknar stöd för AudioWorklet'));
    }
    const my = ++generation;
    lastError = null;
    let s = null, c = null, n = null;
    const release = () => {
      if (n) { n.port.onmessage = null; n.onprocessorerror = null; n.disconnect(); }
      if (s) s.getTracks().forEach((t) => { t.onended = null; t.stop(); });
      if (c) c.close().catch(() => {});
    };
    const overtaken = () => my !== generation;
    try {
      const deviceId = await deviceIdFor(args?.device ?? null);
      if (overtaken()) return stateMap();
      const audio = {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
        channelCount: 1,
        sampleRate: kFs,
      };
      if (deviceId) audio.deviceId = { exact: deviceId };
      s = await navigator.mediaDevices.getUserMedia({ audio });
      if (overtaken()) { release(); return stateMap(); }
      c = new AudioContext({ sampleRate: kFs, latencyHint: 'interactive' });
      if (c.sampleRate !== kFs) {
        throw new Error(tr(`Der Browser läuft mit ${c.sampleRate} Hz statt 48 kHz`,
          `The browser runs at ${c.sampleRate} Hz instead of 48 kHz`,
          `Webbläsaren kör med ${c.sampleRate} Hz i stället för 48 kHz`));
      }
      await c.audioWorklet.addModule('saq_worklet.js');
      if (overtaken()) { release(); return stateMap(); }
      let source;
      try {
        source = c.createMediaStreamSource(s);
      } catch (e) {
        // Firefox cannot resample a microphone that runs at another rate
        const rate = s.getAudioTracks()[0]?.getSettings().sampleRate;
        throw new Error(tr(
          `Der Eingang läuft mit ${rate || '?'} Hz; stelle ihn in den Toneinstellungen auf 48 kHz oder nutze Chrome/Edge`,
          `The input runs at ${rate || '?'} Hz; set it to 48 kHz in the sound settings or use Chrome/Edge`,
          `Ingången kör med ${rate || '?'} Hz; ställ in den på 48 kHz i ljudinställningarna eller använd Chrome/Edge`));
      }
      n = new AudioWorkletNode(c, 'saq-processor', {
        numberOfInputs: 1,
        numberOfOutputs: 1,
        outputChannelCount: [2],
      });
      n.port.onmessage = (e) => {
        if (e.data.demod) {
          if (worker && decoderState === 'on') {
            worker.postMessage({ type: 'audio', samples: e.data.demod }, [e.data.demod.buffer]);
          }
          return;
        }
        spectrum = e.data.spectrum;
        overload = overload || e.data.overload;
        cpu = e.data.cpu;
        if (worker && decoderState === 'on') {
          const tone = trackPitch(spectrum, state.lo, state.bw);
          if (Math.abs(tone - pitch) > 15) {
            pitch = tone;
            worker.postMessage({ type: 'retune', hz: tone });
          }
        }
      };
      n.onprocessorerror = () => {
        lastError = tr('Audioverarbeitung abgestürzt', 'Audio processing crashed', 'Ljudbehandlingen kraschade');
        stop();
      };
      s.getAudioTracks().forEach((t) => {
        t.onended = () => {
          lastError = tr('Audiogerät wurde entfernt', 'Audio device was removed', 'Ljudenheten togs bort');
          stop();
        };
      });
      source.connect(n);
      n.connect(c.destination);
      await c.resume();
      if (overtaken()) { release(); return stateMap(); }
      ctx = c; stream = s; node = n;
      running = true;
      push();
      return stateMap();
    } catch (e) {
      release();
      throw new Error(errorText(e));
    }
  }

  function stop() {
    generation++; // cancels a start that is still waiting
    running = false;
    if (node) {
      node.port.onmessage = null;
      node.onprocessorerror = null;
      node.disconnect();
    }
    node = null;
    if (stream) stream.getTracks().forEach((t) => { t.onended = null; t.stop(); });
    stream = null;
    if (ctx) ctx.close().catch(() => {});
    ctx = null;
  }

  // ---- offline info pages (data-theme like the native builds) ----
  async function openInfo(args) {
    const page = String(args?.page || 'antenna_en.html');
    if (!/^[A-Za-z0-9_.-]+\.html$/.test(page) || page.includes('..')) return null;
    const res = await fetch(`docs/${page}`);
    if (!res.ok) return null;
    let html = await res.text();
    const theme = args?.dark === false ? 'light' : 'dark';
    html = html.replace('<html', `<html data-theme="${theme}"`);
    const url = URL.createObjectURL(new Blob([html], { type: 'text/html' }));
    window.open(url, '_blank');
    setTimeout(() => URL.revokeObjectURL(url), 60000);
    return null;
  }

  // ---- method calls of "saqrx/control" ----
  const methods = {
    start,
    stop: () => (stop(), null),
    getState: () => stateMap(),
    setLo: (a) => ((state.lo = clamp(Number(a.hz), kMinLo, maxLo(state.bw))), push(), stateMap()),
    setFilter: (a) => {
      state.bw = clamp(a.bw | 0, 0, 2);
      state.lo = clamp(state.lo, kMinLo, maxLo(state.bw));
      push();
      return stateMap();
    },
    setGain: (a) => ((state.gain = clamp(a.step | 0, 0, kMaxGainStep)), push(), stateMap()),
    setMuted: (a) => ((state.muted = !!a.muted), push(), stateMap()),
    saqDefaults: () => ((state.bw = 1), (state.lo = kStartLo), push(), stateMap()),
    setTestSignal: (a) => ((state.test = !!a.on), push(), stateMap()),
    setDecoder: (a) => (setDecoder(!!a.on), stateMap()),
    setOutput: () => stateMap(), // the browser plays on the default output
    routedOutput: () => '',
    saveInput: (a) => {
      setPref('source', a.source || 'unprocessed');
      setPref('device', a.device ?? null);
      return null;
    },
    savedInput: () => {
      const d = getPref('device');
      return { source: getPref('source') || 'unprocessed', device: d == null ? null : Number(d) };
    },
    inputDevices: async () => (await listInputs()).map((d) => ({ id: d.id, name: d.name })),
    unprocessedSupported: () => {
      const c = navigator.mediaDevices?.getSupportedConstraints?.() || {};
      return !!(c.echoCancellation && c.noiseSuppression && c.autoGainControl);
    },
    openInfo,
    getPref: (a) => getPref('ui.' + (a.key || '')),
    setPref: (a) => (setPref('ui.' + (a.key || ''), a.value ?? null), null),
  };

  window.saqAudio = {
    /// Resolves with the result; rejects with an Error whose message is shown.
    invoke: async (method, args) => {
      const f = methods[method];
      if (!f) throw new Error(`not implemented: ${method}`);
      return f(args || {});
    },
    /// One spectrum frame, like the native 20 fps ticker.
    frame: () => {
      const f = {
        spectrum,
        overload,
        cpu,
        running,
        error: lastError,
        cw: cwText,
        decoder: decoderState,
        pitch: worker && decoderState === 'on' ? pitch : 0,
      };
      overload = false;
      cwText = '';
      return f;
    },
  };
})();
