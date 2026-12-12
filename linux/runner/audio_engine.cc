#include "audio_engine.h"

#include <pulse/pulseaudio.h>
#include <pulse/simple.h>

#include <chrono>
#include <cstring>
#include <future>

#include "lang.h"

namespace saq {

namespace {

constexpr int kBlock = 480;              // 10 ms per read
constexpr uint32_t kPlayBuffer = 9600;   // 200 ms queue
constexpr uint32_t kPlayPrebuf = 1920;   // 40 ms before playback starts
constexpr pa_usec_t kPlayMax = 150000;   // drop above (clock drift)

int64_t IdOf(const std::string& name) {
  uint32_t h = 2166136261u;  // FNV-1a
  for (unsigned char c : name) {
    h ^= c;
    h *= 16777619u;
  }
  return static_cast<int64_t>(h & 0x7fffffff);
}

std::string PaText(int err) {
  if (err == PA_ERR_CONNECTIONREFUSED || err == PA_ERR_INVALIDSERVER) {
    return Tr("Kein Audioserver (PulseAudio/PipeWire) erreichbar",
              "No audio server (PulseAudio/PipeWire) reachable",
              "Ingen ljudserver (PulseAudio/PipeWire) kan nås");
  }
  if (err == PA_ERR_NOENTITY) {
    return Tr("Audiogerät nicht gefunden", "Audio device not found", "Ljudenheten hittades inte");
  }
  if (err == PA_ERR_KILLED || err == PA_ERR_CONNECTIONTERMINATED) {
    return Tr("Audioserver hat die Verbindung beendet", "Audio server closed the connection",
              "Ljudservern stängde anslutningen");
  }
  return pa_strerror(err);
}

/// Short synchronous session with the PulseAudio server for queries.
class PaQuery {
 public:
  PaQuery() {
    loop_ = pa_mainloop_new();
    if (loop_ == nullptr) return;
    ctx_ = pa_context_new(pa_mainloop_get_api(loop_), "SAQ Listener");
    if (ctx_ == nullptr || pa_context_connect(ctx_, nullptr, PA_CONTEXT_NOAUTOSPAWN, nullptr) < 0) {
      return;
    }
    for (;;) {
      const pa_context_state_t s = pa_context_get_state(ctx_);
      if (s == PA_CONTEXT_READY) {
        ready_ = true;
        return;
      }
      if (!PA_CONTEXT_IS_GOOD(s) || pa_mainloop_iterate(loop_, 1, nullptr) < 0) return;
    }
  }

  ~PaQuery() {
    if (ctx_ != nullptr) {
      pa_context_disconnect(ctx_);
      pa_context_unref(ctx_);
    }
    if (loop_ != nullptr) pa_mainloop_free(loop_);
  }

  bool ready() const { return ready_; }
  pa_context* ctx() const { return ctx_; }

  /// Runs the main loop until [op] is done.
  void Wait(pa_operation* op) {
    if (op == nullptr) return;
    while (pa_operation_get_state(op) == PA_OPERATION_RUNNING) {
      if (pa_mainloop_iterate(loop_, 1, nullptr) < 0) break;
    }
    pa_operation_unref(op);
  }

