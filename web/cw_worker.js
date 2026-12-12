// CW decoder DeepCW for the browser version, in a Web Worker.
//
// 1:1 port of android/app/src/main/cpp/cw_deep.cpp (one focus channel with
// the wide model, as the apps use it): mix the demodulated audio of the
// receiver down at the pitch, low-pass, resample to 3200 Hz and put it back
// at 800 Hz; spectrogram (FFT 256, hop 48) normalised to the noise; the
// network (ONNX Runtime Web, wasm) gives CTC probabilities per time step;
// overlapping windows every 0.5 s are averaged, and only what is about 1 s
// old is committed. Change it together with cw_deep.cpp.
//
// Model and method: https://github.com/e04/deepcw-engine (MIT).
//
// Messages in:  {type:'init', pitch}  {type:'audio', samples}  {type:'retune', hz}
// Messages out: {type:'state', state: 'on' | 'error: …'}  {type:'text', text}
'use strict';

const kInputRate = 48000; // the receiver's sample rate

// From model.onnx.json / model_narrow.onnx.json.
const kRate = 3200;
const kFft = 256;
const kHop = 48;
const kOutHop = kHop * 2; // output_time_stride 2
const kClasses = 42;
const kBlank = 41;
const kSpace = 40;
const kChars = ',./0123456789?ABCDEFGHIJKLMNOPQRSTUVWXYZ ';
const kNoiseQuantile = 0.9;

// From decode_morse.py (latency settings as in cw_deep.cpp).
const kMaxSegmentSeconds = 12.0;
const kMinPendingSeconds = 2.0;
const kStepSeconds = 0.5;
const kLeftContextSeconds = 4.0;
const kFreezeGuardSeconds = 1.0;
const kLeftRampSeconds = 2.0;
const kRightRampSeconds = 1.0;
const kWordBoundaryBlankHops = 134;
const kMinViewWeight = Math.fround(1e-3);
const kUncoveredLogProb = -30.0;
const kNoiseMinRelativeToPeak = 1e-3;
const kNoiseMin = 1e-5;
const kMaxInboxSeconds = 5.0;

// The wide model sees 400-1200 Hz but gets only +-150 Hz around the signal.
const kNarrow = { startBin: 63, bins: 3, halfWidth: 100.0, file: 'model_narrow.onnx' };
const kWide = { startBin: 32, bins: 65, halfWidth: 150.0, file: 'model.onnx' };

// ---------------------------------------------------------------- filter

class Biquad {
  constructor() {
    this.b0 = 1; this.b1 = 0; this.b2 = 0; this.a1 = 0; this.a2 = 0;
    this.x1 = 0; this.x2 = 0; this.y1 = 0; this.y2 = 0;
  }

  lowpass(fc, fs, q) {
    const w = (2 * Math.PI * fc) / fs;
    const alpha = Math.sin(w) / (2 * q);
    const c = Math.cos(w);
    const a0 = 1 + alpha;
    this.b0 = (1 - c) / 2 / a0;
    this.b1 = (1 - c) / a0;
    this.b2 = (1 - c) / 2 / a0;
    this.a1 = (-2 * c) / a0;
    this.a2 = (1 - alpha) / a0;
  }

  run(x) {
    const y = this.b0 * x + this.b1 * this.x1 + this.b2 * this.x2 - this.a1 * this.y1 - this.a2 * this.y2;
    this.x2 = this.x1;
    this.x1 = x;
    this.y2 = this.y1;
    this.y1 = y;
    return y;
  }
}

class Lowpass4 {
  constructor(fc, fs) {
    this.s1 = new Biquad();
    this.s2 = new Biquad();
    this.s1.lowpass(fc, fs, 0.54119610);
    this.s2.lowpass(fc, fs, 1.30656296);
  }

  run(x) { return this.s2.run(this.s1.run(x)); }
}

// ---------------------------------------------------------- spectrogram

