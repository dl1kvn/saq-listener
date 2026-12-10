#include "prefs.h"

#include <windows.h>
#include <shlobj.h>

#include <fstream>
#include <sstream>

namespace saq {

std::wstring Widen(const std::string& s) {
  if (s.empty()) return {};
  const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), n);
  return out;
}

std::string Narrow(const std::wstring& s) {
  if (s.empty()) return {};
  const int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0,
                                    nullptr, nullptr);
  std::string out(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), n, nullptr,
                      nullptr);
  return out;
}

Prefs& Prefs::Get() {
  static Prefs prefs;
  return prefs;
}

Prefs::Prefs() {
  PWSTR appdata = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &appdata))) {
    std::wstring dir = std::wstring(appdata) + L"\\SAQ Listener";
    CreateDirectoryW(dir.c_str(), nullptr);
    path_ = dir + L"\\settings.txt";
  }
  CoTaskMemFree(appdata);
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
  const std::wstring tmp = path_ + L".tmp";
  {
    std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
    for (const auto& [k, v] : values_) out << k << '=' << v << '\n';
    if (!out) return;
  }
  MoveFileExW(tmp.c_str(), path_.c_str(), MOVEFILE_REPLACE_EXISTING);
}

}  // namespace saq
