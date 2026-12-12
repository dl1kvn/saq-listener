// Persistent settings of the Linux build, the counterpart of the Android
// SharedPreferences "saqrx": a small UTF-8 key=value file in
// $XDG_CONFIG_HOME/saq-listener/settings.txt (usually ~/.config).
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
  std::string path_;
  std::map<std::string, std::string> values_;
};

}  // namespace saq
