#include "saq_channels.h"

#include <gio/gio.h>
#include <unistd.h>

#include <atomic>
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

constexpr guint kFrameMs = 50;  // 20 fps, like the Android ticker

// ---- process-wide receiver state (Receiver object on Android) ----
SaqDsp g_dsp;
AudioEngine g_engine(g_dsp);
PitchTracker g_tracker;
std::atomic<bool> g_decoder_wanted{false};
std::mutex g_decoder_lock;
std::string g_decoder_state = "off";  // off, loading, on or "error: …"

FlMethodChannel* g_control = nullptr;
FlEventChannel* g_events = nullptr;
bool g_listening = false;
guint g_timer = 0;

std::string DecoderState() {
  std::lock_guard<std::mutex> lock(g_decoder_lock);
  return g_decoder_state;
}

void SetDecoderState(const std::string& s) {
  std::lock_guard<std::mutex> lock(g_decoder_lock);
  g_decoder_state = s;
}

// ---- argument helpers ----

FlValue* Arg(FlMethodCall* call, const char* key) {
  FlValue* args = fl_method_call_get_args(call);
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return nullptr;
  return fl_value_lookup_string(args, key);
}

std::optional<int64_t> IntArg(FlMethodCall* call, const char* key) {
  FlValue* v = Arg(call, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_INT) return std::nullopt;
  return fl_value_get_int(v);
}

std::optional<double> DoubleArg(FlMethodCall* call, const char* key) {
  FlValue* v = Arg(call, key);
  if (v == nullptr) return std::nullopt;
  if (fl_value_get_type(v) == FL_VALUE_TYPE_FLOAT) return fl_value_get_float(v);
  if (fl_value_get_type(v) == FL_VALUE_TYPE_INT) return static_cast<double>(fl_value_get_int(v));
  return std::nullopt;
}

std::optional<bool> BoolArg(FlMethodCall* call, const char* key) {
  FlValue* v = Arg(call, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_BOOL) return std::nullopt;
  return fl_value_get_bool(v);
}

std::optional<std::string> StrArg(FlMethodCall* call, const char* key) {
  FlValue* v = Arg(call, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_STRING) return std::nullopt;
  return std::string(fl_value_get_string(v));
}

void Set(FlValue* map, const char* key, FlValue* value) {
  fl_value_set_string_take(map, key, value);
}

// ---- receiver actions ----

