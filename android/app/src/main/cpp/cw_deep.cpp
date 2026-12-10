// DeepCW am NF-Wasserfall: ein neuronales Netz (ONNX) liest CW.
//
// Modell und Verfahren von https://github.com/e04/deepcw-engine (MIT),
// nach dem Python-Beispiel examples/python/decode_morse.py nachgebaut:
// Spektrogramm (3200 Hz, FFT 256, Hop 48), normiert auf das Rauschen,
// das Netz liefert je Zeitschritt Wahrscheinlichkeiten fuer 41 Zeichen und
// "nichts" (CTC). Jede Sekunde wird ein Fenster von bis zu 12 s gerechnet;
// die ueberlappenden Fenster werden gewichtet gemittelt, und erst was 2 s
// alt ist, gilt als fest - DeepCW schreibt also gut 2 s hinterher.
//
// Je Kanal wird das Signal wie beim ggmorse-Skimmer auf 0 Hz gemischt,
// tiefpassgefiltert, auf 3200 Hz gebracht und bei 800 Hz wieder
// hingestellt - dort erwarten es die Modelle:
//   model_narrow.onnx  787,5-812,5 Hz, fuer die vielen Kanaele (Rufzeichen);
//                      der Tracker haelt sie auf dem Signal
//   model.onnx         400-1200 Hz, fuer den einen QSO-Kanal - verzeiht,
//                      wenn das Signal nicht genau auf dem Pitch liegt
//
// Android-Fassung (qlogger): uebernommen aus contestorator
// windows/deepcw/cw_deep.cpp. Statt windows.h laedt dlopen die
// libonnxruntime.so aus dem onnxruntime-android-AAR; die Modelle liegen in
// einem Ordner, den die App beim Anlegen nennt (cwsk_create_in).
// Unter Windows (SAQ Listener fuer Windows) kommt onnxruntime.dll aus dem
// Ordner der exe; die Datei wird dort direkt in den Runner gelinkt.
//
// Dieselbe Schnittstelle wie cwskimmer.dll (cwsk_*). Die Aufrufe kommen
// aus dem Aufnahme-Isolate; das Netz rechnet in einem eigenen Faden,
// damit die Aufnahme nie wartet.

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <dlfcn.h>
#endif

#include <onnxruntime_c_api.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <limits>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#ifdef _WIN32
#define CWSK_API extern "C"
#else
#define CWSK_API extern "C" __attribute__((visibility("default"))) __attribute__((used))
#endif

namespace {

constexpr double kPi = 3.14159265358979323846;

// Aus model.onnx.json / model_narrow.onnx.json (Stand des festen Commits).
constexpr int kRate = 3200;
constexpr int kFft = 256;
constexpr int kHop = 48;
constexpr int kOutHop = kHop * 2;  // output_time_stride 2
constexpr int kClasses = 42;
constexpr int kBlank = 41;
constexpr int kSpace = 40;
const char kChars[] = ",./0123456789?ABCDEFGHIJKLMNOPQRSTUVWXYZ ";
constexpr double kNoiseQuantile = 0.9;
constexpr double kPitch = 800.0;

// Aus decode_morse.py.
constexpr double kMaxSegmentSeconds = 12.0;
constexpr double kMinPendingSeconds = 2.0;
// Latency: measured on a Galaxy Tab Active3 with the 14 WPM test signal. 2.0 s / 1.0 s gave
// 2.6 s delay, 1.0 s / 0.5 s gives 1.4 s with identical text and about 20 % of one core.
// The guard must stay longer than a word gap (0.84 s at 10 WPM), otherwise spaces get lost.
constexpr double kStepSeconds = 0.5;
constexpr double kLeftContextSeconds = 4.0;
constexpr double kFreezeGuardSeconds = 1.0;
constexpr double kLeftRampSeconds = 2.0;
constexpr double kRightRampSeconds = 1.0;
constexpr int kWordBoundaryBlankHops = 134;
constexpr float kMinViewWeight = 1e-3f;
constexpr float kUncoveredLogProb = -30.0f;
constexpr double kNoiseMinRelativeToPeak = 1e-3;
constexpr double kNoiseMin = 1e-5;

// Vorlauf fuer einen neuen Kanal: das Signal ist schon eine Weile da, wenn
// der Tracker ihn oeffnet.
constexpr double kPrerollSeconds = 2.0;

struct ModelSpec {
  int startBin;  // erstes Bin bei 12,5 Hz je Bin
  int bins;
  double halfWidth;  // Tiefpass vor dem Netz, Hz
};
constexpr ModelSpec kNarrow{63, 3, 100.0};   // 787,5-812,5 Hz
// Das breite Modell sieht 400-1200 Hz, bekommt aber nur +-150 Hz um das
// Signal: so liest es auch 70 Hz neben dem Pitch noch sauber, und ein
// Nachbar 250 Hz daneben funkt nicht hinein (mit +-420 Hz las es dann
// beide durcheinander; das schmale Modell verliert das Signal schon bei
// 20 Hz Abweichung).
constexpr ModelSpec kWide{32, 65, 150.0};

// ---------------------------------------------------------------- Filter

struct Biquad {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;

