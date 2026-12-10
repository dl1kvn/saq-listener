// Port of SaqDsp.kt; see saq_dsp.h.
//
// Signal chain:
//   48 kHz real input
//   -> complex mixer (oscillator at the LO frequency, the LO goes to 0 Hz)
//   -> low-pass + decimation by 4 -> 12 kHz complex baseband
//   -> complex band-pass that only passes positive frequencies (upper sideband):
//      the real part of its output is the audio signal
//   -> interpolation by 4 -> 48 kHz audio
// Plus a 1024-point Hann-windowed FFT of the raw input for the spectrum view.
#include "saq_dsp.h"

#include <algorithm>
#include <numeric>

namespace saq {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kTwoPi = 2.0 * kPi;
constexpr float kSpectrumAvg = 0.3f;
constexpr float kOverloadLevel = 0.89f;  // about 1 dB below full scale
constexpr float kOutScale = 1.0f;

/// Stopband attenuation of all filters.
constexpr double kAttenDb = 90.0;
const double kBeta = 0.1102 * (kAttenDb - 8.7);

float GainFactor(int step) { return static_cast<float>(std::pow(10.0, step / 2.0)); }

int RoundUp(int n, int m) { return (n + m - 1) / m * m; }

/// Kaiser's estimate of the length for kAttenDb and the given transition width.
int KaiserLength(double transition_hz, double fs) {
  const double dw = 2 * kPi * transition_hz / fs;
  return static_cast<int>(std::ceil((kAttenDb - 7.95) / (2.285 * dw))) + 1;
}

double BesselI0(double x) {
  double sum = 1.0, term = 1.0;
  int k = 1;
  while (term > 1e-12 * sum) {
    const double q = x / (2 * k);
    term *= q * q;
    sum += term;
    k++;
  }
  return sum;
}

/// Kaiser-windowed sinc low-pass with its -6 dB point at [cutoff_hz], DC gain 1.
std::vector<float> Lowpass(int n, double cutoff_hz, double fs) {
  const double fc = cutoff_hz / fs;
  const double mid = (n - 1) / 2.0;
  const double i0b = BesselI0(kBeta);
  std::vector<double> h(n);
  for (int i = 0; i < n; i++) {
    const double t = i - mid;
    const double sinc = std::abs(t) < 1e-9 ? 2 * fc : std::sin(2 * kPi * fc * t) / (kPi * t);
    const double r = t / mid;
    h[i] = sinc * BesselI0(kBeta * std::sqrt(std::max(0.0, 1 - r * r))) / i0b;
  }
  const double sum = std::accumulate(h.begin(), h.end(), 0.0);
  std::vector<float> out(n);
  for (int i = 0; i < n; i++) out[i] = static_cast<float>(h[i] / sum);
  return out;
}

}  // namespace

// ------------------------------------------------------------------ Fft

Fft::Fft(int n) : n_(n), cos_(n / 2), sin_(n / 2), rev_(n) {
  int levels = 0;
  while ((1 << levels) < n) levels++;
  for (int i = 0; i < n / 2; i++) {
    cos_[i] = static_cast<float>(std::cos(2.0 * kPi * i / n));
    sin_[i] = static_cast<float>(std::sin(2.0 * kPi * i / n));
  }
  for (int i = 0; i < n; i++) {
    int r = 0;
    for (int b = 0; b < levels; b++) {
      if (i & (1 << b)) r |= 1 << (levels - 1 - b);
    }
    rev_[i] = r;
  }
}

void Fft::Transform(float* re, float* im) const {
  for (int i = 0; i < n_; i++) {
    const int j = rev_[i];
    if (j > i) {
      std::swap(re[i], re[j]);
      std::swap(im[i], im[j]);
    }
  }
  for (int size = 2; size <= n_; size *= 2) {
    const int half = size / 2;
    const int step = n_ / size;
    for (int i = 0; i < n_; i += size) {
      int k = 0;
      for (int j = i; j < i + half; j++) {
        const int l = j + half;
        const float tre = re[l] * cos_[k] + im[l] * sin_[k];
        const float tim = -re[l] * sin_[k] + im[l] * cos_[k];
        re[l] = re[j] - tre;
        im[l] = im[j] - tim;
        re[j] += tre;
        im[j] += tim;
        k += step;
      }
    }
  }
}

// ------------------------------------------------------------------ FilterDesign

const FilterDesign& FilterDesign::Get() {
  static const FilterDesign design;
  return design;
}

FilterDesign::FilterDesign() {
  // Anti-alias / anti-image low-pass for decimation and interpolation by 4:
  // flat to 3 kHz, 90 dB down from 8.5 kHz. Length is a multiple of 4.
  anti_alias = Lowpass(RoundUp(KaiserLength(5500.0, kFs), kDecim), 5750.0, kFs);

  for (int i = 0; i < 3; i++) {
    const double transition = i == 0 ? 120.0 : i == 1 ? 200.0 : 250.0;
    const int n = KaiserLength(transition, kFsBb) | 1;  // odd: integer centre tap
    const auto h = Lowpass(n, kBandwidth[i] / 2, kFsBb);
    const int mid = (n - 1) / 2;
    const double w = 2 * kPi * kCentre[i] / kFsBb;
    auto& c = bandpass[i];
    c.re.resize(n);
    c.im.resize(n);
    for (int k = 0; k < n; k++) {
      c.re[k] = static_cast<float>(h[k] * std::cos(w * (k - mid)));
      c.im[k] = static_cast<float>(h[k] * std::sin(w * (k - mid)));
    }
  }
}

