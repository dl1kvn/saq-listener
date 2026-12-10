// Platform side of the Windows build: serves the same channels as
// android/.../MainActivity.kt, so the Dart code stays the same:
//   MethodChannel "saqrx/control"  (start, stop, setLo, ...)
//   EventChannel  "saqrx/spectrum" (spectrum frames at 20 fps)
#pragma once

#include <flutter/flutter_engine.h>

namespace saq {

/// Registers both channels on [engine]. Call once, after the engine exists.
void RegisterChannels(flutter::FlutterEngine* engine);

/// Stops audio and the frame timer; call before the engine goes away.
void ShutdownChannels();

}  // namespace saq
