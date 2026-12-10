// UI language for native texts (errors, device names). English is the default,
// like Lang.kt on Android; set from the "lang" preference.
#pragma once

#include <atomic>
#include <string>

namespace saq {

inline std::atomic<bool> g_german{false};

/// Picks the German or English text (both UTF-8).
inline std::string Tr(const char* de, const char* en) { return g_german ? de : en; }

}  // namespace saq