 private:
  pa_mainloop* loop_ = nullptr;
  pa_context* ctx_ = nullptr;
  bool ready_ = false;
};

/// Description of the default output device, empty if unknown.
std::string DefaultSinkLabel() {
  PaQuery q;
  if (!q.ready()) return {};
  std::string sink;
  q.Wait(pa_context_get_server_info(
      q.ctx(),
      [](pa_context*, const pa_server_info* i, void* u) {
        if (i != nullptr && i->default_sink_name != nullptr) {
          *static_cast<std::string*>(u) = i->default_sink_name;
        }
      },
      &sink));
  if (sink.empty()) return {};
  std::string label;
  q.Wait(pa_context_get_sink_info_by_name(
      q.ctx(), sink.c_str(),
      [](pa_context*, const pa_sink_info* i, int eol, void* u) {
        if (eol == 0 && i != nullptr && i->description != nullptr) {
          *static_cast<std::string*>(u) = i->description;
        }
      },
      &label));
  return label.empty() ? sink : label;
}

}  // namespace

// ------------------------------------------------------------------ devices

std::vector<AudioDevice> AudioEngine::InputDevices() {
  std::vector<AudioDevice> list;
  PaQuery q;
  if (!q.ready()) return list;
  q.Wait(pa_context_get_source_info_list(
      q.ctx(),
      [](pa_context*, const pa_source_info* i, int eol, void* u) {
        if (eol != 0 || i == nullptr || i->name == nullptr) return;
        if (i->monitor_of_sink != PA_INVALID_INDEX) return;  // output loopback
        auto* out = static_cast<std::vector<AudioDevice>*>(u);
        const std::string name = i->name;
        const std::string label = i->description != nullptr ? i->description : name;
        out->push_back({IdOf(name), name, label});
      },
      &list));
  return list;
}

// ------------------------------------------------------------------ control

std::string AudioEngine::Start(const std::string& /*source*/, std::optional<int64_t> device) {
  std::lock_guard<std::mutex> lock(start_lock_);
  if (running_) return {};
  // release leftovers of a loop that ended with an error
  stop_ = true;
  if (thread_.joinable()) thread_.join();
  {
    std::lock_guard<std::mutex> el(error_lock_);
    last_error_.reset();
  }
  std::string device_name;  // empty = default source
  if (device) {
    for (const auto& d : InputDevices()) {
      if (d.id == *device) device_name = d.name;
    }
  }
  stop_ = false;
  std::promise<std::string> init;
  auto result = init.get_future();
  thread_ = std::thread(&AudioEngine::Loop, this, device_name, &init);
  std::string err = result.get();
  if (!err.empty()) {
    thread_.join();
    return err;
  }
  return {};
}

void AudioEngine::Stop() {
  std::lock_guard<std::mutex> lock(start_lock_);
  stop_ = true;
  if (thread_.joinable()) thread_.join();
  running_ = false;
  std::lock_guard<std::mutex> el(error_lock_);
  routed_.clear();
}

std::optional<std::string> AudioEngine::last_error() {
  std::lock_guard<std::mutex> lock(error_lock_);
  return last_error_;
}

void AudioEngine::SetError(const std::string& e) {
  std::lock_guard<std::mutex> lock(error_lock_);
  last_error_ = e;
}

std::string AudioEngine::RoutedOutput() {
  std::lock_guard<std::mutex> lock(error_lock_);
  return running_ ? routed_ : std::string();
}

void AudioEngine::SetDecoder(std::unique_ptr<CwDecoder> decoder) {
  std::unique_ptr<CwDecoder> old;
  {
    std::lock_guard<std::mutex> lock(fx_lock_);
    old = std::move(decoder_);
    decoder_ = std::move(decoder);
  }
  // [old] is destroyed here, outside the lock (stops its worker thread)
}

bool AudioEngine::HasDecoder() {
  std::lock_guard<std::mutex> lock(fx_lock_);
  return decoder_ != nullptr;
}

void AudioEngine::SetTestSignal(bool on) {
  std::lock_guard<std::mutex> lock(fx_lock_);
  test_ = on ? std::make_unique<TestSignal>() : nullptr;
  test_on_ = on;
}

// ------------------------------------------------------------------ audio thread

void AudioEngine::Loop(std::string device_name, void* init_promise) {
  auto* init = static_cast<std::promise<std::string>*>(init_promise);
  const pa_sample_spec spec = {PA_SAMPLE_FLOAT32LE, static_cast<uint32_t>(kFs), 1};
  const uint32_t none = static_cast<uint32_t>(-1);
  int err = 0;

  pa_buffer_attr rec_attr = {none, none, none, none, kBlock * 4};
  pa_simple* rec = pa_simple_new(nullptr, "SAQ Listener", PA_STREAM_RECORD,
                                 device_name.empty() ? nullptr : device_name.c_str(),
                                 "VLF input", &spec, nullptr, &rec_attr, &err);
  if (rec == nullptr) {
    init->set_value(Tr("Eingang", "Input", "Ingång") + ": " + PaText(err));
    return;
  }
  pa_buffer_attr play_attr = {none, kPlayBuffer * 4, kPlayPrebuf * 4, none, none};
  pa_simple* play = pa_simple_new(nullptr, "SAQ Listener", PA_STREAM_PLAYBACK, nullptr,
                                  "VLF audio", &spec, nullptr, &play_attr, &err);
  if (play == nullptr) {
    pa_simple_free(rec);
    init->set_value(Tr("Ausgang", "Output", "Utgång") + ": " + PaText(err));
    return;
  }
  {
    std::lock_guard<std::mutex> el(error_lock_);
    routed_ = DefaultSinkLabel();
  }
  running_ = true;
  init->set_value({});  // [init] is gone from here on

  std::vector<float> in_buf(kBlock), out_buf(kBlock), demod_buf(kBlock);
  while (!stop_) {
    if (pa_simple_read(rec, in_buf.data(), kBlock * sizeof(float), &err) < 0) {
      SetError(PaText(err));
      break;
    }
    const auto t0 = std::chrono::steady_clock::now();
    {
      std::lock_guard<std::mutex> lock(fx_lock_);
      if (test_) test_->MixInto(in_buf.data(), kBlock);
      dsp_.Process(in_buf.data(), out_buf.data(), kBlock, demod_buf.data());
      if (decoder_) decoder_->Process(demod_buf.data(), kBlock);
    }
    const double dt = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    const double block = kBlock / kFs;
    cpu_load_ = cpu_load_ + 0.05f * (static_cast<float>(dt / block) - cpu_load_);

    // playback: drop when the capture clock runs ahead of the output
    const pa_usec_t latency = pa_simple_get_latency(play, &err);
    if (latency != static_cast<pa_usec_t>(-1) && latency > kPlayMax) continue;
    if (pa_simple_write(play, out_buf.data(), kBlock * sizeof(float), &err) < 0) {
      SetError(PaText(err));
      break;
    }
  }

  pa_simple_free(play);
  pa_simple_free(rec);
  running_ = false;
}

}  // namespace saq
