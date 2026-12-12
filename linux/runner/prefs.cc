#include "prefs.h"

#include <glib.h>
#include <glib/gstdio.h>

#include <cstdio>
#include <fstream>

namespace saq {

Prefs& Prefs::Get() {
  static Prefs prefs;
  return prefs;
}

Prefs::Prefs() {
  gchar* dir = g_build_filename(g_get_user_config_dir(), "saq-listener", nullptr);
  if (g_mkdir_with_parents(dir, 0700) == 0) {
    gchar* file = g_build_filename(dir, "settings.txt", nullptr);
    path_ = file;
    g_free(file);
  }
  g_free(dir);
  if (path_.empty()) return;

  std::ifstream in(path_, std::ios::binary);
  std::string line;
  while (std::getline(in, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    const auto eq = line.find('=');
    if (eq == std::string::npos || eq == 0) continue;
    values_[line.substr(0, eq)] = line.substr(eq + 1);
  }
}

std::optional<std::string> Prefs::GetString(const std::string& key) {
  std::lock_guard<std::mutex> lock(lock_);
  const auto it = values_.find(key);
  if (it == values_.end()) return std::nullopt;
  return it->second;
}

void Prefs::SetString(const std::string& key, const std::optional<std::string>& value) {
  std::lock_guard<std::mutex> lock(lock_);
  if (value) {
    // one line per entry: no line breaks in values
    std::string v = *value;
    for (char& c : v) {
      if (c == '\r' || c == '\n') c = ' ';
    }
    values_[key] = v;
  } else {
    values_.erase(key);
  }
  Save();
}

void Prefs::Save() {
  if (path_.empty()) return;
  const std::string tmp = path_ + ".tmp";
  {
    std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
    for (const auto& [k, v] : values_) out << k << '=' << v << '\n';
    if (!out) return;
  }
  std::rename(tmp.c_str(), path_.c_str());
}

}  // namespace saq