  void lowpass(double fc, double fs, double q) {
    const double w = 2 * kPi * fc / fs;
    const double alpha = std::sin(w) / (2 * q);
    const double c = std::cos(w);
    const double a0 = 1 + alpha;
    b0 = (1 - c) / 2 / a0;
    b1 = (1 - c) / a0;
    b2 = (1 - c) / 2 / a0;
    a1 = -2 * c / a0;
    a2 = (1 - alpha) / a0;
  }

  double run(double x) {
    const double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = y;
    return y;
  }
};

struct Lowpass4 {
  Biquad s1, s2;
  void init(double fc, double fs) {
    s1.lowpass(fc, fs, 0.54119610);
    s2.lowpass(fc, fs, 1.30656296);
  }
  double run(double x) { return s2.run(s1.run(x)); }
};

// ------------------------------------------------------------ Spektrogramm

// FFT mit 256 Punkten, iterativ, fuer das Spektrogramm.
struct Fft256 {
  double cosT[kFft / 2], sinT[kFft / 2];
  int rev[kFft];
  float window[kFft];

  Fft256() {
    for (int k = 0; k < kFft / 2; ++k) {
      cosT[k] = std::cos(2 * kPi * k / kFft);
      sinT[k] = -std::sin(2 * kPi * k / kFft);
    }
    int bits = 0;
    while ((1 << bits) < kFft) ++bits;
    for (int i = 0; i < kFft; ++i) {
      int r = 0;
      for (int b = 0; b < bits; ++b) r |= ((i >> b) & 1) << (bits - 1 - b);
      rev[i] = r;
    }
    // np.hanning(257)[:-1]
    for (int n = 0; n < kFft; ++n) {
      window[n] = static_cast<float>(0.5 - 0.5 * std::cos(2 * kPi * n / kFft));
    }
  }

  void run(const float* x, double* re, double* im) const {
    for (int i = 0; i < kFft; ++i) {
      re[rev[i]] = x[i] * window[i];
      im[rev[i]] = 0;
    }
    for (int len = 2; len <= kFft; len <<= 1) {
      const int half = len / 2, step = kFft / len;
      for (int i = 0; i < kFft; i += len) {
        for (int j = 0; j < half; ++j) {
          const double wr = cosT[j * step], wi = sinT[j * step];
          const int a = i + j, b = a + half;
          const double tr = re[b] * wr - im[b] * wi;
          const double ti = re[b] * wi + im[b] * wr;
          re[b] = re[a] - tr;
          im[b] = im[a] - ti;
          re[a] += tr;
          im[a] += ti;
        }
      }
    }
  }
};

const Fft256& fft() {
  static const Fft256 f;
  return f;
}

// Betragsspektrogramm [frames][spec.bins], normiert wie im Beispiel
// (noise_q90_log1p). Leer, wenn der Ausschnitt zu kurz ist.
std::vector<float> spectrogram(const std::vector<float>& audio,
                               const ModelSpec& spec, int& frames) {
  frames = 0;
  const int n = static_cast<int>(audio.size());
  const int pad = kFft / 2;
  if (n < kFft || n <= pad) return {};

  // np.pad(mode="reflect"): der Rand selbst wird nicht wiederholt.
  std::vector<float> x(n + 2 * pad);
  for (int i = 0; i < pad; ++i) x[i] = audio[pad - i];
  std::copy(audio.begin(), audio.end(), x.begin() + pad);
  for (int j = 0; j < pad; ++j) x[pad + n + j] = audio[n - 2 - j];

  frames = 1 + (static_cast<int>(x.size()) - kFft) / kHop;
  std::vector<float> out(static_cast<size_t>(frames) * spec.bins);
  double re[kFft], im[kFft];
  for (int f = 0; f < frames; ++f) {
    fft().run(x.data() + static_cast<size_t>(f) * kHop, re, im);
    for (int b = 0; b < spec.bins; ++b) {
      const int k = spec.startBin + b;
      out[static_cast<size_t>(f) * spec.bins + b] =
          static_cast<float>(std::sqrt(re[k] * re[k] + im[k] * im[k]));
    }
  }

  std::vector<float> sorted(out);
  const size_t qi = static_cast<size_t>(
      std::floor(kNoiseQuantile * static_cast<double>(sorted.size() - 1)));
  std::nth_element(sorted.begin(), sorted.begin() + qi, sorted.end());
  const double atQ = sorted[qi];
  const double peak = *std::max_element(out.begin(), out.end());
  const double rayleigh = std::sqrt(-2.0 * std::log(1.0 - kNoiseQuantile));
  const double noise = std::max({atQ / rayleigh, peak * kNoiseMinRelativeToPeak, kNoiseMin});
  for (auto& v : out) v = static_cast<float>(std::log1p(v / noise));
  return out;
}

// ---------------------------------------------------------------- Stitcher

double smoothstep(double v) {
  const double t = std::min(1.0, std::max(0.0, v));
  return t * t * (3.0 - 2.0 * t);
}

void logSoftmaxRow(float* row) {
  float peak = row[0];
  for (int c = 1; c < kClasses; ++c) peak = std::max(peak, row[c]);
  double sum = 0;
  for (int c = 0; c < kClasses; ++c) sum += std::exp(static_cast<double>(row[c] - peak));
  const float norm = peak + static_cast<float>(std::log(sum));
  for (int c = 0; c < kClasses; ++c) row[c] -= norm;
}

struct Span {
  int index;  // in kChars
  long long start, end;
};

enum class Symbol { none, character, space };

// PosteriorStitcher aus decode_morse.py: ueberlappende Fenster gewichtet
// mitteln, gierig decodieren und nur festschreiben, was nicht mehr wackelt.
class Stitcher {
 public:
  const double fps = static_cast<double>(kRate) / kOutHop;
  const long long maxSegmentSamples = static_cast<long long>(kMaxSegmentSeconds * kRate);
  const long long leftContextFrames = std::llround(kLeftContextSeconds * kRate / kOutHop);
  const long long freezeGuardFrames = std::llround(kFreezeGuardSeconds * kRate / kOutHop);
  const long long wordBoundaryFrames = (kWordBoundaryBlankHops + 1) / 2;