const fft = (() => {
  const cosT = new Float64Array(kFft / 2), sinT = new Float64Array(kFft / 2);
  for (let k = 0; k < kFft / 2; k++) {
    cosT[k] = Math.cos((2 * Math.PI * k) / kFft);
    sinT[k] = -Math.sin((2 * Math.PI * k) / kFft);
  }
  const rev = new Int32Array(kFft);
  let bits = 0;
  while ((1 << bits) < kFft) bits++;
  for (let i = 0; i < kFft; i++) {
    let r = 0;
    for (let b = 0; b < bits; b++) r |= ((i >> b) & 1) << (bits - 1 - b);
    rev[i] = r;
  }
  // np.hanning(257)[:-1]
  const window = new Float32Array(kFft);
  for (let n = 0; n < kFft; n++) window[n] = 0.5 - 0.5 * Math.cos((2 * Math.PI * n) / kFft);
  const re = new Float64Array(kFft), im = new Float64Array(kFft);

  // FFT of x[off .. off+256) (windowed); result in re/im
  function run(x, off) {
    for (let i = 0; i < kFft; i++) {
      re[rev[i]] = Math.fround(x[off + i] * window[i]);
      im[rev[i]] = 0;
    }
    for (let len = 2; len <= kFft; len <<= 1) {
      const half = len / 2, step = kFft / len;
      for (let i = 0; i < kFft; i += len) {
        for (let j = 0; j < half; j++) {
          const wr = cosT[j * step], wi = sinT[j * step];
          const a = i + j, b = a + half;
          const tr = re[b] * wr - im[b] * wi;
          const ti = re[b] * wi + im[b] * wr;
          re[b] = re[a] - tr;
          im[b] = im[a] - ti;
          re[a] += tr;
          im[a] += ti;
        }
      }
    }
  }
  return { run, re, im };
})();

// Magnitude spectrogram [frames][spec.bins], normalised like the example
// (noise_q90_log1p). null if the segment is too short.
function spectrogram(audio, spec) {
  const n = audio.length;
  const pad = kFft / 2;
  if (n < kFft || n <= pad) return null;

  // np.pad(mode="reflect"): the edge itself is not repeated
  const x = new Float32Array(n + 2 * pad);
  for (let i = 0; i < pad; i++) x[i] = audio[pad - i];
  x.set(audio, pad);
  for (let j = 0; j < pad; j++) x[pad + n + j] = audio[n - 2 - j];

  const frames = 1 + Math.floor((x.length - kFft) / kHop);
  const out = new Float32Array(frames * spec.bins);
  const { re, im } = fft;
  for (let f = 0; f < frames; f++) {
    fft.run(x, f * kHop);
    for (let b = 0; b < spec.bins; b++) {
      const k = spec.startBin + b;
      out[f * spec.bins + b] = Math.sqrt(re[k] * re[k] + im[k] * im[k]);
    }
  }

  const sorted = Float32Array.from(out).sort();
  const qi = Math.floor(kNoiseQuantile * (sorted.length - 1));
  const atQ = sorted[qi];
  const peak = sorted[sorted.length - 1];
  const rayleigh = Math.sqrt(-2.0 * Math.log(1.0 - kNoiseQuantile));
  const noise = Math.max(atQ / rayleigh, peak * kNoiseMinRelativeToPeak, kNoiseMin);
  for (let i = 0; i < out.length; i++) out[i] = Math.log1p(out[i] / noise);
  return { data: out, frames };
}

// --------------------------------------------------------------- stitcher

function smoothstep(v) {
  const t = Math.min(1.0, Math.max(0.0, v));
  return t * t * (3.0 - 2.0 * t);
}

// log-softmax of row [off, off+kClasses) of a Float32Array, in place
function logSoftmaxRow(a, off) {
  let peak = a[off];
  for (let c = 1; c < kClasses; c++) peak = Math.max(peak, a[off + c]);
  let sum = 0;
  for (let c = 0; c < kClasses; c++) sum += Math.exp(a[off + c] - peak);
  const norm = Math.fround(peak + Math.fround(Math.log(sum)));
  for (let c = 0; c < kClasses; c++) a[off + c] -= norm;
}

