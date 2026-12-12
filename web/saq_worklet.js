// DSP of the browser build, running in an AudioWorklet.
// A 1:1 port of windows/runner/saq_dsp.cpp (itself a port of SaqDsp.kt):
// keep all three in step.
//
// Signal chain:
//   48 kHz real input
//   -> complex mixer (oscillator at the LO frequency, the LO goes to 0 Hz)
//   -> low-pass + decimation by 4 -> 12 kHz complex baseband
//   -> complex band-pass that only passes positive frequencies (upper sideband):
//      the real part of its output is the audio signal
//   -> interpolation by 4 -> 48 kHz audio
// Plus a 1024-point Hann-windowed FFT of the raw input for the spectrum view.
'use strict';

const kFs = 48000;
const kFftSize = 1024;
const kBins = kFftSize / 2 + 1;
const kDecim = 4;
const kFsBb = kFs / kDecim;
const kBandwidth = [300, 1000, 2400];
const kCentre = [700, 700, 1500];
const kSpectrumAvg = 0.3;
const kOverloadLevel = 0.89; // about 1 dB below full scale
const kAttenDb = 90;
const kBeta = 0.1102 * (kAttenDb - 8.7);
const kFrameSamples = 2400; // spectrum to the UI every 50 ms

const gainFactor = (step) => Math.pow(10, step / 2);
const roundUp = (n, m) => Math.floor((n + m - 1) / m) * m;

/// Kaiser's estimate of the length for kAttenDb and the given transition width.
function kaiserLength(transitionHz, fs) {
  const dw = (2 * Math.PI * transitionHz) / fs;
  return Math.ceil((kAttenDb - 7.95) / (2.285 * dw)) + 1;
}

function besselI0(x) {
  let sum = 1, term = 1, k = 1;
  while (term > 1e-12 * sum) {
    const q = x / (2 * k);
    term *= q * q;
    sum += term;
    k++;
  }
  return sum;
}

/// Kaiser-windowed sinc low-pass with its -6 dB point at [cutoffHz], DC gain 1.
function lowpass(n, cutoffHz, fs) {
  const fc = cutoffHz / fs;
  const mid = (n - 1) / 2;
  const i0b = besselI0(kBeta);
  const h = new Float64Array(n);
  let sum = 0;
  for (let i = 0; i < n; i++) {
    const t = i - mid;
    const sinc = Math.abs(t) < 1e-9 ? 2 * fc : Math.sin(2 * Math.PI * fc * t) / (Math.PI * t);
    const r = t / mid;
    h[i] = (sinc * besselI0(kBeta * Math.sqrt(Math.max(0, 1 - r * r)))) / i0b;
    sum += h[i];
  }
  const out = new Float32Array(n);
  for (let i = 0; i < n; i++) out[i] = h[i] / sum;
  return out;
}

/// In-place iterative radix-2 complex FFT.
class Fft {
  constructor(n) {
    this.n = n;
    this.cos = new Float32Array(n / 2);
    this.sin = new Float32Array(n / 2);
    this.rev = new Int32Array(n);
    let levels = 0;
    while (1 << levels < n) levels++;
    for (let i = 0; i < n / 2; i++) {
      this.cos[i] = Math.cos((2 * Math.PI * i) / n);
      this.sin[i] = Math.sin((2 * Math.PI * i) / n);
    }
    for (let i = 0; i < n; i++) {
      let r = 0;
      for (let b = 0; b < levels; b++) if (i & (1 << b)) r |= 1 << (levels - 1 - b);
      this.rev[i] = r;
    }
  }

