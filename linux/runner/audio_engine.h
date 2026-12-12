// Full-duplex audio for the Linux build: PulseAudio capture (mono float,
// 48 kHz) -> SaqDsp -> PulseAudio playback on the default output. Works the
// same on PipeWire through pipewire-pulse. Counterpart of
// windows/runner/audio_engine.cpp and AudioEngine.kt.
#pragma once

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include "cw_decoder.h"
#include "saq_dsp.h"

namespace saq {

struct AudioDevice {
  int64_t id;        // stable: hash of the PulseAudio source name
  std::string name;  // PulseAudio source name (stored in the settings)
  std::string label; // description shown in the UI (UTF-8)
};

class AudioEngine {
 public:
  explicit AudioEngine(SaqDsp& dsp) : dsp_(dsp) {}
  ~AudioEngine() { Stop(); }

  /// Starts capture and playback. [device] null = default source. PulseAudio
  /// applies no effects by itself, so [source] only gets remembered.
  /// Returns an empty string on success, else an error text.
  std::string Start(const std::string& source, std::optional<int64_t> device);
  void Stop();

  bool running() const { return running_; }
  float cpu_load() const { return cpu_load_; }
  std::optional<std::string> last_error();

  /// Name of the device the output currently plays on, empty when stopped.
  std::string RoutedOutput();

  /// Decoder fed with the demodulated signal; null switches it off.
  void SetDecoder(std::unique_ptr<CwDecoder> decoder);
  bool HasDecoder();
  /// Runs [f] with the decoder (or null) under the lock.
  template <typename F>
  auto WithDecoder(F f) {
    std::lock_guard<std::mutex> lock(fx_lock_);
    return f(decoder_.get());
  }

  void SetTestSignal(bool on);
  bool test_signal() const { return test_on_; }

  /// Capture devices without the monitors of the outputs.
  static std::vector<AudioDevice> InputDevices();

 private:
  void Loop(std::string device_name, void* init_promise);
  void SetError(const std::string& e);

  SaqDsp& dsp_;
  std::mutex start_lock_;
  std::thread thread_;
  std::atomic<bool> running_{false};
  std::atomic<bool> stop_{false};
  std::atomic<float> cpu_load_{0.f};

  std::mutex error_lock_;
  std::optional<std::string> last_error_;
  std::string routed_;

  // decoder and test signal: swapped from the UI thread, used per block
  std::mutex fx_lock_;
  std::unique_ptr<CwDecoder> decoder_;
  std::unique_ptr<TestSignal> test_;
  std::atomic<bool> test_on_{false};
};

}  // namespace saq