const SYM_NONE = 0, SYM_CHAR = 1, SYM_SPACE = 2;

// PosteriorStitcher from decode_morse.py: average overlapping windows
// with weights, decode greedily and commit only what no longer changes.
class Stitcher {
  constructor() {
    this.fps = kRate / kOutHop;
    this.maxSegmentSamples = Math.floor(kMaxSegmentSeconds * kRate);
    this.leftContextFrames = Math.round((kLeftContextSeconds * kRate) / kOutHop);
    this.freezeGuardFrames = Math.round((kFreezeGuardSeconds * kRate) / kOutHop);
    this.wordBoundaryFrames = Math.floor((kWordBoundaryBlankHops + 1) / 2);
    this.rowBase = 0; this.coveredEnd = 0; this.frozenEnd = 0; this.committedEnd = 0;
    this.previous = SYM_NONE;
    this.blankFrames = 0;
    this.hasCommitted = false;
    this.hasTranscript = false;
    this.rows = 0; // rows in use, starting at rowBase
    this.sums = new Float32Array(0);
    this.weights = new Float32Array(0);
  }

  contextStartFrame() {
    return Math.max(0, this.frozenEnd - this.leftContextFrames);
  }

  windowStartFrame(endSample) {
    const fromLength = Math.ceil((endSample - this.maxSegmentSamples) / kOutHop);
    return Math.max(this.contextStartFrame(), fromLength);
  }

  addWindow(startFrame, logits, count, isFinal) {
    if (count <= 0) {
      if (isFinal) this.frozenEnd = this.coveredEnd;
      return;
    }
    const endFrame = startFrame + count;
    this.ensureRows(endFrame);
    const lp = Stitcher.dilatedLogProbs(logits, count);
    const first = Math.max(0, this.frozenEnd - startFrame);
    for (let f = first; f < count; f++) {
      const left = startFrame === 0 ? 1.0 : smoothstep(f / this.fps / kLeftRampSeconds);
      const right = isFinal ? 1.0 : smoothstep((count - 1 - f) / this.fps / kRightRampSeconds);
      const w = Math.max(kMinViewWeight, Math.fround(left * right));
      const row = startFrame + f - this.rowBase;
      for (let c = 0; c < kClasses; c++) {
        this.sums[row * kClasses + c] += Math.fround(w * lp[f * kClasses + c]);
      }
      this.weights[row] += w;
    }
    this.coveredEnd = Math.max(this.coveredEnd, endFrame);
    this.frozenEnd = isFinal ? this.coveredEnd : Math.max(this.frozenEnd, endFrame - this.freezeGuardFrames);
  }

  // What is fixed now, with a space in front when a new word begins.
  take(isFinal) {
    const start = this.committedEnd;
    if (this.coveredEnd - start <= 0) return '';

    const startsWord = !this.hasCommitted || this.previous === SYM_SPACE;
    const argmax = [];
    const spans = this.decodeGreedy(this.readScores(start, this.coveredEnd), argmax);
    for (const s of spans) {
      s.start += start;
      s.end += start;
    }

    const limit = isFinal ? Infinity : this.frozenEnd;
    let committed = 0;
    for (let i = 0; i < spans.length; i++) {
      if (spans[i].end + 1 >= limit) break;
      if (spans[i].index !== kSpace) committed = i + 1;
    }

    let out = '';
    if (committed > 0) {
      let leadingSpace = startsWord;
      let pendingSpace = false;
      let text = '';
      for (let i = 0; i < committed; i++) {
        if (spans[i].index === kSpace) {
          if (text.length === 0) leadingSpace = true;
          else pendingSpace = true;
          continue;
        }
        if (pendingSpace) {
          text += ' ';
          pendingSpace = false;
        }
        text += kChars[spans[i].index];
      }
      out = (leadingSpace && this.hasTranscript ? ' ' : '') + text;
      if (text.length > 0) this.hasTranscript = true;
      this.hasCommitted = true;
      this.committedEnd = spans[committed - 1].end + 1;
      this.previous = SYM_CHAR;
      this.blankFrames = 0;
    }

    let nextCharacter = Infinity;
    for (let i = committed; i < spans.length; i++) {
      if (spans[i].index !== kSpace) {
        nextCharacter = spans[i].start;
        break;
      }
    }
    const releaseEnd = Math.min(isFinal ? this.coveredEnd : this.frozenEnd, nextCharacter) - 1;
    let previous = this.previous;
    let blanks = this.blankFrames;
    for (let f = this.committedEnd; f < releaseEnd; f++) {
      if (argmax[f - start] === kSpace) {
        previous = SYM_SPACE;
        blanks = 0;
      } else {
        blanks++;
      }
    }
    if (releaseEnd > this.committedEnd) {
      this.previous = previous;
      this.blankFrames = blanks;
      this.committedEnd = releaseEnd;
    }
    this.dropRowsBefore(this.committedEnd);
    return out;
  }

