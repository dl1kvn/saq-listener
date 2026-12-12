#include "cw_decoder.h"

#include "lang.h"

extern "C" {
void* cwsk_create_in(int sampleRate, const char* modelDir);
void cwsk_destroy(void* h);
int cwsk_open_focus(void* h, float hz);
void cwsk_retune(void* h, int id, float hz);
void cwsk_process(void* h, const float* samples, int n);
int cwsk_take_text(void* h, int id, char* buf, int cap);
int cwsk_last_error(char* buf, int cap);
}

namespace saq {

std::unique_ptr<CwDecoder> CwDecoder::Create(int sample_rate, const std::string& model_dir,
                                             float pitch_hz, std::string& error) {
  void* h = cwsk_create_in(sample_rate, model_dir.c_str());
  if (h == nullptr) {
    char buf[512];
    const int n = cwsk_last_error(buf, sizeof(buf));
    error = n > 0 ? std::string(buf, n) : Tr("unbekannter Fehler", "unknown error", "okänt fel");
    return nullptr;
  }
  const int id = cwsk_open_focus(h, pitch_hz);
  if (id == 0) {
    cwsk_destroy(h);
    error = Tr("Kanal lässt sich nicht öffnen", "Cannot open channel", "Kanalen kan inte öppnas");
    return nullptr;
  }
  return std::unique_ptr<CwDecoder>(new CwDecoder(h, id));
}

CwDecoder::~CwDecoder() {
  std::lock_guard<std::mutex> lock(lock_);
  if (handle_ != nullptr) cwsk_destroy(handle_);
  handle_ = nullptr;
}

void CwDecoder::Process(const float* buf, int n) {
  std::lock_guard<std::mutex> lock(lock_);
  if (handle_ != nullptr) cwsk_process(handle_, buf, n);
}

void CwDecoder::Retune(float hz) {
  std::lock_guard<std::mutex> lock(lock_);
  if (handle_ != nullptr) {
    cwsk_retune(handle_, channel_, hz);
    pitch_hz_ = hz;
  }
}

std::string CwDecoder::TakeText() {
  std::lock_guard<std::mutex> lock(lock_);
  if (handle_ == nullptr) return {};
  char buf[1024];
  const int n = cwsk_take_text(handle_, channel_, buf, sizeof(buf));
  return n > 0 ? std::string(buf, n) : std::string();
}

}  // namespace saq
