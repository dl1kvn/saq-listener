// Full-duplex audio for the Windows build: WASAPI capture (mono float, 48 kHz)
// -> SaqDsp -> WASAPI render on the default output. Counterpart of
// AudioEngine.kt; all COM audio objects live on the audio thread.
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
  int64_t id;          // stable: hash of the endpoint id
  std::wstring endpoint;
  std::string name;    // UTF-8
};

class AudioEngine {
 public:
  explicit AudioEngine(SaqDsp& dsp) : dsp_(dsp) {}
  ~AudioEngine() { Stop(); }

  /// Starts capture and playback. [source] "unprocessed" asks for raw mode
  /// (no Windows effects) where the device supports it. [device] null = default.
  /// Returns an empty string on success, else an error text.
  std::string Start(const std::string& source, std::optional<int64_t> device);
  void Stop();

  bool running() const { return running_; }
  float cpu_load() const { return cpu_load_; }
  std::optional<std::string> last_error();

  /// Name of the device the output currently plays on, empty when stopped.
  std::string RoutedOutput();

  std::string last_source() const { return last_source_; }
  std::optional<int64_t> last_device() const { return last_device_; }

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

  static std::vector<AudioDevice> InputDevices();
  /// True if the device (null = default input) offers raw capture.
  static bool RawSupported(std::optional<int64_t> device);

 private:
  void Loop(std::string source, std::optional<int64_t> device, void* init_promise);
  void Run(const std::string& source, std::optional<int64_t> device, void* init_promise,
           void* event);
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

  std::string last_source_ = "unprocessed";
  std::optional<int64_t> last_device_;

  // decoder and test signal: swapped from the UI thread, used per block
  std::mutex fx_lock_;
  std::unique_ptr<CwDecoder> decoder_;
  std::unique_ptr<TestSignal> test_;
  std::atomic<bool> test_on_{false};
};

}  // namespace saq