  transform(re, im) {
    const n = this.n, cos = this.cos, sin = this.sin, rev = this.rev;
    for (let i = 0; i < n; i++) {
      const j = rev[i];
      if (j > i) {
        let t = re[i]; re[i] = re[j]; re[j] = t;
        t = im[i]; im[i] = im[j]; im[j] = t;
      }
    }
    for (let size = 2; size <= n; size *= 2) {
      const half = size / 2;
      const step = n / size;
      for (let i = 0; i < n; i += size) {
        let k = 0;
        for (let j = i; j < i + half; j++) {
          const l = j + half;
          const tre = re[l] * cos[k] + im[l] * sin[k];
          const tim = -re[l] * sin[k] + im[l] * cos[k];
          re[l] = re[j] - tre;
          im[l] = im[j] - tim;
          re[j] += tre;
          im[j] += tim;
          k += step;
        }
      }
    }
  }
}

/// Window-method FIR design (Kaiser window), computed once.
function filterDesign() {
  // Anti-alias / anti-image low-pass for decimation and interpolation by 4:
  // flat to 3 kHz, 90 dB down from 8.5 kHz. Length is a multiple of 4.
  const antiAlias = lowpass(roundUp(kaiserLength(5500, kFs), kDecim), 5750, kFs);
  const bandpass = [];
  for (let i = 0; i < 3; i++) {
    const transition = i === 0 ? 120 : i === 1 ? 200 : 250;
    const n = kaiserLength(transition, kFsBb) | 1; // odd: integer centre tap
    const h = lowpass(n, kBandwidth[i] / 2, kFsBb);
    const mid = (n - 1) / 2;
    const w = (2 * Math.PI * kCentre[i]) / kFsBb;
    const re = new Float32Array(n), im = new Float32Array(n);
    for (let k = 0; k < n; k++) {
      re[k] = h[k] * Math.cos(w * (k - mid));
      im[k] = h[k] * Math.sin(w * (k - mid));
    }
    bandpass.push({ re, im });
  }
  return { antiAlias, bandpass };
}

class SaqDsp {
  constructor() {
    const design = filterDesign();
    this.bandpass = design.bandpass;
    this.lp = design.antiAlias;
    this.nLp = this.lp.length;
    this.decRe = new Float32Array(2 * this.nLp);
    this.decIm = new Float32Array(2 * this.nLp);
    this.decPos = 0;
    this.phase = 0;
    this.maxBp = Math.max(...this.bandpass.map((b) => b.re.length));
    this.bbRe = new Float32Array(2 * this.maxBp);
    this.bbIm = new Float32Array(2 * this.maxBp);
    this.bbPos = 0;
    this.nTaps = this.nLp / kDecim;
    this.audio = new Float32Array(2 * this.nTaps);
    this.audioPos = 0;
    this.fftPos = 0;
    this.fftRe = new Float32Array(kFftSize);
    this.fftIm = new Float32Array(kFftSize);
    this.window = new Float32Array(kFftSize);
    for (let i = 0; i < kFftSize; i++) this.window[i] = 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / kFftSize);
    this.fft = new Fft(kFftSize);
    this.plotMag = new Float32Array(kBins);

    this.oscC = 1; this.oscS = 0;
    this.stepC = 1; this.stepS = 0;
    this.stepFreq = NaN;
    this.renorm = 0;

