#include "audio_engine.h"

#include <windows.h>
#include <audioclient.h>
#include <avrt.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <future>

#include "lang.h"
#include "prefs.h"

using Microsoft::WRL::ComPtr;

namespace saq {

namespace {

// PKEY_Device_FriendlyName
const PROPERTYKEY kFriendlyName = {
    {0xa45c254e, 0xdf1c, 0x4efd, {0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0}}, 14};

// System.Devices.AudioDevice.RawProcessingSupported
const PROPERTYKEY kRawSupported = {
    {0x8943b373, 0x388c, 0x4395, {0xb5, 0x57, 0xbc, 0x6d, 0xba, 0xff, 0xaf, 0xdb}}, 2};

constexpr REFERENCE_TIME kCaptureBuffer = 1000000;  // 100 ms
constexpr REFERENCE_TIME kRenderBuffer = 2000000;   // 200 ms
constexpr UINT32 kRenderCushion = 1920;             // 40 ms kept queued
constexpr UINT32 kRenderMax = 7200;                 // 150 ms: drop above (clock drift)

int64_t IdOf(const std::wstring& endpoint) {
  uint32_t h = 2166136261u;  // FNV-1a
  for (wchar_t c : endpoint) {
    h ^= static_cast<uint32_t>(c);
    h *= 16777619u;
  }
  return static_cast<int64_t>(h & 0x7fffffff);
}

std::string HrText(HRESULT hr) {
  if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
    return Tr("Audiogerät wurde entfernt", "Audio device was removed", "Ljudenheten togs bort");
  }
  if (hr == E_ACCESSDENIED) {
    return Tr("Kein Zugriff auf das Mikrofon (Windows-Datenschutzeinstellungen prüfen)",
              "No access to the microphone (check the Windows privacy settings)",
              "Ingen åtkomst till mikrofonen (kontrollera sekretessinställningarna i Windows)");
  }
  if (hr == AUDCLNT_E_DEVICE_IN_USE) {
    return Tr("Audiogerät wird exklusiv von einem anderen Programm benutzt",
              "Audio device is used exclusively by another program",
              "Ljudenheten används exklusivt av ett annat program");
  }
  char buf[32];
  std::snprintf(buf, sizeof(buf), "0x%08lX", static_cast<unsigned long>(hr));
  return buf;
}

std::string FriendlyName(IMMDevice* dev) {
  ComPtr<IPropertyStore> store;
  if (FAILED(dev->OpenPropertyStore(STGM_READ, &store))) return {};
  PROPVARIANT v;
  PropVariantInit(&v);
  std::string name;
  if (SUCCEEDED(store->GetValue(kFriendlyName, &v)) && v.vt == VT_LPWSTR) {
    name = Narrow(v.pwszVal);
  }
  PropVariantClear(&v);
  return name;
}

bool DeviceRaw(IMMDevice* dev) {
  ComPtr<IPropertyStore> store;
  if (FAILED(dev->OpenPropertyStore(STGM_READ, &store))) return false;
  PROPVARIANT v;
  PropVariantInit(&v);
  bool raw = false;
  if (SUCCEEDED(store->GetValue(kRawSupported, &v)) && v.vt == VT_BOOL) {
    raw = v.boolVal != VARIANT_FALSE;
  }
  PropVariantClear(&v);
  return raw;
}

ComPtr<IMMDeviceEnumerator> Enumerator() {
  ComPtr<IMMDeviceEnumerator> e;
  CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&e));
  return e;
}

/// The capture device with [id], or the default input when null or absent.
ComPtr<IMMDevice> CaptureDevice(IMMDeviceEnumerator* e, std::optional<int64_t> id) {
  ComPtr<IMMDevice> dev;
  if (id) {
    ComPtr<IMMDeviceCollection> all;
    UINT count = 0;
    if (SUCCEEDED(e->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE, &all)) &&
        SUCCEEDED(all->GetCount(&count))) {
      for (UINT i = 0; i < count; i++) {
        ComPtr<IMMDevice> d;
        LPWSTR endpoint = nullptr;
        if (FAILED(all->Item(i, &d)) || FAILED(d->GetId(&endpoint))) continue;
        const bool match = IdOf(endpoint) == *id;
        CoTaskMemFree(endpoint);
        if (match) return d;
      }
    }
  }
  e->GetDefaultAudioEndpoint(eCapture, eConsole, &dev);
  return dev;
}

WAVEFORMATEX MonoFloat() {
  WAVEFORMATEX f = {};
  f.wFormatTag = WAVE_FORMAT_IEEE_FLOAT;
  f.nChannels = 1;
  f.nSamplesPerSec = static_cast<DWORD>(kFs);
  f.wBitsPerSample = 32;
  f.nBlockAlign = 4;
  f.nAvgBytesPerSec = f.nSamplesPerSec * f.nBlockAlign;
  return f;
}

