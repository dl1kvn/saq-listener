// UI language for native texts (errors, device names). English is the default,
// like Lang.kt on Android; set from the "lang" preference.
#pragma once

#include <atomic>
#include <string>

namespace saq {

/// 0 = English (default), 1 = German, 2 = Swedish.
inline std::atomic<int> g_lang{0};

/// Sets the language from the preference value "en", "de" or "sv".
inline void SetLang(const std::string& code) {
  g_lang = code == "de" ? 1 : code == "sv" ? 2 : 0;
}

/// Picks the German, English or Swedish text (all UTF-8); Swedish falls back
/// to English when it is missing.
inline std::string Tr(const char* de, const char* en, const char* sv = nullptr) {
  switch (g_lang.load()) {
    case 1: return de;
    case 2: return sv ? sv : en;
    default: return en;
  }
}

}  // namespace saq