// ------------------------------------------------------------------ SaqDsp

SaqDsp::SaqDsp()
    : gain_factor_(GainFactor(2)),
      lp_(FilterDesign::Get().anti_alias),
      n_lp_(static_cast<int>(lp_.size())),
      dec_re_(2 * n_lp_),
      dec_im_(2 * n_lp_),
      max_bp_(0),
      n_taps_(n_lp_ / kDecim),
      audio_(2 * n_taps_),
      fft_re_(kFftSize),
      fft_im_(kFftSize),
      window_(kFftSize),
      fft_(kFftSize) {
  for (const auto& bp : FilterDesign::Get().bandpass) {
    max_bp_ = std::max(max_bp_, static_cast<int>(bp.re.size()));
  }
  bb_re_.assign(2 * max_bp_, 0.f);
  bb_im_.assign(2 * max_bp_, 0.f);
  for (int i = 0; i < kFftSize; i++) {
    window_[i] = static_cast<float>(0.5 - 0.5 * std::cos(kTwoPi * i / kFftSize));
  }
}

void SaqDsp::SetLoFreq(double freq) { lo_ = std::clamp(freq, kMinLo, MaxLo(bw_)); }

void SaqDsp::SetFilter(int bw) {
  bw_ = std::clamp(bw, 0, 2);
  SetLoFreq(lo_);  // keep the passband below Nyquist
}

void SaqDsp::SetGainStep(int step) {
  gain_step_ = std::clamp(step, 0, kMaxGainStep);
  gain_factor_ = GainFactor(gain_step_);
}

void SaqDsp::SetSaqDefaults() {
  SetFilter(1);
  SetLoFreq(kStartLo);
}

void SaqDsp::SpectrumDb(float* out) {
  std::lock_guard<std::mutex> lock(plot_lock_);
  for (int i = 0; i < kBins; i++) {
    const float v = std::max(plot_mag_[i], 1.0e-9f);
    out[i] = static_cast<float>(20.0 * std::log10(v * (4.0 / kFftSize)));  // Hann: gain 1/2
  }
}

void SaqDsp::Process(const float* input, float* output, int n, float* demod) {
  const double f = lo_;
  if (f != step_freq_) {
    step_freq_ = f;
    step_c_ = std::cos(kTwoPi * f / kFs);
    step_s_ = std::sin(kTwoPi * f / kFs);
  }
  const auto& bp = FilterDesign::Get().bandpass[bw_];
  const float* h_re = bp.re.data();
  const float* h_im = bp.im.data();
  const int n_bp = static_cast<int>(bp.re.size());
  const float gain = muted ? 0.f : gain_factor_.load();
  const float* lp = lp_.data();

  for (int k = 0; k < n; k++) {
    const float x = input[k];
    if (std::abs(x) > kOverloadLevel) overload = true;

    // mix down: x * e^(-j w t)
    const double c = osc_c_;
    const double s = osc_s_;
    osc_c_ = c * step_c_ - s * step_s_;
    osc_s_ = s * step_c_ + c * step_s_;
    if (++renorm_ >= 4096) {
      renorm_ = 0;
      const double g = 1.0 / std::sqrt(osc_c_ * osc_c_ + osc_s_ * osc_s_);
      osc_c_ *= g;
      osc_s_ *= g;
    }
    const float re = static_cast<float>(x * c);
    const float im = static_cast<float>(-x * s);

    dec_pos_ = dec_pos_ == 0 ? n_lp_ - 1 : dec_pos_ - 1;
    dec_re_[dec_pos_] = re;
    dec_re_[dec_pos_ + n_lp_] = re;
    dec_im_[dec_pos_] = im;
    dec_im_[dec_pos_ + n_lp_] = im;

    if (++phase_ == kDecim) {
      phase_ = 0;

      // low-pass, keep every 4th sample -> 12 kHz
      float b_re = 0.f, b_im = 0.f;
      const float* dr = &dec_re_[dec_pos_];
      const float* di = &dec_im_[dec_pos_];
      for (int j = 0; j < n_lp_; j++) {
        b_re += lp[j] * dr[j];
        b_im += lp[j] * di[j];
      }

      // complex band-pass, real part only: Re{(a + jb)(h + jg)} = a*h - b*g
      bb_pos_ = bb_pos_ == 0 ? max_bp_ - 1 : bb_pos_ - 1;
      bb_re_[bb_pos_] = b_re;
      bb_re_[bb_pos_ + max_bp_] = b_re;
      bb_im_[bb_pos_] = b_im;
      bb_im_[bb_pos_ + max_bp_] = b_im;
      float y = 0.f;
      const float* br = &bb_re_[bb_pos_];
      const float* bi = &bb_im_[bb_pos_];
      for (int j = 0; j < n_bp; j++) y += h_re[j] * br[j] - h_im[j] * bi[j];

      audio_pos_ = audio_pos_ == 0 ? n_taps_ - 1 : audio_pos_ - 1;
      audio_[audio_pos_] = y;
      audio_[audio_pos_ + n_taps_] = y;
    }

    // interpolate back to 48 kHz: polyphase branch [phase] of the same low-pass
    float o = 0.f;
    for (int j = phase_, q = audio_pos_; j < n_lp_; j += kDecim, q++) o += lp[j] * audio_[q];
    o *= kDecim * kOutScale;

    output[k] = o * gain;
    if (demod != nullptr) demod[k] = o;

    // spectrum of the raw input
    fft_re_[fft_pos_++] = x;
    if (fft_pos_ == kFftSize) {
      fft_pos_ = 0;
      for (int m = 0; m < kFftSize; m++) {
        fft_re_[m] *= window_[m];
        fft_im_[m] = 0.f;
      }
      fft_.Transform(fft_re_.data(), fft_im_.data());
      std::lock_guard<std::mutex> lock(plot_lock_);
      for (int m = 0; m < kBins; m++) {
        const float mag = std::sqrt(fft_re_[m] * fft_re_[m] + fft_im_[m] * fft_im_[m]);
        plot_mag_[m] += kSpectrumAvg * (mag - plot_mag_[m]);
      }
    }
  }
}