/// Shared-mode client with mono float at 48 kHz; Windows converts from the
/// device format where needed. [raw] asks for no signal processing.
HRESULT OpenClient(IMMDevice* dev, bool raw, DWORD flags, REFERENCE_TIME buffer,
                   ComPtr<IAudioClient>& out) {
  ComPtr<IAudioClient2> client;
  HRESULT hr = dev->Activate(__uuidof(IAudioClient2), CLSCTX_ALL, nullptr, &client);
  if (FAILED(hr)) return hr;
  if (raw) {
    AudioClientProperties props = {};
    props.cbSize = sizeof(props);
    props.eCategory = AudioCategory_Other;
    props.Options = AUDCLNT_STREAMOPTIONS_RAW;
    hr = client->SetClientProperties(&props);
    if (FAILED(hr)) return hr;
  }
  const WAVEFORMATEX fmt = MonoFloat();
  hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                          flags | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                              AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                          buffer, 0, &fmt, nullptr);
  if (FAILED(hr)) return hr;
  out = client;
  return S_OK;
}

}  // namespace

// ------------------------------------------------------------------ devices

std::vector<AudioDevice> AudioEngine::InputDevices() {
  std::vector<AudioDevice> list;
  auto e = Enumerator();
  ComPtr<IMMDeviceCollection> all;
  UINT count = 0;
  if (!e || FAILED(e->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE, &all)) ||
      FAILED(all->GetCount(&count))) {
    return list;
  }
  for (UINT i = 0; i < count; i++) {
    ComPtr<IMMDevice> d;
    LPWSTR endpoint = nullptr;
    if (FAILED(all->Item(i, &d)) || FAILED(d->GetId(&endpoint))) continue;
    std::wstring ep(endpoint);
    CoTaskMemFree(endpoint);
    std::string name = FriendlyName(d.Get());
    if (name.empty()) name = Tr("Eingang", "Input", "Ingång") + " " + std::to_string(i + 1);
    list.push_back({IdOf(ep), ep, name});
  }
  return list;
}

bool AudioEngine::RawSupported(std::optional<int64_t> device) {
  auto e = Enumerator();
  if (!e) return false;
  auto dev = CaptureDevice(e.Get(), device);
  return dev && DeviceRaw(dev.Get());
}

// ------------------------------------------------------------------ control