  static dilatedLogProbs(logits, count) {
    const lp = Float32Array.from(logits.subarray(0, count * kClasses));
    for (let t = 0; t < count; t++) logSoftmaxRow(lp, t * kClasses);
    const d = new Float32Array(lp.length);
    for (let t = 0; t < count; t++) {
      for (let c = 0; c < kClasses; c++) {
        let m = lp[t * kClasses + c];
        if (c !== kBlank) {
          if (t > 0) m = Math.max(m, lp[(t - 1) * kClasses + c]);
          if (t + 1 < count) m = Math.max(m, lp[(t + 1) * kClasses + c]);
        }
        d[t * kClasses + c] = m;
      }
      logSoftmaxRow(d, t * kClasses);
    }
    return d;
  }

  ensureRows(endFrame) {
    const need = endFrame - this.rowBase;
    if (need <= this.rows) return;
    if (need > this.weights.length) {
      const cap = Math.max(need, this.weights.length * 2, 256);
      const w = new Float32Array(cap);
      w.set(this.weights.subarray(0, this.rows));
      const s = new Float32Array(cap * kClasses);
      s.set(this.sums.subarray(0, this.rows * kClasses));
      this.weights = w;
      this.sums = s;
    }
    this.weights.fill(0, this.rows, need);
    this.sums.fill(0, this.rows * kClasses, need * kClasses);
    this.rows = need;
  }

  dropRowsBefore(frame) {
    const drop = Math.min(frame - this.rowBase, this.rows);
    if (drop <= 0) return;
    this.weights.copyWithin(0, drop, this.rows);
    this.sums.copyWithin(0, drop * kClasses, this.rows * kClasses);
    this.rows -= drop;
    this.rowBase += drop;
  }

  readScores(start, end) {
    const n = end - start;
    const scores = new Float32Array(n * kClasses).fill(kUncoveredLogProb);
    for (let t = 0; t < n; t++) {
      scores[t * kClasses + kBlank] = 0.0;
      const row = start + t - this.rowBase;
      if (row < 0 || row >= this.rows) continue;
      const w = this.weights[row];
      if (w <= 0) continue;
      for (let c = 0; c < kClasses; c++) scores[t * kClasses + c] = this.sums[row * kClasses + c] / w;
    }
    return scores;
  }

