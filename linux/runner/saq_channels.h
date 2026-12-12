// Platform side of the Linux build: serves the same channels as
// android/.../MainActivity.kt and windows/runner/saq_channels.cpp, so the
// Dart code stays the same:
//   MethodChannel "saqrx/control"  (start, stop, setLo, ...)
//   EventChannel  "saqrx/spectrum" (spectrum frames at 20 fps)
#pragma once

#include <flutter_linux/flutter_linux.h>

#include <string>

namespace saq {

/// Registers both channels on [view]'s engine. Call once.
void RegisterChannels(FlView* view);

/// Stops audio and the frame timer; call before the engine goes away.
void ShutdownChannels();

/// Folder of the executable, with a trailing slash.
std::string ExeDir();

}  // namespace saq