  long long contextStartFrame() const {
    return std::max<long long>(0, frozenEnd_ - leftContextFrames);
  }

  long long windowStartFrame(long long endSample) const {
    const long long fromLength = static_cast<long long>(
        std::ceil(static_cast<double>(endSample - maxSegmentSamples) / kOutHop));
    return std::max(contextStartFrame(), fromLength);
  }

  void addWindow(long long startFrame, const float* logits, int count, bool isFinal) {
    if (count <= 0) {
      if (isFinal) frozenEnd_ = coveredEnd_;
      return;
    }
    const long long endFrame = startFrame + count;
    ensureRows(endFrame);
    const std::vector<float> lp = dilatedLogProbs(logits, count);
    const long long first = std::max<long long>(0, frozenEnd_ - startFrame);
    for (long long f = first; f < count; ++f) {
      const double left =
          startFrame == 0 ? 1.0 : smoothstep(f / fps / kLeftRampSeconds);
      const double right =
          isFinal ? 1.0 : smoothstep((count - 1 - f) / fps / kRightRampSeconds);
      const float w = std::max(kMinViewWeight, static_cast<float>(left * right));
      const size_t row = static_cast<size_t>(startFrame + f - rowBase_);
      for (int c = 0; c < kClasses; ++c) {
        sums_[row * kClasses + c] += w * lp[static_cast<size_t>(f) * kClasses + c];
      }
      weights_[row] += w;
    }
    coveredEnd_ = std::max(coveredEnd_, endFrame);
    frozenEnd_ = isFinal ? coveredEnd_ : std::max(frozenEnd_, endFrame - freezeGuardFrames);
  }

  // Was jetzt fest ist, mit Leerzeichen davor, wenn ein neues Wort beginnt.
  std::string take(bool isFinal) {
    const long long start = committedEnd_;
    if (coveredEnd_ - start <= 0) return {};

    const bool startsWord = !hasCommitted_ || previous_ == Symbol::space;
    std::vector<int> argmax;
    std::vector<Span> spans = decodeGreedy(readScores(start, coveredEnd_), argmax);
    for (auto& s : spans) {
      s.start += start;
      s.end += start;
    }

    const long long limit =
        isFinal ? std::numeric_limits<long long>::max() : frozenEnd_;
    size_t committed = 0;
    for (size_t i = 0; i < spans.size(); ++i) {
      if (spans[i].end + 1 >= limit) break;
      if (spans[i].index != kSpace) committed = i + 1;
    }

    std::string out;
    if (committed > 0) {
      bool leadingSpace = startsWord;
      bool pendingSpace = false;
      std::string text;
      for (size_t i = 0; i < committed; ++i) {
        if (spans[i].index == kSpace) {
          if (text.empty()) {
            leadingSpace = true;
          } else {
            pendingSpace = true;
          }
          continue;
        }
        if (pendingSpace) {
          text.push_back(' ');
          pendingSpace = false;
        }
        text.push_back(kChars[spans[i].index]);
      }
      out = (leadingSpace && hasTranscript_ ? " " : "") + text;
      if (!text.empty()) hasTranscript_ = true;
      hasCommitted_ = true;
      committedEnd_ = spans[committed - 1].end + 1;
      previous_ = Symbol::character;
      blankFrames_ = 0;
    }

    long long nextCharacter = std::numeric_limits<long long>::max();
    for (size_t i = committed; i < spans.size(); ++i) {
      if (spans[i].index != kSpace) {
        nextCharacter = spans[i].start;
        break;
      }
    }
    const long long releaseEnd =
        std::min(isFinal ? coveredEnd_ : frozenEnd_, nextCharacter) - 1;
    Symbol previous = previous_;
    long long blanks = blankFrames_;
    for (long long f = committedEnd_; f < releaseEnd; ++f) {
      if (argmax[static_cast<size_t>(f - start)] == kSpace) {
        previous = Symbol::space;
        blanks = 0;
      } else {
        ++blanks;
      }
    }
    if (releaseEnd > committedEnd_) {
      previous_ = previous;
      blankFrames_ = blanks;
      committedEnd_ = releaseEnd;
    }
    dropRowsBefore(committedEnd_);
    return out;
  }