// ------------------------------------------------------------------ PitchTracker

double PitchTracker::Update(const float* db, double lo_hz, int filter_bw) {
  const double low_off = filter_bw == 0 ? 560.0 : filter_bw == 1 ? 200.0 : 300.0;
  const double high_off = filter_bw == 0 ? 860.0 : filter_bw == 1 ? 1200.0 : 2700.0;
  const double centre = (low_off + high_off) / 2;
  const double bin_hz = kFs / kFftSize;
  const int first = std::clamp(static_cast<int>((lo_hz + low_off) / bin_hz), 1, kBins - 1);
  const int last = std::clamp(static_cast<int>((lo_hz + high_off) / bin_hz), first, kBins - 2);
  int best = first;
  for (int i = first; i <= last; i++) {
    if (db[i] > db[best]) best = i;
  }
  std::vector<float> sorted(db, db + kBins);
  std::nth_element(sorted.begin(), sorted.begin() + kBins / 2, sorted.end());
  const float floor = sorted[kBins / 2];
  if (db[best] - floor < 12.f) {
    if (std::isnan(smoothed_)) smoothed_ = centre;
    return smoothed_;
  }
  // parabola through the three neighbours: peak finer than one bin
  const double a = db[best - 1], b = db[best], c = db[best + 1];
  const double den = a - 2 * b + c;
  const double frac = den != 0.0 ? std::clamp(0.5 * (a - c) / den, -0.5, 0.5) : 0.0;
  const double tone = (best + frac) * bin_hz - lo_hz;
  smoothed_ = (std::isnan(smoothed_) || std::abs(tone - smoothed_) > 150)
                  ? tone
                  : smoothed_ + 0.2 * (tone - smoothed_);
  return smoothed_;
}

// ------------------------------------------------------------------ TestSignal

TestSignal::TestSignal() : samples_per_dot_(static_cast<int64_t>(kFs * 1.2 / 14)) {  // 14 WPM
  auto code = [](char ch) -> const char* {
    switch (ch) {
      case 'V': return "...-";
      case 'D': return "-..";
      case 'E': return ".";
      case 'S': return "...";
      case 'A': return ".-";
      case 'Q': return "--.-";
      default: return "";
    }
  };
  for (const char* word : {"VVV", "VVV", "DE", "SAQ"}) {
    for (const char* ch = word; *ch; ch++) {
      for (const char* sym = code(*ch); *sym; sym++) {
        for (int i = 0; i < (*sym == '.' ? 1 : 3); i++) keying_.push_back(true);
        keying_.push_back(false);
      }
      for (int i = 0; i < 2; i++) keying_.push_back(false);
    }
    for (int i = 0; i < 4; i++) keying_.push_back(false);
  }
  for (int i = 0; i < 14; i++) keying_.push_back(false);  // pause before repeating
}

void TestSignal::MixInto(float* buf, int count) {
  const float ramp = 1.f / (0.005f * static_cast<float>(kFs));
  for (int k = 0; k < count; k++) {
    const size_t unit = static_cast<size_t>((n_ / samples_per_dot_) % keying_.size());
    level_ = keying_[unit] ? std::min(1.f, level_ + ramp) : std::max(0.f, level_ - ramp);
    const double s = 0.02 * level_ * std::sin(kTwoPi * 17200.0 * static_cast<double>(n_) / kFs);
    buf[k] += static_cast<float>(s + 0.004 * gauss_(rnd_));
    n_++;
  }
}

}  // namespace saq
