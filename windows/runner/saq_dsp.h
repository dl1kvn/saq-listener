// DSP core of the VLF receiver, Windows build.
// A 1:1 port of android/app/src/main/kotlin/de/dl1kvn/saqlistener/SaqDsp.kt
// (and of PitchTracker / TestSignal from CwDecoder.kt): keep both in step.
#pragma once

#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <random>
#include <vector>

namespace saq {

constexpr double kFs = 48000.0;
constexpr int kFftSize = 1024;
constexpr int kBins = kFftSize / 2 + 1;
constexpr int kDecim = 4;
constexpr double kFsBb = kFs / kDecim;

/// Passband per filter index 0-1-2 (narrow, medium, wide): width and audio centre in Hz.
constexpr double kBandwidth[3] = {300.0, 1000.0, 2400.0};
constexpr double kCentre[3] = {700.0, 700.0, 1500.0};

constexpr double kStartLo = 16500.0;  // SAQ 17.2 kHz at a 700 Hz tone
constexpr double kMinLo = 5000.0;
constexpr int kMaxGainStep = 5;

/// Highest LO so that the upper passband edge stays 150 Hz below Nyquist.
inline double MaxLo(int bw) {
  return kFs / 2 - (kCentre[bw] + kBandwidth[bw] / 2) - 150.0;
}

/// In-place iterative radix-2 complex FFT.
class Fft {
 public:
  explicit Fft(int n);
  void Transform(float* re, float* im) const;

 private:
  int n_;
  std::vector<float> cos_, sin_;
  std::vector<int> rev_;
};

/// Window-method FIR design (Kaiser window), computed once.
struct FilterDesign {
  struct Complex {
    std::vector<float> re, im;
  };
  std::vector<float> anti_alias;
  std::array<Complex, 3> bandpass;

  static const FilterDesign& Get();

 private:
  FilterDesign();
};

class SaqDsp {
 public:
  SaqDsp();

  // ---- controls (UI thread) ----
  void SetLoFreq(double freq);
  void SetFilter(int bw);
  void SetGainStep(int step);
  void SetSaqDefaults();

  double lo_frequency() const { return lo_.load(); }
  int filter_bw() const { return bw_.load(); }
  int gain_step() const { return gain_step_.load(); }

  std::atomic<bool> muted{false};
  std::atomic<bool> overload{false};

  /// Spectrum in dBFS (a full-scale sine reads 0 dB).
  void SpectrumDb(float* out);

  /// Processes [n] mono samples. [demod] (optional) gets the demodulated
  /// signal before gain and mute, for the CW decoder.
  void Process(const float* input, float* output, int n, float* demod);

 private:
  std::atomic<double> lo_{kStartLo};
  std::atomic<int> bw_{1};
  std::atomic<int> gain_step_{2};
  std::atomic<float> gain_factor_;

  std::array<float, kBins> plot_mag_{};
  std::mutex plot_lock_;

  double osc_c_ = 1.0, osc_s_ = 0.0;
  double step_c_ = 1.0, step_s_ = 0.0;
  double step_freq_ = NAN;
  int renorm_ = 0;

  const std::vector<float>& lp_;
  int n_lp_;
  std::vector<float> dec_re_, dec_im_;
  int dec_pos_ = 0;
  int phase_ = 0;

  int max_bp_;
  std::vector<float> bb_re_, bb_im_;
  int bb_pos_ = 0;

  int n_taps_;
  std::vector<float> audio_;
  int audio_pos_ = 0;

  int fft_pos_ = 0;
  std::vector<float> fft_re_, fft_im_, window_;
  Fft fft_;
};

/// Follows the strongest line in the passband; the decoder is tuned to its pitch.
class PitchTracker {
 public:
  double Update(const float* spectrum_db, double lo_hz, int filter_bw);
  void Reset() { smoothed_ = NAN; }

 private:
  double smoothed_ = NAN;
};

/// Built-in test signal: "VVV VVV DE SAQ" in Morse on 17.2 kHz with some noise.
class TestSignal {
 public:
  TestSignal();
  void MixInto(float* buf, int count);

 private:
  std::vector<bool> keying_;
  int64_t samples_per_dot_;
  int64_t n_ = 0;
  float level_ = 0;
  std::mt19937 rnd_{1};
  std::normal_distribution<double> gauss_{0.0, 1.0};
};

}  // namespace saq