 private:
  long long rowBase_ = 0, coveredEnd_ = 0, frozenEnd_ = 0, committedEnd_ = 0;
  Symbol previous_ = Symbol::none;
  long long blankFrames_ = 0;
  bool hasCommitted_ = false;
  bool hasTranscript_ = false;
  std::vector<float> sums_;
  std::vector<float> weights_;

  static std::vector<float> dilatedLogProbs(const float* logits, int count) {
    std::vector<float> lp(logits, logits + static_cast<size_t>(count) * kClasses);
    for (int t = 0; t < count; ++t) logSoftmaxRow(&lp[static_cast<size_t>(t) * kClasses]);
    std::vector<float> d(lp.size());
    for (int t = 0; t < count; ++t) {
      for (int c = 0; c < kClasses; ++c) {
        float m = lp[static_cast<size_t>(t) * kClasses + c];
        if (c != kBlank) {
          if (t > 0) m = std::max(m, lp[static_cast<size_t>(t - 1) * kClasses + c]);
          if (t + 1 < count) m = std::max(m, lp[static_cast<size_t>(t + 1) * kClasses + c]);
        }
        d[static_cast<size_t>(t) * kClasses + c] = m;
      }
      logSoftmaxRow(&d[static_cast<size_t>(t) * kClasses]);
    }
    return d;
  }

  void ensureRows(long long endFrame) {
    const long long missing = endFrame - rowBase_ - static_cast<long long>(weights_.size());
    if (missing <= 0) return;
    weights_.resize(weights_.size() + static_cast<size_t>(missing), 0.0f);
    sums_.resize(weights_.size() * kClasses, 0.0f);
  }

  void dropRowsBefore(long long frame) {
    const long long drop =
        std::min(frame - rowBase_, static_cast<long long>(weights_.size()));
    if (drop <= 0) return;
    weights_.erase(weights_.begin(), weights_.begin() + static_cast<size_t>(drop));
    sums_.erase(sums_.begin(), sums_.begin() + static_cast<size_t>(drop) * kClasses);
    rowBase_ += drop;
  }

  std::vector<float> readScores(long long start, long long end) const {
    const size_t n = static_cast<size_t>(end - start);
    std::vector<float> scores(n * kClasses, kUncoveredLogProb);
    for (size_t t = 0; t < n; ++t) {
      scores[t * kClasses + kBlank] = 0.0f;
      const long long row = start + static_cast<long long>(t) - rowBase_;
      if (row < 0 || row >= static_cast<long long>(weights_.size())) continue;
      const float w = weights_[static_cast<size_t>(row)];
      if (w <= 0) continue;
      for (int c = 0; c < kClasses; ++c) {
        scores[t * kClasses + c] = sums_[static_cast<size_t>(row) * kClasses + c] / w;
      }
    }
    return scores;
  }

  // decode_ctc_greedy: lange Pausen zwischen zwei Zeichen werden zum
  // Wortabstand.
  std::vector<Span> decodeGreedy(const std::vector<float>& scores,
                                 std::vector<int>& argmax) const {
    const size_t n = scores.size() / kClasses;
    argmax.assign(n, kBlank);
    for (size_t t = 0; t < n; ++t) {
      const float* row = &scores[t * kClasses];
      argmax[t] = static_cast<int>(std::max_element(row, row + kClasses) - row);
    }
    std::vector<int> idx(argmax);

    int previous = previous_ == Symbol::character ? -2
                   : previous_ == Symbol::space   ? kSpace
                                                  : -1;
    size_t t = 0;
    while (t < n) {
      if (idx[t] != kBlank) {
        previous = idx[t];
        ++t;
        continue;
      }
      const size_t runStart = t;
      while (t < n && idx[t] == kBlank) ++t;
      const int following = t < n ? idx[t] : -1;
      const long long runLength = static_cast<long long>(t - runStart) +
                                  (runStart == 0 ? blankFrames_ : 0);
      if (runLength >= wordBoundaryFrames && previous != -1 && previous != kSpace &&
          following >= 0 && following != kSpace) {
        std::fill(idx.begin() + runStart, idx.begin() + t, kSpace);
      }
    }

    std::vector<Span> spans;
    int previousIndex = -1;
    long long active = -1;
    for (size_t f = 0; f < n; ++f) {
      const int index = idx[f];
      if (index == kBlank) {
        previousIndex = -1;
        active = -1;
        continue;
      }
      if (index == previousIndex) {
        if (active >= 0) spans[static_cast<size_t>(active)].end = static_cast<long long>(f);
        continue;
      }
      previousIndex = index;
      if (index > kSpace) {
        active = -1;
        continue;
      }
      spans.push_back({index, static_cast<long long>(f), static_cast<long long>(f)});
      active = static_cast<long long>(spans.size()) - 1;
    }
    return spans;
  }
};

// -------------------------------------------------------------- ONNX

std::string g_lastError;

struct Onnx {
  void* dll = nullptr;
  const OrtApi* api = nullptr;
  OrtEnv* env = nullptr;
  OrtSessionOptions* options = nullptr;
  OrtMemoryInfo* memory = nullptr;

