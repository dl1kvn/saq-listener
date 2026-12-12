#include "saq_channels.h"

#include <windows.h>
#include <shellapi.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cmath>
#include <fstream>
#include <memory>
#include <mutex>
#include <optional>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include "audio_engine.h"
#include "cw_decoder.h"
#include "lang.h"
#include "prefs.h"
#include "saq_dsp.h"

namespace saq {

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT kFrameMs = 50;  // 20 fps, like the Android ticker

// ---- process-wide receiver state (Receiver object on Android) ----
SaqDsp g_dsp;
AudioEngine g_engine(g_dsp);
PitchTracker g_tracker;
std::atomic<bool> g_decoder_wanted{false};
std::mutex g_decoder_lock;
std::string g_decoder_state = "off";  // off, loading, on or "error: …"

std::unique_ptr<flutter::MethodChannel<EncodableValue>> g_control;
std::unique_ptr<flutter::EventChannel<EncodableValue>> g_events;
std::unique_ptr<flutter::EventSink<EncodableValue>> g_sink;
UINT_PTR g_timer = 0;

std::string DecoderState() {
  std::lock_guard<std::mutex> lock(g_decoder_lock);
  return g_decoder_state;
}

void SetDecoderState(const std::string& s) {
  std::lock_guard<std::mutex> lock(g_decoder_lock);
  g_decoder_state = s;
}

/// Folder of the exe, with a trailing backslash.
std::wstring ExeDir() {
  wchar_t path[MAX_PATH];
  const DWORD n = GetModuleFileNameW(nullptr, path, MAX_PATH);
  std::wstring dir(path, n);
  return dir.substr(0, dir.find_last_of(L"\\/") + 1);
}

EncodableValue Str(const std::string& s) { return EncodableValue(s); }

// ---- argument helpers ----

const EncodableValue* Arg(const flutter::MethodCall<EncodableValue>& call, const char* key) {
  const auto* map = std::get_if<EncodableMap>(call.arguments());
  if (map == nullptr) return nullptr;
  const auto it = map->find(EncodableValue(std::string(key)));
  return it == map->end() ? nullptr : &it->second;
}

std::optional<int64_t> IntArg(const flutter::MethodCall<EncodableValue>& call, const char* key) {
  const auto* v = Arg(call, key);
  if (v == nullptr) return std::nullopt;
  if (const auto* i = std::get_if<int32_t>(v)) return *i;
  if (const auto* l = std::get_if<int64_t>(v)) return *l;
  return std::nullopt;
}

std::optional<double> DoubleArg(const flutter::MethodCall<EncodableValue>& call, const char* key) {
  const auto* v = Arg(call, key);
  if (v == nullptr) return std::nullopt;
  if (const auto* d = std::get_if<double>(v)) return *d;
  if (const auto i = IntArg(call, key)) return static_cast<double>(*i);
  return std::nullopt;
}

std::optional<bool> BoolArg(const flutter::MethodCall<EncodableValue>& call, const char* key) {
  const auto* v = Arg(call, key);
  if (v == nullptr) return std::nullopt;
  if (const auto* b = std::get_if<bool>(v)) return *b;
  return std::nullopt;
}

std::optional<std::string> StrArg(const flutter::MethodCall<EncodableValue>& call,
                                  const char* key) {
  const auto* v = Arg(call, key);
  if (v == nullptr) return std::nullopt;
  if (const auto* s = std::get_if<std::string>(v)) return *s;
  return std::nullopt;
}

// ---- receiver actions ----

EncodableValue State() {
  return EncodableMap{
      {Str("lo"), EncodableValue(g_dsp.lo_frequency())},
      {Str("bw"), EncodableValue(g_dsp.filter_bw())},
      {Str("gain"), EncodableValue(g_dsp.gain_step())},
      {Str("muted"), EncodableValue(g_dsp.muted.load())},
      {Str("running"), EncodableValue(g_engine.running())},
      {Str("test"), EncodableValue(g_engine.test_signal())},
      // Windows always plays on the default output device
      {Str("output"), Str("auto")},
  };
}

void SetDecoder(bool on) {
  g_decoder_wanted = on;
  if (!on) {
    g_engine.SetDecoder(nullptr);
    if (DecoderState() != "loading") SetDecoderState("off");
    return;
  }
  if (g_engine.HasDecoder() || DecoderState() == "loading") return;
  SetDecoderState("loading");
  g_tracker.Reset();
  const float pitch = g_dsp.filter_bw() == 2 ? 1500.f : 700.f;
  const std::string models = Narrow(ExeDir()) + "data\\deepcw";
  std::thread([pitch, models] {
    std::string err;
    auto d = CwDecoder::Create(static_cast<int>(kFs), models, pitch, err);
    if (!d) {
      SetDecoderState("error: " + err);
    } else if (g_decoder_wanted) {
      g_engine.SetDecoder(std::move(d));
      SetDecoderState("on");
    } else {
      SetDecoderState("off");
    }
  }).detach();
}

std::vector<AudioDevice> Devices() { return AudioEngine::InputDevices(); }

void SaveInput(const std::string& source, std::optional<int64_t> device) {
  auto& prefs = Prefs::Get();
  prefs.SetString("source", source);
  std::optional<std::string> endpoint;
  if (device) {
    for (const auto& d : Devices()) {
      if (d.id == *device) endpoint = Narrow(d.endpoint);
    }
  }
  prefs.SetString("device", endpoint);
}

EncodableValue SavedInput() {
  auto& prefs = Prefs::Get();
  const std::string source = prefs.GetString("source").value_or("unprocessed");
  EncodableValue device;  // null = automatic
  if (const auto endpoint = prefs.GetString("device")) {
    for (const auto& d : Devices()) {
      if (Narrow(d.endpoint) == *endpoint) device = EncodableValue(d.id);
    }
  }
  return EncodableMap{{Str("source"), Str(source)}, {Str("device"), device}};
}

EncodableValue InputDeviceList() {
  EncodableList list;
  for (const auto& d : Devices()) {
    list.push_back(EncodableMap{{Str("id"), EncodableValue(d.id)}, {Str("name"), Str(d.name)}});
  }
  return list;
}

/// Shows an offline page from data\docs in the default browser, in the app's
/// light or dark mode (InfoActivity on Android).
void OpenInfo(const std::string& page, bool dark) {
  if (page.empty() || page.find_first_of("\\/:") != std::string::npos ||
      page.find("..") != std::string::npos) {
    return;
  }
  std::ifstream in(ExeDir() + L"data\\docs\\" + Widen(page), std::ios::binary);
  if (!in) return;
  std::stringstream buf;
  buf << in.rdbuf();
  std::string html = buf.str();
  const auto pos = html.find("<html");
  if (pos != std::string::npos) {
    html.insert(pos + 5, std::string(" data-theme=\"") + (dark ? "dark" : "light") + "\"");
  }
  wchar_t tmp[MAX_PATH];
  const DWORD n = GetTempPathW(MAX_PATH, tmp);
  if (n == 0) return;
  std::wstring dir = std::wstring(tmp, n) + L"SAQ Listener";
  CreateDirectoryW(dir.c_str(), nullptr);
  const std::wstring file = dir + L"\\" + Widen(page);
  {
    std::ofstream out(file, std::ios::binary | std::ios::trunc);
    out << html;
    if (!out) return;
  }
  ShellExecuteW(nullptr, L"open", file.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
}

// ---- spectrum frames ----

void CALLBACK Tick(HWND, UINT, UINT_PTR, DWORD) {
  if (!g_sink) return;
  std::vector<float> spectrum(kBins);
  g_dsp.SpectrumDb(spectrum.data());
  const bool overload = g_dsp.overload.exchange(false);

  std::string cw;
  float pitch = 0.f;
  g_engine.WithDecoder([&](CwDecoder* d) {
    if (d == nullptr) return;
    // keep the decoder on the signal's pitch
    const double tone = g_tracker.Update(spectrum.data(), g_dsp.lo_frequency(), g_dsp.filter_bw());
    if (std::abs(tone - d->pitch_hz()) > 15) d->Retune(static_cast<float>(tone));
    cw = d->TakeText();
    pitch = d->pitch_hz();
  });

  const auto err = g_engine.last_error();
  g_sink->Success(EncodableMap{
      {Str("spectrum"), EncodableValue(std::move(spectrum))},
      {Str("overload"), EncodableValue(overload)},
      {Str("cpu"), EncodableValue(static_cast<double>(g_engine.cpu_load()))},
      {Str("running"), EncodableValue(g_engine.running())},
      {Str("error"), err ? Str(*err) : EncodableValue()},
      {Str("cw"), Str(cw)},
      {Str("decoder"), Str(DecoderState())},
      {Str("pitch"), EncodableValue(static_cast<double>(pitch))},
  });
}

void StartTicker() {
  if (g_timer == 0) g_timer = SetTimer(nullptr, 0, kFrameMs, Tick);
}

void StopTicker() {
  if (g_timer != 0) KillTimer(nullptr, g_timer);
  g_timer = 0;
}

// ---- method calls ----

void HandleCall(const flutter::MethodCall<EncodableValue>& call,
                std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const std::string& m = call.method_name();
  if (m == "start") {
    const std::string source = StrArg(call, "source").value_or("unprocessed");
    const std::string err = g_engine.Start(source, IntArg(call, "device"));
    if (err.empty()) {
      result->Success(State());
    } else {
      result->Error("AUDIO", err);
    }
  } else if (m == "stop") {
    g_engine.Stop();
    result->Success();
  } else if (m == "setLo") {
    if (const auto hz = DoubleArg(call, "hz")) g_dsp.SetLoFreq(*hz);
    result->Success(State());
  } else if (m == "setFilter") {
    if (const auto bw = IntArg(call, "bw")) g_dsp.SetFilter(static_cast<int>(*bw));
    result->Success(State());
  } else if (m == "setGain") {
    if (const auto step = IntArg(call, "step")) g_dsp.SetGainStep(static_cast<int>(*step));
    result->Success(State());
  } else if (m == "setMuted") {
    g_dsp.muted = BoolArg(call, "muted").value_or(false);
    result->Success(State());
  } else if (m == "saqDefaults") {
    g_dsp.SetSaqDefaults();
    result->Success(State());
  } else if (m == "setDecoder") {
    SetDecoder(BoolArg(call, "on").value_or(false));
    result->Success(State());
  } else if (m == "setTestSignal") {
    g_engine.SetTestSignal(BoolArg(call, "on").value_or(false));
    result->Success(State());
  } else if (m == "setOutput") {
    result->Success(State());  // no speaker/jack choice on Windows
  } else if (m == "routedOutput") {
    result->Success(Str(g_engine.RoutedOutput()));
  } else if (m == "saveInput") {
    SaveInput(StrArg(call, "source").value_or("unprocessed"), IntArg(call, "device"));
    result->Success();
  } else if (m == "savedInput") {
    result->Success(SavedInput());
  } else if (m == "openInfo") {
    OpenInfo(StrArg(call, "page").value_or("antenna_en.html"),
             BoolArg(call, "dark").value_or(true));
    result->Success();
  } else if (m == "getPref") {
    const auto v = Prefs::Get().GetString("ui." + StrArg(call, "key").value_or(""));
    result->Success(v ? Str(*v) : EncodableValue());
  } else if (m == "setPref") {
    const std::string key = StrArg(call, "key").value_or("");
    const auto value = StrArg(call, "value");
    Prefs::Get().SetString("ui." + key, value);
    if (key == "lang") SetLang(value.value_or(""));
    result->Success();
  } else if (m == "getState") {
    result->Success(State());
  } else if (m == "inputDevices") {
    result->Success(InputDeviceList());
  } else if (m == "unprocessedSupported") {
    result->Success(EncodableValue(AudioEngine::RawSupported(std::nullopt)));
  } else {
    result->NotImplemented();
  }
}

}  // namespace

void RegisterChannels(flutter::FlutterEngine* engine) {
  SetLang(Prefs::Get().GetString("ui.lang").value_or(""));
  auto* messenger = engine->messenger();
  const auto& codec = flutter::StandardMethodCodec::GetInstance();

  g_control = std::make_unique<flutter::MethodChannel<EncodableValue>>(messenger, "saqrx/control",
                                                                       &codec);
  g_control->SetMethodCallHandler(HandleCall);

  g_events = std::make_unique<flutter::EventChannel<EncodableValue>>(messenger, "saqrx/spectrum",
                                                                     &codec);
  g_events->SetStreamHandler(std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
      [](const EncodableValue*, std::unique_ptr<flutter::EventSink<EncodableValue>>&& events)
          -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        g_sink = std::move(events);
        StartTicker();
        return nullptr;
      },
      [](const EncodableValue*) -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        StopTicker();
        g_sink.reset();
        return nullptr;
      }));
}

void ShutdownChannels() {
  StopTicker();
  g_sink.reset();
  g_engine.Stop();
  g_engine.SetDecoder(nullptr);
  if (g_control) g_control->SetMethodCallHandler(nullptr);
  if (g_events) g_events->SetStreamHandler(nullptr);
  g_control.reset();
  g_events.reset();
}

}  // namespace saq
