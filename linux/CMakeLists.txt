# Project-level configuration.
cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "saq_listener")
# The unique GTK application identifier for this application. See:
# https://wiki.gnome.org/HowDoI/ChooseApplicationID
set(APPLICATION_ID "de.dl1kvn.saqlistener")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(SET CMP0063 NEW)

# Load bundled libraries from the lib/ directory relative to the binary.
set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

# Root filesystem for cross-building.
if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

# Define build configuration options.
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# System-level dependencies.
find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)
# Audio through PulseAudio (also served by PipeWire via pipewire-pulse).
pkg_check_modules(PULSE REQUIRED IMPORTED_TARGET libpulse-simple libpulse)

# ---- SAQ Listener: shared sources and ONNX Runtime ----
# The DSP and the CW decoder wrapper are shared with the Windows runner,
# cw_deep.cpp (CW decoder) and the assets with the Android build.
set(SAQ_SHARED_CPP "${CMAKE_CURRENT_SOURCE_DIR}/../windows/runner")
set(SAQ_ANDROID_CPP "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/main/cpp")
set(SAQ_ANDROID_ASSETS "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/main/assets")
set(SAQ_ICON "${CMAKE_CURRENT_SOURCE_DIR}/../android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png")

set(ORT_VERSION 1.20.0)
set(ORT_DL "${CMAKE_BINARY_DIR}/ort_download")
set(ORT_TGZ "${ORT_DL}/onnxruntime-linux-x64-${ORT_VERSION}.tgz")
set(ORT_DIR "${ORT_DL}/onnxruntime-linux-x64-${ORT_VERSION}")
if(NOT EXISTS "${ORT_TGZ}")
  message(STATUS "DeepCW: downloading onnxruntime-linux-x64 ${ORT_VERSION}")
  file(DOWNLOAD
    "https://github.com/microsoft/onnxruntime/releases/download/v${ORT_VERSION}/onnxruntime-linux-x64-${ORT_VERSION}.tgz"
    "${ORT_TGZ}.part"
    EXPECTED_HASH SHA256=aa70d48b22e264b82e83f63245b51ddc9a47ae4a3a66903efaff1ba68b7b5930
    TLS_VERIFY ON STATUS st)
  list(GET st 0 code)
  if(NOT code EQUAL 0)
    message(FATAL_ERROR "DeepCW: cannot download onnxruntime-linux-x64: ${st}")
  endif()
  file(RENAME "${ORT_TGZ}.part" "${ORT_TGZ}")
endif()
if(NOT EXISTS "${ORT_DIR}/lib/libonnxruntime.so.${ORT_VERSION}")
  file(ARCHIVE_EXTRACT INPUT "${ORT_TGZ}" DESTINATION "${ORT_DL}"
    PATTERNS "*/include/*" "*/lib/libonnxruntime.so.${ORT_VERSION}" "*/LICENSE"
    "*/ThirdPartyNotices.txt")
endif()

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)

# Only the install-generated bundle's copy of the executable will launch
# correctly, since the resources must in the right relative locations. To avoid
# people trying to run the unbundled copy, put it in a subdirectory instead of
# the default top-level location.
set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# By default, "installing" just makes a relocatable bundle in the build
# directory.
set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

# Start with a clean build bundle directory every time.
install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

# ---- SAQ Listener: CW decoder (ONNX Runtime), offline pages, icon ----
# cw_deep.cpp loads "libonnxruntime.so" via dlopen; the RUNPATH $ORIGIN/lib
# finds it in the bundle.
install(FILES "${ORT_DIR}/lib/libonnxruntime.so.${ORT_VERSION}"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" RENAME "libonnxruntime.so" COMPONENT Runtime)
install(FILES "${ORT_DIR}/LICENSE" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/deepcw"
  RENAME "LICENSE-onnxruntime.txt" COMPONENT Runtime)
install(FILES "${ORT_DIR}/ThirdPartyNotices.txt" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/deepcw"
  RENAME "ThirdPartyNotices-onnxruntime.txt" COMPONENT Runtime)
install(DIRECTORY "${SAQ_ANDROID_ASSETS}/deepcw/"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/deepcw" COMPONENT Runtime)
install(DIRECTORY "${SAQ_ANDROID_ASSETS}/docs/"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/docs" COMPONENT Runtime)
install(FILES "${SAQ_ICON}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  RENAME "app_icon.png" COMPONENT Runtime)

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