  bool check(OrtStatus* status, std::string& err) {
    if (status == nullptr) return true;
    err = api->GetErrorMessage(status);
    api->ReleaseStatus(status);
    return false;
  }

#ifdef _WIN32
  // Ein onnxruntime.dll in System32 (Windows ML) hat eine andere Version:
  // darum mit vollem Pfad aus dem Ordner der exe laden.
  static constexpr const char* kLib = "onnxruntime.dll";

  static void* openLib(std::string& why) {
    wchar_t path[MAX_PATH];
    const DWORD n = GetModuleFileNameW(nullptr, path, MAX_PATH);
    std::wstring dir(path, n);
    dir.erase(dir.find_last_of(L"\\/") + 1);
    HMODULE h = LoadLibraryExW((dir + L"onnxruntime.dll").c_str(), nullptr,
                               LOAD_WITH_ALTERED_SEARCH_PATH);
    if (h == nullptr) why = "Fehler " + std::to_string(GetLastError());
    return h;
  }

  static void* symbol(void* lib, const char* name) {
    return reinterpret_cast<void*>(GetProcAddress(static_cast<HMODULE>(lib), name));
  }
#else
  static constexpr const char* kLib = "libonnxruntime.so";

  static void* openLib(std::string& why) {
    void* h = dlopen(kLib, RTLD_NOW | RTLD_LOCAL);
    if (h == nullptr) {
      const char* e = dlerror();
      why = e ? e : "?";
    }
    return h;
  }

  static void* symbol(void* lib, const char* name) { return dlsym(lib, name); }
#endif

  bool init(std::string& err) {
    std::string why;
    dll = openLib(why);
    if (dll == nullptr) {
      err = std::string(kLib) + " fehlt: " + why;
      return false;
    }
    using GetBase = const OrtApiBase*(ORT_API_CALL*)();
    auto getBase = reinterpret_cast<GetBase>(symbol(dll, "OrtGetApiBase"));
    if (getBase == nullptr) {
      err = std::string(kLib) + " ist unbrauchbar";
      return false;
    }
    api = getBase()->GetApi(ORT_API_VERSION);
    if (api == nullptr) {
      err = std::string(kLib) + " hat die falsche Version";
      return false;
    }
    return check(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "deepcw", &env), err) &&
           check(api->CreateSessionOptions(&options), err) &&
           check(api->SetIntraOpNumThreads(options, 2), err) &&
           check(api->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL), err) &&
           check(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory),
                 err);
  }

  OrtSession* load(const std::string& model, std::string& err) {
    OrtSession* session = nullptr;
#ifdef _WIN32
    // ORTCHAR_T ist hier wchar_t: der Pfad kommt als UTF-8.
    const int len = MultiByteToWideChar(CP_UTF8, 0, model.c_str(), -1, nullptr, 0);
    std::wstring path(len > 0 ? len - 1 : 0, L'\0');
    if (len > 1) MultiByteToWideChar(CP_UTF8, 0, model.c_str(), -1, path.data(), len);
    if (!check(api->CreateSession(env, path.c_str(), options, &session), err)) {
#else
    if (!check(api->CreateSession(env, model.c_str(), options, &session), err)) {
#endif
      return nullptr;
    }
    return session;
  }

  // Rechnet [1, 1, frames, bins] -> logits [steps][kClasses].
  bool run(OrtSession* session, std::vector<float>& input, int frames, int bins,
           std::vector<float>& logits, int& steps, std::string& err) {
    steps = 0;
    const int64_t shape[4] = {1, 1, frames, bins};
    OrtValue* in = nullptr;
    if (!check(api->CreateTensorWithDataAsOrtValue(
                   memory, input.data(), input.size() * sizeof(float), shape, 4,
                   ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in),
               err)) {
      return false;
    }
    const char* inName = "spectrogram";
    const char* outName = "log_probs";
    OrtValue* out = nullptr;
    const bool ok = check(api->Run(session, nullptr, &inName, &in, 1, &outName, 1, &out), err);
    api->ReleaseValue(in);
    if (!ok) return false;

    OrtTensorTypeAndShapeInfo* info = nullptr;
    float* data = nullptr;
    size_t dims = 0;
    int64_t outShape[3] = {0, 0, 0};
    bool good = check(api->GetTensorTypeAndShape(out, &info), err) &&
                check(api->GetDimensionsCount(info, &dims), err) && dims == 3 &&
                check(api->GetDimensions(info, outShape, 3), err) &&
                check(api->GetTensorMutableData(out, reinterpret_cast<void**>(&data)), err);
    if (info != nullptr) api->ReleaseTensorTypeAndShapeInfo(info);
    if (good && outShape[2] != kClasses) {
      err = "Modell liefert unerwartete Klassen";
      good = false;
    }
    if (good) {
      steps = static_cast<int>(outShape[1]);
      logits.assign(data, data + static_cast<size_t>(steps) * kClasses);
    }
    api->ReleaseValue(out);
    return good;
  }

  void release() {
    if (api != nullptr) {
      if (memory != nullptr) api->ReleaseMemoryInfo(memory);
      if (options != nullptr) api->ReleaseSessionOptions(options);
      if (env != nullptr) api->ReleaseEnv(env);
    }
    memory = nullptr;
    options = nullptr;
    env = nullptr;
    // Die DLL bleibt geladen: ONNX Runtime raeumt beim Entladen nicht
    // zuverlaessig auf, und sie wird beim naechsten Mal wieder gebraucht.
  }
};