    // controls; the main thread clamps them (saq_audio.js)
    this.lo = 16500;
    this.bw = 1;
    this.gain = gainFactor(2);
    this.muted = false;
    this.overload = false;
  }

  /// Spectrum in dBFS (a full-scale sine reads 0 dB).
  spectrumDb() {
    const out = new Float32Array(kBins);
    for (let i = 0; i < kBins; i++) {
      const v = Math.max(this.plotMag[i], 1e-9);
      out[i] = 20 * Math.log10(v * (4 / kFftSize)); // Hann: gain 1/2
    }
    return out;
  }

  /// [demod] (optional) gets the demodulated signal before gain and mute,
  /// for the CW decoder (like SaqDsp::Process).
  process(input, output, n, demod) {
    const f = this.lo;
    if (f !== this.stepFreq) {
      this.stepFreq = f;
      this.stepC = Math.cos((2 * Math.PI * f) / kFs);
      this.stepS = Math.sin((2 * Math.PI * f) / kFs);
    }
    const bp = this.bandpass[this.bw];
    const hRe = bp.re, hIm = bp.im, nBp = hRe.length;
    const gain = this.muted ? 0 : this.gain;
    const lp = this.lp, nLp = this.nLp, nTaps = this.nTaps, maxBp = this.maxBp;
    const decRe = this.decRe, decIm = this.decIm, bbRe = this.bbRe, bbIm = this.bbIm;
    const audio = this.audio;

    for (let k = 0; k < n; k++) {
      const x = input ? input[k] : 0;
      if (Math.abs(x) > kOverloadLevel) this.overload = true;

      // mix down: x * e^(-j w t)
      const c = this.oscC, s = this.oscS;
      this.oscC = c * this.stepC - s * this.stepS;
      this.oscS = s * this.stepC + c * this.stepS;
      if (++this.renorm >= 4096) {
        this.renorm = 0;
        const g = 1 / Math.sqrt(this.oscC * this.oscC + this.oscS * this.oscS);
        this.oscC *= g;
        this.oscS *= g;
      }
      const re = x * c;
      const im = -x * s;

      this.decPos = this.decPos === 0 ? nLp - 1 : this.decPos - 1;
      const dp = this.decPos;
      decRe[dp] = re; decRe[dp + nLp] = re;
      decIm[dp] = im; decIm[dp + nLp] = im;

      if (++this.phase === kDecim) {
        this.phase = 0;

        // low-pass, keep every 4th sample -> 12 kHz
        let bRe = 0, bIm = 0;
        for (let j = 0; j < nLp; j++) {
          bRe += lp[j] * decRe[dp + j];
          bIm += lp[j] * decIm[dp + j];
        }

        // complex band-pass, real part only: Re{(a + jb)(h + jg)} = a*h - b*g
        this.bbPos = this.bbPos === 0 ? maxBp - 1 : this.bbPos - 1;
        const bpos = this.bbPos;
        bbRe[bpos] = bRe; bbRe[bpos + maxBp] = bRe;
        bbIm[bpos] = bIm; bbIm[bpos + maxBp] = bIm;
        let y = 0;
        for (let j = 0; j < nBp; j++) y += hRe[j] * bbRe[bpos + j] - hIm[j] * bbIm[bpos + j];

        this.audioPos = this.audioPos === 0 ? nTaps - 1 : this.audioPos - 1;
        audio[this.audioPos] = y;
        audio[this.audioPos + nTaps] = y;
      }

      // interpolate back to 48 kHz: polyphase branch [phase] of the same low-pass
      let o = 0;
      for (let j = this.phase, q = this.audioPos; j < nLp; j += kDecim, q++) o += lp[j] * audio[q];
      o *= kDecim;
      output[k] = o * gain;
      if (demod) demod[k] = o;

      // spectrum of the raw input
      this.fftRe[this.fftPos++] = x;
      if (this.fftPos === kFftSize) {
        this.fftPos = 0;
        const fr = this.fftRe, fi = this.fftIm;
        for (let m = 0; m < kFftSize; m++) {
          fr[m] *= this.window[m];
          fi[m] = 0;
        }
        this.fft.transform(fr, fi);
        for (let m = 0; m < kBins; m++) {
          const mag = Math.sqrt(fr[m] * fr[m] + fi[m] * fi[m]);
          this.plotMag[m] += kSpectrumAvg * (mag - this.plotMag[m]);
        }
      }
    }
  }
}

/// Built-in test signal: "VVV VVV DE SAQ" in Morse on 17.2 kHz with some noise.
class TestSignal {
  constructor() {
    this.samplesPerDot = Math.floor((kFs * 1.2) / 14); // 14 WPM
    const code = { V: '...-', D: '-..', E: '.', S: '...', A: '.-', Q: '--.-' };
    const keying = [];
    for (const word of ['VVV', 'VVV', 'DE', 'SAQ']) {
      for (const ch of word) {
        for (const sym of code[ch]) {
          for (let i = 0; i < (sym === '.' ? 1 : 3); i++) keying.push(true);
          keying.push(false);
        }
        keying.push(false, false);
      }
      keying.push(false, false, false, false);
    }
    for (let i = 0; i < 14; i++) keying.push(false); // pause before repeating
    this.keying = keying;
    this.n = 0;
    this.level = 0;
  }