FlValue* State() {
  FlValue* m = fl_value_new_map();
  Set(m, "lo", fl_value_new_float(g_dsp.lo_frequency()));
  Set(m, "bw", fl_value_new_int(g_dsp.filter_bw()));
  Set(m, "gain", fl_value_new_int(g_dsp.gain_step()));
  Set(m, "muted", fl_value_new_bool(g_dsp.muted.load()));
  Set(m, "running", fl_value_new_bool(g_engine.running()));
  Set(m, "test", fl_value_new_bool(g_engine.test_signal()));
  // Linux always plays on the default output device
  Set(m, "output", fl_value_new_string("auto"));
  return m;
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
  const std::string models = ExeDir() + "data/deepcw";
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

void SaveInput(const std::string& source, std::optional<int64_t> device) {
  auto& prefs = Prefs::Get();
  prefs.SetString("source", source);
  std::optional<std::string> name;
  if (device) {
    for (const auto& d : AudioEngine::InputDevices()) {
      if (d.id == *device) name = d.name;
    }
  }
  prefs.SetString("device", name);
}

FlValue* SavedInput() {
  auto& prefs = Prefs::Get();
  const std::string source = prefs.GetString("source").value_or("unprocessed");
  FlValue* device = fl_value_new_null();  // automatic
  if (const auto name = prefs.GetString("device")) {
    for (const auto& d : AudioEngine::InputDevices()) {
      if (d.name == *name) {
        fl_value_unref(device);
        device = fl_value_new_int(d.id);
      }
    }
  }
  FlValue* m = fl_value_new_map();
  Set(m, "source", fl_value_new_string(source.c_str()));
  Set(m, "device", device);
  return m;
}

FlValue* InputDeviceList() {
  FlValue* list = fl_value_new_list();
  for (const auto& d : AudioEngine::InputDevices()) {
    FlValue* m = fl_value_new_map();
    Set(m, "id", fl_value_new_int(d.id));
    Set(m, "name", fl_value_new_string(d.label.c_str()));
    fl_value_append_take(list, m);
  }
  return list;
}

/// Shows an offline page from data/docs in the default browser, in the app's
/// light or dark mode (InfoActivity on Android).
void OpenInfo(const std::string& page, bool dark) {
  if (page.empty() || page.find_first_of("\\/:") != std::string::npos ||
      page.find("..") != std::string::npos) {
    return;
  }
  std::ifstream in(ExeDir() + "data/docs/" + page, std::ios::binary);
  if (!in) return;
  std::stringstream buf;
  buf << in.rdbuf();
  std::string html = buf.str();
  const auto pos = html.find("<html");
  if (pos != std::string::npos) {
    html.insert(pos + 5, std::string(" data-theme=\"") + (dark ? "dark" : "light") + "\"");
  }
  gchar* dir = g_build_filename(g_get_user_cache_dir(), "saq-listener", nullptr);
  g_mkdir_with_parents(dir, 0700);
  gchar* file = g_build_filename(dir, page.c_str(), nullptr);
  g_free(dir);
  bool ok;
  {
    std::ofstream out(file, std::ios::binary | std::ios::trunc);
    out << html;
    ok = static_cast<bool>(out);
  }
  if (ok) {
    gchar* uri = g_filename_to_uri(file, nullptr, nullptr);
    if (uri != nullptr) g_app_info_launch_default_for_uri(uri, nullptr, nullptr);
    g_free(uri);
  }
  g_free(file);
}

// ---- spectrum frames ----

gboolean Tick(gpointer) {
  if (!g_listening || g_events == nullptr) return G_SOURCE_CONTINUE;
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
  g_autoptr(FlValue) m = fl_value_new_map();
  Set(m, "spectrum", fl_value_new_float32_list(spectrum.data(), spectrum.size()));
  Set(m, "overload", fl_value_new_bool(overload));
  Set(m, "cpu", fl_value_new_float(g_engine.cpu_load()));
  Set(m, "running", fl_value_new_bool(g_engine.running()));
  Set(m, "error", err ? fl_value_new_string(err->c_str()) : fl_value_new_null());
  Set(m, "cw", fl_value_new_string(cw.c_str()));
  Set(m, "decoder", fl_value_new_string(DecoderState().c_str()));
  Set(m, "pitch", fl_value_new_float(pitch));
  fl_event_channel_send(g_events, m, nullptr, nullptr);
  return G_SOURCE_CONTINUE;
}

void StartTicker() {
  if (g_timer == 0) g_timer = g_timeout_add(kFrameMs, Tick, nullptr);
}

void StopTicker() {
  if (g_timer != 0) g_source_remove(g_timer);
  g_timer = 0;
}

// ---- method calls ----

void Respond(FlMethodCall* call, FlValue* value) {
  g_autoptr(FlValue) v = value != nullptr ? value : fl_value_new_null();
  fl_method_call_respond_success(call, v, nullptr);
}

void HandleCall(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const std::string m = fl_method_call_get_name(call);
  if (m == "start") {
    const std::string source = StrArg(call, "source").value_or("unprocessed");
    const std::string err = g_engine.Start(source, IntArg(call, "device"));
    if (err.empty()) {
      Respond(call, State());
    } else {
      fl_method_call_respond_error(call, "AUDIO", err.c_str(), nullptr, nullptr);
    }
  } else if (m == "stop") {
    g_engine.Stop();
    Respond(call, nullptr);
  } else if (m == "setLo") {
    if (const auto hz = DoubleArg(call, "hz")) g_dsp.SetLoFreq(*hz);
    Respond(call, State());
  } else if (m == "setFilter") {
    if (const auto bw = IntArg(call, "bw")) g_dsp.SetFilter(static_cast<int>(*bw));
    Respond(call, State());
  } else if (m == "setGain") {
    if (const auto step = IntArg(call, "step")) g_dsp.SetGainStep(static_cast<int>(*step));
    Respond(call, State());
  } else if (m == "setMuted") {
    g_dsp.muted = BoolArg(call, "muted").value_or(false);
    Respond(call, State());
  } else if (m == "saqDefaults") {
    g_dsp.SetSaqDefaults();
    Respond(call, State());
  } else if (m == "setDecoder") {
    SetDecoder(BoolArg(call, "on").value_or(false));
    Respond(call, State());
  } else if (m == "setTestSignal") {
    g_engine.SetTestSignal(BoolArg(call, "on").value_or(false));
    Respond(call, State());
  } else if (m == "setOutput") {
    Respond(call, State());  // no speaker/jack choice on Linux
  } else if (m == "routedOutput") {
    Respond(call, fl_value_new_string(g_engine.RoutedOutput().c_str()));
  } else if (m == "saveInput") {
    SaveInput(StrArg(call, "source").value_or("unprocessed"), IntArg(call, "device"));
    Respond(call, nullptr);
  } else if (m == "savedInput") {
    Respond(call, SavedInput());
  } else if (m == "openInfo") {
    OpenInfo(StrArg(call, "page").value_or("antenna_en.html"),
             BoolArg(call, "dark").value_or(true));
    Respond(call, nullptr);
  } else if (m == "getPref") {
    const auto v = Prefs::Get().GetString("ui." + StrArg(call, "key").value_or(""));
    Respond(call, v ? fl_value_new_string(v->c_str()) : nullptr);
  } else if (m == "setPref") {
    const std::string key = StrArg(call, "key").value_or("");
    const auto value = StrArg(call, "value");
    Prefs::Get().SetString("ui." + key, value);
    if (key == "lang") SetLang(value.value_or(""));
    Respond(call, nullptr);
  } else if (m == "getState") {
    Respond(call, State());
  } else if (m == "inputDevices") {
    Respond(call, InputDeviceList());
  } else if (m == "unprocessedSupported") {
    // PulseAudio/PipeWire pass the input on without effects
    Respond(call, fl_value_new_bool(true));
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

FlMethodErrorResponse* OnListen(FlEventChannel*, FlValue*, gpointer) {
  g_listening = true;
  StartTicker();
  return nullptr;
}

FlMethodErrorResponse* OnCancel(FlEventChannel*, FlValue*, gpointer) {
  StopTicker();
  g_listening = false;
  return nullptr;
}

}  // namespace

std::string ExeDir() {
  static const std::string dir = [] {
    char path[4096];
    const ssize_t n = readlink("/proc/self/exe", path, sizeof(path) - 1);
    if (n <= 0) return std::string("./");
    std::string p(path, static_cast<size_t>(n));
    return p.substr(0, p.find_last_of('/') + 1);
  }();
  return dir;
}

void RegisterChannels(FlView* view) {
  SetLang(Prefs::Get().GetString("ui.lang").value_or(""));
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  g_control = fl_method_channel_new(messenger, "saqrx/control", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_control, HandleCall, nullptr, nullptr);

  g_events = fl_event_channel_new(messenger, "saqrx/spectrum", FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(g_events, OnListen, OnCancel, nullptr, nullptr);
}

void ShutdownChannels() {
  StopTicker();
  g_listening = false;
  g_engine.Stop();
  g_engine.SetDecoder(nullptr);
  g_clear_object(&g_control);
  g_clear_object(&g_events);
}

}  // namespace saq