// ---------------------------------------------------------------- Kanal

struct Channel {
  Channel(float hz, int inputRate, bool wideModel)
      : wide(wideModel), spec(wideModel ? kWide : kNarrow), ratio(static_cast<double>(inputRate) / kRate) {
    i.init(spec.halfWidth, inputRate);
    q.init(spec.halfWidth, inputRate);
    tune(hz, inputRate);
    nextOut = ratio;
    nextEnd = static_cast<long long>(kMinPendingSeconds * kRate);
  }

  // Darf aus jedem Faden kommen (cwsk_retune); der Rechenfaden uebernimmt
  // den neuen Schritt beim naechsten process().
  void tune(float hz, int inputRate) {
    step.store(2 * kPi * hz / inputRate, std::memory_order_relaxed);
  }

  // Mischen, filtern, auf 3200 Hz bringen, bei 800 Hz hinstellen. Nur im
  // Rechenfaden. Der Oszillator dreht per komplexer Multiplikation statt
  // cos/sin je Sample (bei 12 kHz und mehreren Kanaelen der groesste
  // Posten); alle 1024 Samples wird die Laenge nachnormiert.
  void process(const float* x, int n) {
    const double st = step.load(std::memory_order_relaxed);
    if (st != rotStep) {
      rotStep = st;
      rotC = std::cos(st);
      rotS = std::sin(st);
    }
    for (int k = 0; k < n; ++k) {
      const double si = i.run(x[k] * oscC);
      const double sq = q.run(-x[k] * oscS);
      const double c = oscC * rotC - oscS * rotS;
      oscS = oscS * rotC + oscC * rotS;
      oscC = c;
      if ((++renorm & 1023) == 0) {
        const double m = 1.0 / std::sqrt(oscC * oscC + oscS * oscS);
        oscC *= m;
        oscS *= m;
      }
      ++inCount;
      // Die Ausgabe liegt zwischen dem vorigen und diesem Sample: linear
      // einsetzen (das Signal ist hier schmal und weit ueberabgetastet).
      while (nextOut <= static_cast<double>(inCount)) {
        const double frac = nextOut - static_cast<double>(inCount - 1);
        const double vi = prevI + (si - prevI) * frac;
        const double vq = prevQ + (sq - prevQ) * frac;
        // Re{(I + jQ) e^(j 2pi 800 n / 3200)}: die Phase dreht in
        // Vierteln.
        double v = 0;
        switch (outCount & 3) {
          case 0: v = vi; break;
          case 1: v = -vq; break;
          case 2: v = -vi; break;
          default: v = vq; break;
        }
        audio.push_back(static_cast<float>(2 * v));
        ++outCount;
        nextOut += ratio;
      }
      prevI = si;
      prevQ = sq;
    }
  }

  // Alles vor [sample] wird nicht mehr gebraucht.
  void dropBefore(long long sample) {
    const long long drop = std::min<long long>(
        sample - audioBase, static_cast<long long>(audio.size()));
    if (drop <= 0) return;
    audio.erase(audio.begin(), audio.begin() + static_cast<size_t>(drop));
    audioBase += drop;
  }

  long long total() const { return audioBase + static_cast<long long>(audio.size()); }

  const bool wide;
  const ModelSpec spec;
  const double ratio;

  // Mischer und Filter; nur im Rechenfaden ([step] auch von aussen).
  std::atomic<double> step{0};
  double rotStep = std::numeric_limits<double>::quiet_NaN();
  double rotC = 1, rotS = 0;
  double oscC = 1, oscS = 0;
  unsigned renorm = 0;

  // Vorlauf beim Oeffnen; der Rechenfaden mischt ihn vor dem naechsten
  // Block ein.
  std::vector<float> pre;
  Lowpass4 i, q;
  double prevI = 0, prevQ = 0;
  long long inCount = 0;
  double nextOut = 0;
  long long outCount = 0;
  std::vector<float> audio;  // 3200 Hz, ab audioBase
  long long audioBase = 0;
  long long nextEnd = 0;  // Ende des naechsten Fensters
  std::string text;
  bool closed = false;