  gauss() {
    // Box-Muller
    let u = 0;
    while (u === 0) u = Math.random();
    return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * Math.random());
  }

  mixInto(buf, count) {
    const ramp = 1 / (0.005 * kFs);
    for (let k = 0; k < count; k++) {
      const unit = Math.floor(this.n / this.samplesPerDot) % this.keying.length;
      this.level = this.keying[unit] ? Math.min(1, this.level + ramp) : Math.max(0, this.level - ramp);
      const s = 0.02 * this.level * Math.sin((2 * Math.PI * 17200 * this.n) / kFs);
      buf[k] += s + 0.004 * this.gauss();
      this.n++;
    }
  }
}

const now = () => (typeof performance !== 'undefined' ? performance.now() : Date.now());

class SaqProcessor extends AudioWorkletProcessor {
  constructor() {
    super();
    this.dsp = new SaqDsp();
    this.test = null;
    this.inBuf = new Float32Array(128);
    this.sinceFrame = 0;
    this.busyMs = 0;
    this.cpu = 0;
    // CW decoder: demodulated signal in blocks of kFrameSamples to the main
    // thread, which hands them on to web/cw_worker.js
    this.decoder = false;
    this.demod = new Float32Array(128);
    this.decBuf = null;
    this.decPos = 0;
    this.port.onmessage = (e) => this.apply(e.data);
  }

  /// Control state from the main thread: {lo, bw, gain, muted, test, decoder}.
  apply(s) {
    this.decoder = !!s.decoder;
    if (!this.decoder) this.decBuf = null;
    this.dsp.lo = s.lo;
    this.dsp.bw = s.bw;
    this.dsp.gain = gainFactor(s.gain);
    this.dsp.muted = s.muted;
    if (s.test && !this.test) this.test = new TestSignal();
    if (!s.test) this.test = null;
  }

  process(inputs, outputs) {
    const out = outputs[0];
    const n = out[0].length;
    if (this.inBuf.length < n) this.inBuf = new Float32Array(n);
    const input = this.inBuf;
    const src = inputs[0] && inputs[0][0];
    if (src) input.set(src);
    else input.fill(0);

    const t0 = now();
    if (this.test) this.test.mixInto(input, n);
    if (this.demod.length < n) this.demod = new Float32Array(n);
    this.dsp.process(input, out[0], n, this.decoder ? this.demod : null);
    if (this.decoder) this.collect(n);
    for (let ch = 1; ch < out.length; ch++) out[ch].set(out[0]);
    this.busyMs += now() - t0;

    this.sinceFrame += n;
    if (this.sinceFrame >= kFrameSamples) {
      const load = this.busyMs / ((this.sinceFrame / kFs) * 1000);
      this.cpu += 0.3 * (load - this.cpu);
      this.busyMs = 0;
      this.sinceFrame = 0;
      const spectrum = this.dsp.spectrumDb();
      this.port.postMessage({ spectrum, overload: this.dsp.overload, cpu: this.cpu }, [spectrum.buffer]);
      this.dsp.overload = false;
    }
    return true;
  }
}

SaqProcessor.prototype.collect = function (n) {
  for (let k = 0; k < n; k++) {
    if (!this.decBuf) {
      this.decBuf = new Float32Array(kFrameSamples);
      this.decPos = 0;
    }
    this.decBuf[this.decPos++] = this.demod[k];
    if (this.decPos === kFrameSamples) {
      this.port.postMessage({ demod: this.decBuf }, [this.decBuf.buffer]);
      this.decBuf = null;
    }
  }
};

registerProcessor('saq-processor', SaqProcessor);