std::string AudioEngine::Start(const std::string& source, std::optional<int64_t> device) {
  std::lock_guard<std::mutex> lock(start_lock_);
  if (running_) return {};
  // release leftovers of a loop that ended with an error
  stop_ = true;
  if (thread_.joinable()) thread_.join();
  {
    std::lock_guard<std::mutex> el(error_lock_);
    last_error_.reset();
  }
  stop_ = false;
  std::promise<std::string> init;
  auto result = init.get_future();
  thread_ = std::thread(&AudioEngine::Loop, this, source, device, &init);
  std::string err = result.get();
  if (!err.empty()) {
    thread_.join();
    return err;
  }
  last_source_ = source;
  last_device_ = device;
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

void AudioEngine::Loop(std::string source, std::optional<int64_t> device, void* init_promise) {
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  HANDLE event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  Run(source, device, init_promise, event);  // all COM objects die in there
  CloseHandle(event);
  running_ = false;
  CoUninitialize();
}

void AudioEngine::Run(const std::string& source, std::optional<int64_t> device,
                      void* init_promise, void* event_handle) {
  auto* init = static_cast<std::promise<std::string>*>(init_promise);
  HANDLE event = static_cast<HANDLE>(event_handle);
  ComPtr<IAudioClient> cap_client, ren_client;
  ComPtr<IAudioCaptureClient> capture;
  ComPtr<IAudioRenderClient> render;
  UINT32 ren_frames = 0;

  auto fail = [&](const std::string& what, HRESULT hr) {
    init->set_value(what + ": " + HrText(hr));
  };

  auto e = Enumerator();
  if (!e) return fail(Tr("Audiosystem", "Audio system", "Ljudsystem"), E_FAIL);

  auto in_dev = CaptureDevice(e.Get(), device);
  if (!in_dev) {
    init->set_value(Tr("Kein Audioeingang gefunden", "No audio input found", "Ingen ljudingång hittades"));
    return;
  }
  const bool raw = source == "unprocessed" && DeviceRaw(in_dev.Get());
  HRESULT hr = OpenClient(in_dev.Get(), raw, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, kCaptureBuffer,
                          cap_client);
  if (FAILED(hr) && raw) {
    hr = OpenClient(in_dev.Get(), false, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, kCaptureBuffer,
                    cap_client);
  }
  if (FAILED(hr)) return fail(Tr("Eingang", "Input", "Ingång"), hr);
  if (FAILED(hr = cap_client->SetEventHandle(event)) ||
      FAILED(hr = cap_client->GetService(IID_PPV_ARGS(&capture)))) {
    return fail(Tr("Eingang", "Input", "Ingång"), hr);
  }

  ComPtr<IMMDevice> out_dev;
  if (FAILED(hr = e->GetDefaultAudioEndpoint(eRender, eMultimedia, &out_dev)) ||
      FAILED(hr = OpenClient(out_dev.Get(), false, 0, kRenderBuffer, ren_client)) ||
      FAILED(hr = ren_client->GetBufferSize(&ren_frames)) ||
      FAILED(hr = ren_client->GetService(IID_PPV_ARGS(&render)))) {
    return fail(Tr("Ausgang", "Output", "Utgång"), hr);
  }

  auto write_silence = [&](UINT32 frames) {
    BYTE* data = nullptr;
    if (SUCCEEDED(render->GetBuffer(frames, &data))) {
      render->ReleaseBuffer(frames, AUDCLNT_BUFFERFLAGS_SILENT);
    }
  };
  write_silence(std::min(kRenderCushion, ren_frames));

  if (FAILED(hr = ren_client->Start()) || FAILED(hr = cap_client->Start())) {
    ren_client->Stop();
    return fail(Tr("Start fehlgeschlagen", "Start failed", "Start misslyckades"), hr);
  }
  {
    std::lock_guard<std::mutex> el(error_lock_);
    routed_ = FriendlyName(out_dev.Get());
  }
  running_ = true;
  init->set_value({});  // [init] is gone from here on

  DWORD task_index = 0;
  HANDLE task = AvSetMmThreadCharacteristicsW(L"Pro Audio", &task_index);

  std::vector<float> in_buf, out_buf, demod_buf;
  LARGE_INTEGER freq;
  QueryPerformanceFrequency(&freq);

  while (!stop_) {
    if (WaitForSingleObject(event, 200) != WAIT_OBJECT_0) continue;
    UINT32 packet = 0;
    while (!stop_ && SUCCEEDED(hr = capture->GetNextPacketSize(&packet)) && packet > 0) {
      BYTE* data = nullptr;
      UINT32 frames = 0;
      DWORD flags = 0;
      if (FAILED(hr = capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr))) break;
      const int n = static_cast<int>(frames);
      in_buf.resize(n);
      out_buf.resize(n);
      demod_buf.resize(n);
      if (flags & AUDCLNT_BUFFERFLAGS_SILENT) {
        std::fill(in_buf.begin(), in_buf.end(), 0.f);
      } else {
        std::memcpy(in_buf.data(), data, n * sizeof(float));
      }
      capture->ReleaseBuffer(frames);

      LARGE_INTEGER t0, t1;
      QueryPerformanceCounter(&t0);
      {
        std::lock_guard<std::mutex> lock(fx_lock_);
        if (test_) test_->MixInto(in_buf.data(), n);
        dsp_.Process(in_buf.data(), out_buf.data(), n, demod_buf.data());
        if (decoder_) decoder_->Process(demod_buf.data(), n);
      }
      QueryPerformanceCounter(&t1);
      const double dt = static_cast<double>(t1.QuadPart - t0.QuadPart) / freq.QuadPart;
      const double block = n / kFs;
      cpu_load_ = cpu_load_ + 0.05f * (static_cast<float>(dt / block) - cpu_load_);

      // playback: keep a small cushion; drop when the capture clock runs ahead
      UINT32 padding = 0;
      if (FAILED(hr = ren_client->GetCurrentPadding(&padding))) break;
      if (padding < kRenderCushion / 4) {
        const UINT32 fill = std::min(kRenderCushion / 2, ren_frames - padding);
        write_silence(fill);
        padding += fill;
      }
      if (padding > kRenderMax) continue;
      const UINT32 count = std::min(frames, ren_frames - padding);
      BYTE* out = nullptr;
      if (count > 0 && SUCCEEDED(hr = render->GetBuffer(count, &out))) {
        std::memcpy(out, out_buf.data(), count * sizeof(float));
        render->ReleaseBuffer(count, 0);
      }
      if (FAILED(hr)) break;
    }
    if (FAILED(hr)) {
      SetError(HrText(hr));
      break;
    }
  }

  cap_client->Stop();
  ren_client->Stop();
  if (task) AvRevertMmThreadCharacteristics(task);
  running_ = false;
}

}  // namespace saq