  // Nur der Rechenfaden.
  Stitcher stitcher;
};

// ---------------------------------------------------------------- Decoder

struct Deep {
  explicit Deep(int rate) : inputRate(rate), history(static_cast<size_t>(rate * kPrerollSeconds)) {}

  ~Deep() {
    {
      std::lock_guard<std::mutex> lock(mu);
      stop = true;
    }
    wake.notify_all();
    if (worker.joinable()) worker.join();
    if (onnx.api != nullptr) {
      if (narrow != nullptr) onnx.api->ReleaseSession(narrow);
      if (wide != nullptr) onnx.api->ReleaseSession(wide);
    }
    onnx.release();
  }

  int inputRate;
  Onnx onnx;
  OrtSession* narrow = nullptr;
  OrtSession* wide = nullptr;

  std::mutex mu;
  std::condition_variable wake;
  bool stop = false;
  std::thread worker;
  int nextId = 1;
  std::map<int, std::shared_ptr<Channel>> channels;

  std::vector<float> history;
  size_t head = 0;
  bool full = false;

  // Noch nicht gemischte NF; cwsk_process haengt an, der Rechenfaden holt
  // sie ab. Hoechstens [kMaxInboxSeconds], sonst faellt Altes weg.
  std::vector<float> inbox;
  static constexpr double kMaxInboxSeconds = 5.0;

  void remember(const float* x, int n) {
    for (int k = 0; k < n; ++k) {
      history[head] = x[k];
      if (++head == history.size()) {
        head = 0;
        full = true;
      }
    }
  }

  std::vector<float> preroll() const {
    if (!full) return std::vector<float>(history.begin(), history.begin() + head);
    std::vector<float> out(history.begin() + head, history.end());
    out.insert(out.end(), history.begin(), history.begin() + head);
    return out;
  }

  int open(float hz, bool wideModel) {
    auto c = std::make_shared<Channel>(hz, inputRate, wideModel);
    std::lock_guard<std::mutex> lock(mu);
    // Vorlauf nur bis dorthin, wo der Rechenfaden schon ist: was noch im
    // Eingang liegt, bekommt der Kanal mit dem naechsten Block.
    c->pre = preroll();
    const size_t pending = std::min(c->pre.size(), inbox.size());
    c->pre.resize(c->pre.size() - pending);
    const int id = nextId++;
    channels[id] = std::move(c);
    return id;
  }

  // Der Rechenfaden: erst die neue NF in alle Kanaele mischen (frueher im
  // Aufrufer, also im Dart-UI-Faden), dann je Kanal hoechstens ein Fenster.
  void loop() {
    std::vector<float> segment, logits, block;
    while (true) {
      std::vector<std::shared_ptr<Channel>> work;
      {
        std::unique_lock<std::mutex> lock(mu);
        if (inbox.empty()) wake.wait_for(lock, std::chrono::milliseconds(50));
        if (stop) return;
        block.swap(inbox);
        inbox.clear();
        for (auto& kv : channels) work.push_back(kv.second);
      }
      for (auto& c : work) {
        if (!c->pre.empty()) {
          c->process(c->pre.data(), static_cast<int>(c->pre.size()));
          c->pre.clear();
          c->pre.shrink_to_fit();
        }
        if (!block.empty()) c->process(block.data(), static_cast<int>(block.size()));
      }
      for (auto& c : work) step(*c, segment, logits);
    }
  }

  void step(Channel& c, std::vector<float>& segment, std::vector<float>& logits) {
    long long startFrame = 0;
    {
      std::lock_guard<std::mutex> lock(mu);
      if (c.closed || stop) return;
      const long long total = c.total();
      if (total < c.nextEnd) return;
      // Kommt der Rechner nicht hinterher, wird uebersprungen statt
      // immer weiter zurueckzuliegen.
      if (total - c.nextEnd > 3 * kRate) c.nextEnd = total;
      const long long end = c.nextEnd;
      startFrame = c.stitcher.windowStartFrame(end);
      long long startSample = startFrame * kOutHop;
      if (startSample < c.audioBase) {
        startFrame = (c.audioBase + kOutHop - 1) / kOutHop;
        startSample = startFrame * kOutHop;
      }
      segment.assign(c.audio.begin() + static_cast<size_t>(startSample - c.audioBase),
                     c.audio.begin() + static_cast<size_t>(end - c.audioBase));
      c.nextEnd += static_cast<long long>(kStepSeconds * kRate);
    }

    int frames = 0;
    std::vector<float> spec = spectrogram(segment, c.spec, frames);
    if (spec.empty()) return;
    int steps = 0;
    std::string err;
    OrtSession* session = c.wide ? wide : narrow;
    if (!onnx.run(session, spec, frames, c.spec.bins, logits, steps, err)) {
      std::lock_guard<std::mutex> lock(mu);
      g_lastError = err;
      return;
    }
    c.stitcher.addWindow(startFrame, logits.data(), steps, false);
    const std::string more = c.stitcher.take(false);

    std::lock_guard<std::mutex> lock(mu);
    if (!more.empty()) {
      c.text += more;
      if (c.text.size() > 4096) c.text.erase(0, c.text.size() - 4096);
    }
    const long long keepFrom = std::min(
        c.stitcher.contextStartFrame() * kOutHop, c.nextEnd - c.stitcher.maxSegmentSamples);
    c.dropBefore(keepFrom);
  }
};

}  // namespace

