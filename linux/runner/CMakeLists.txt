cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "audio_engine.cc"
  "prefs.cc"
  "saq_channels.cc"
  "${SAQ_SHARED_CPP}/saq_dsp.cpp"
  "${SAQ_SHARED_CPP}/cw_decoder.cpp"
  "${SAQ_ANDROID_CPP}/cw_deep.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK PkgConfig::PULSE ${CMAKE_DL_LIBS})
find_package(Threads REQUIRED)
target_link_libraries(${BINARY_NAME} PRIVATE Threads::Threads)

# Own headers first, then the ones shared with the Windows runner.
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}"
  "${CMAKE_CURRENT_SOURCE_DIR}" "${SAQ_SHARED_CPP}" "${ORT_DIR}/include")

# Shared sources are written for MSVC /W4 and clang; no -Werror for them.
set_source_files_properties("${SAQ_SHARED_CPP}/saq_dsp.cpp" "${SAQ_SHARED_CPP}/cw_decoder.cpp"
  "${SAQ_ANDROID_CPP}/cw_deep.cpp" PROPERTIES COMPILE_OPTIONS "-Wno-error")