  // decode_ctc_greedy: long pauses between two characters become a word gap.
  decodeGreedy(scores, argmax) {
    const n = scores.length / kClasses;
    for (let t = 0; t < n; t++) {
      let best = 0;
      for (let c = 1; c < kClasses; c++) if (scores[t * kClasses + c] > scores[t * kClasses + best]) best = c;
      argmax[t] = best;
    }
    const idx = argmax.slice();

    let previous = this.previous === SYM_CHAR ? -2 : this.previous === SYM_SPACE ? kSpace : -1;
    let t = 0;
    while (t < n) {
      if (idx[t] !== kBlank) {
        previous = idx[t];
        t++;
        continue;
      }
      const runStart = t;
      while (t < n && idx[t] === kBlank) t++;
      const following = t < n ? idx[t] : -1;
      const runLength = t - runStart + (runStart === 0 ? this.blankFrames : 0);
      if (runLength >= this.wordBoundaryFrames && previous !== -1 && previous !== kSpace &&
          following >= 0 && following !== kSpace) {
        idx.fill(kSpace, runStart, t);
      }
    }

    const spans = [];
    let previousIndex = -1;
    let active = -1;
    for (let f = 0; f < n; f++) {
      const index = idx[f];
      if (index === kBlank) {
        previousIndex = -1;
        active = -1;
        continue;
      }
      if (index === previousIndex) {
        if (active >= 0) spans[active].end = f;
        continue;
      }
      previousIndex = index;
      if (index > kSpace) {
        active = -1;
        continue;
      }
      spans.push({ index, start: f, end: f });
      active = spans.length - 1;
    }
    return spans;
  }
}

// ---------------------------------------------------------------- channel

class Channel {
  constructor(hz, inputRate, spec) {
    this.spec = spec;
    this.ratio = inputRate / kRate;
    this.inputRate = inputRate;
    this.i = new Lowpass4(spec.halfWidth, inputRate);
    this.q = new Lowpass4(spec.halfWidth, inputRate);
    this.step = 0;
    this.tune(hz);
    this.rotStep = NaN;
    this.rotC = 1; this.rotS = 0;
    this.oscC = 1; this.oscS = 0;
    this.renorm = 0;
    this.prevI = 0; this.prevQ = 0;
    this.inCount = 0;
    this.nextOut = this.ratio;
    this.outCount = 0;
    this.audio = new Float32Array(16 * kRate); // 3200 Hz, from audioBase
    this.audioLen = 0;
    this.audioBase = 0;
    this.nextEnd = Math.floor(kMinPendingSeconds * kRate); // end of the next window
    this.stitcher = new Stitcher();
    this.hz = hz;
  }

  tune(hz) {
    this.hz = hz;
    this.step = (2 * Math.PI * hz) / this.inputRate;
  }

  push(v) {
    if (this.audioLen === this.audio.length) {
      const a = new Float32Array(this.audio.length * 2);
      a.set(this.audio);
      this.audio = a;
    }
    this.audio[this.audioLen++] = v;
  }

  // Mix, filter, resample to 3200 Hz, put at 800 Hz.
  process(x) {
    const st = this.step;
    if (st !== this.rotStep) {
      this.rotStep = st;
      this.rotC = Math.cos(st);
      this.rotS = Math.sin(st);
    }
    for (let k = 0; k < x.length; k++) {
      const si = this.i.run(x[k] * this.oscC);
      const sq = this.q.run(-x[k] * this.oscS);
      const c = this.oscC * this.rotC - this.oscS * this.rotS;
      this.oscS = this.oscS * this.rotC + this.oscC * this.rotS;
      this.oscC = c;
      if ((++this.renorm & 1023) === 0) {
        const m = 1.0 / Math.sqrt(this.oscC * this.oscC + this.oscS * this.oscS);
        this.oscC *= m;
        this.oscS *= m;
      }
      this.inCount++;
      // the output lies between the previous and this sample: linear
      while (this.nextOut <= this.inCount) {
        const frac = this.nextOut - (this.inCount - 1);
        const vi = this.prevI + (si - this.prevI) * frac;
        const vq = this.prevQ + (sq - this.prevQ) * frac;
        // Re{(I + jQ) e^(j 2pi 800 n / 3200)}: the phase turns in quarters
        let v;
        switch (this.outCount & 3) {
          case 0: v = vi; break;
          case 1: v = -vq; break;
          case 2: v = -vi; break;
          default: v = vq; break;
        }
        this.push(2 * v);
        this.outCount++;
        this.nextOut += this.ratio;
      }
      this.prevI = si;
      this.prevQ = sq;
    }
  }