// Neuer Decoder fuer NF mit [sampleRate]. Laedt ONNX Runtime und beide
// Modelle; null bei Fehler, dann sagt cwsk_last_error warum.
CWSK_API void* cwsk_create_in(int sampleRate, const char* modelDir) {
  g_lastError.clear();
  if (modelDir == nullptr) {
    g_lastError = "Kein Modellordner";
    return nullptr;
  }
  if (sampleRate < 8000) {
    g_lastError = "Abtastrate zu klein";
    return nullptr;
  }
  auto d = std::make_unique<Deep>(sampleRate);
  std::string err;
  if (!d->onnx.init(err)) {
    g_lastError = err;
    return nullptr;
  }
  std::string models(modelDir);
  if (!models.empty() && models.back() != '/') models += '/';
  d->narrow = d->onnx.load(models + "model_narrow.onnx", err);
  if (d->narrow != nullptr) d->wide = d->onnx.load(models + "model.onnx", err);
  if (d->narrow == nullptr || d->wide == nullptr) {
    g_lastError = "Modell laesst sich nicht laden: " + err;
    return nullptr;
  }
  Deep* raw = d.release();
  raw->worker = std::thread([raw] { raw->loop(); });
  return raw;
}

CWSK_API void cwsk_destroy(void* h) { delete static_cast<Deep*>(h); }

// Ein Kanal fuer ein Signal bei [hz] im breiten Rufzeichen-Bereich
// (schmales Modell); gibt seine Nummer (ab 1), 0 bei Fehler.
CWSK_API int cwsk_open(void* h, float hz) {
  return h == nullptr ? 0 : static_cast<Deep*>(h)->open(hz, false);
}

// Der QSO-Kanal bei [hz] (breites Modell, liest genauer).
CWSK_API int cwsk_open_focus(void* h, float hz) {
  return h == nullptr ? 0 : static_cast<Deep*>(h)->open(hz, true);
}

CWSK_API void cwsk_close(void* h, int id) {
  if (h == nullptr) return;
  auto* d = static_cast<Deep*>(h);
  std::lock_guard<std::mutex> lock(d->mu);
  auto it = d->channels.find(id);
  if (it == d->channels.end()) return;
  it->second->closed = true;
  d->channels.erase(it);
}

CWSK_API void cwsk_retune(void* h, int id, float hz) {
  if (h == nullptr) return;
  auto* d = static_cast<Deep*>(h);
  std::lock_guard<std::mutex> lock(d->mu);
  auto it = d->channels.find(id);
  if (it != d->channels.end()) it->second->tune(hz, d->inputRate);
}

// Nur ablegen - gemischt wird im Rechenfaden. Der Aufrufer (Dart-UI-Faden)
// kopiert damit nur noch den Block.
CWSK_API void cwsk_process(void* h, const float* samples, int n) {
  if (h == nullptr || samples == nullptr || n <= 0) return;
  auto* d = static_cast<Deep*>(h);
  {
    std::lock_guard<std::mutex> lock(d->mu);
    d->inbox.insert(d->inbox.end(), samples, samples + n);
    const size_t cap = static_cast<size_t>(d->inputRate * Deep::kMaxInboxSeconds);
    if (d->inbox.size() > cap) {
      d->inbox.erase(d->inbox.begin(), d->inbox.end() - static_cast<long>(cap));
    }
    d->remember(samples, n);
  }
  d->wake.notify_one();
}

CWSK_API int cwsk_take_text(void* h, int id, char* buf, int cap) {
  if (h == nullptr || buf == nullptr || cap <= 0) return 0;
  auto* d = static_cast<Deep*>(h);
  std::lock_guard<std::mutex> lock(d->mu);
  auto it = d->channels.find(id);
  if (it == d->channels.end()) return 0;
  std::string& text = it->second->text;
  const int n = static_cast<int>(std::min(text.size(), static_cast<size_t>(cap)));
  std::memcpy(buf, text.data(), n);
  text.erase(0, n);
  return n;
}

// Das Netz schaetzt kein Tempo.
CWSK_API float cwsk_wpm(void*, int) { return 0.0f; }

// Warum cwsk_create null lieferte oder zuletzt etwas schiefging.
CWSK_API int cwsk_last_error(char* buf, int cap) {
  if (buf == nullptr || cap <= 0) return 0;
  const int n = static_cast<int>(std::min(g_lastError.size(), static_cast<size_t>(cap)));
  std::memcpy(buf, g_lastError.data(), n);
  return n;
}
