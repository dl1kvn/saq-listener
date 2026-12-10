// Persistent settings of the Windows build, the counterpart of the Android
// SharedPreferences "saqrx": a small UTF-8 key=value file in
// %APPDATA%\SAQ Listener\settings.txt.
#pragma once

#include <map>
#include <mutex>
#include <optional>
#include <string>

namespace saq {

class Prefs {
 public:
  static Prefs& Get();

  std::optional<std::string> GetString(const std::string& key);
  /// Stores [value]; nullopt removes the key. Written to disk at once.
  void SetString(const std::string& key, const std::optional<std::string>& value);

 private:
  Prefs();
  void Save();

  std::mutex lock_;
  std::wstring path_;
  std::map<std::string, std::string> values_;
};

/// UTF-8 <-> UTF-16 helpers.
std::wstring Widen(const std::string& s);
std::string Narrow(const std::wstring& s);

}  // namespace saq