  // Everything before [sample] is no longer needed.
  dropBefore(sample) {
    const drop = Math.min(sample - this.audioBase, this.audioLen);
    if (drop <= 0) return;
    this.audio.copyWithin(0, drop, this.audioLen);
    this.audioLen -= drop;
    this.audioBase += drop;
  }

  total() { return this.audioBase + this.audioLen; }
}

// ---------------------------------------------------------------- decoder

let session = null;
let channel = null;
let inbox = [];
let inboxLen = 0;
let busy = false;
let timer = 0;

async function init(pitch) {
  try {
    importScripts('ort/ort.wasm.min.js');
    ort.env.wasm.wasmPaths = new URL('ort/', self.location.href).href;
    ort.env.wasm.numThreads = 1; // no cross-origin isolation, so no threads
    ort.env.logLevel = 'error';
    session = await ort.InferenceSession.create('deepcw/' + kWide.file, {
      executionProviders: ['wasm'],
      graphOptimizationLevel: 'all',
    });
    channel = new Channel(pitch, kInputRate, kWide);
    timer = setInterval(loop, 50);
    postMessage({ type: 'state', state: 'on' });
  } catch (e) {
    postMessage({ type: 'state', state: 'error: ' + ((e && e.message) || String(e)) });
  }
}

// The working loop: mix the new audio into the channel, then at most one
// window.
async function loop() {
  if (busy || !channel) return;
  busy = true;
  try {
    if (inboxLen > 0) {
      const blocks = inbox;
      inbox = [];
      inboxLen = 0;
      for (const b of blocks) channel.process(b);
    }
    await step(channel);
  } catch (e) {
    postMessage({ type: 'state', state: 'error: ' + ((e && e.message) || String(e)) });
    clearInterval(timer);
    channel = null;
  } finally {
    busy = false;
  }
}

async function step(c) {
  const total = c.total();
  if (total < c.nextEnd) return;
  // if the computer cannot keep up, skip instead of lagging ever further
  if (total - c.nextEnd > 3 * kRate) c.nextEnd = total;
  const end = c.nextEnd;
  let startFrame = c.stitcher.windowStartFrame(end);
  let startSample = startFrame * kOutHop;
  if (startSample < c.audioBase) {
    startFrame = Math.floor((c.audioBase + kOutHop - 1) / kOutHop);
    startSample = startFrame * kOutHop;
  }
  const segment = c.audio.slice(startSample - c.audioBase, end - c.audioBase);
  c.nextEnd += Math.floor(kStepSeconds * kRate);

  const spec = spectrogram(segment, c.spec);
  if (!spec) return;
  const input = new ort.Tensor('float32', spec.data, [1, 1, spec.frames, c.spec.bins]);
  const result = await session.run({ spectrogram: input });
  const out = result.log_probs;
  if (out.dims.length !== 3 || out.dims[2] !== kClasses) throw new Error('unexpected model output');
  const steps = out.dims[1];
  c.stitcher.addWindow(startFrame, out.data, steps, false);
  const more = c.stitcher.take(false);
  if (more) postMessage({ type: 'text', text: more });
  const keepFrom = Math.min(c.stitcher.contextStartFrame() * kOutHop, c.nextEnd - c.stitcher.maxSegmentSamples);
  c.dropBefore(keepFrom);
}

onmessage = (e) => {
  const m = e.data;
  if (m.type === 'init') {
    init(m.pitch);
  } else if (m.type === 'audio') {
    inbox.push(m.samples);
    inboxLen += m.samples.length;
    // at most kMaxInboxSeconds, otherwise old audio is dropped
    while (inboxLen > kInputRate * kMaxInboxSeconds && inbox.length > 1) inboxLen -= inbox.shift().length;
  } else if (m.type === 'retune') {
    if (channel) channel.tune(m.hz);
  }
};
