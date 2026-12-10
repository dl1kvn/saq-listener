// CW decoder DeepCW for the Windows build: thin wrapper around the cwsk_*
// interface of android/app/src/main/cpp/cw_deep.cpp (linked into the runner).
// Counterpart of CwDecoder.kt. process() comes from the audio thread, the
// rest from the UI thread.
#pragma once

#include <atomic>
#include <memory>
#include <mutex>
#include <string>

namespace saq {

class CwDecoder {
 public:
  /// Loads ONNX Runtime and the models from [model_dir] (UTF-8). Returns null
  /// and sets [error] on failure.
  static std::unique_ptr<CwDecoder> Create(int sample_rate, const std::string& model_dir,
                                           float pitch_hz, std::string& error);
  ~CwDecoder();

  void Process(const float* buf, int n);
  void Retune(float hz);
  std::string TakeText();
  float pitch_hz() const { return pitch_hz_; }

 private:
  CwDecoder(void* handle, int channel) : handle_(handle), channel_(channel) {}

  std::mutex lock_;
  void* handle_;
  int channel_;
  std::atomic<float> pitch_hz_{0.f};
};

}  // namespace saq
