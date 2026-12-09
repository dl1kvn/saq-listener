# DeepCW (KI-CW-Decoder) fuer SAQ Listener: libcwdeep.so
#
# cw_deep.cpp stammt aus qlogger_ui (android/app/src/main/cpp, Stand cba1131),
# Modell und Verfahren von https://github.com/e04/deepcw-engine (MIT).
# ONNX Runtime kommt zur Laufzeit aus dem onnxruntime-android-AAR
# (Gradle-Abhaengigkeit, gleiche Version); hier werden nur die Header
# aus demselben AAR gebraucht.
cmake_minimum_required(VERSION 3.18)
project(saqrx_native C CXX)

set(ORT_VERSION 1.20.0)
set(ORT_DL "${CMAKE_BINARY_DIR}/ort_download")
set(ORT_AAR "${ORT_DL}/onnxruntime-android-${ORT_VERSION}.aar")

if(NOT EXISTS "${ORT_AAR}")
  message(STATUS "DeepCW: lade onnxruntime-android ${ORT_VERSION}")
  file(DOWNLOAD
    "https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/${ORT_VERSION}/onnxruntime-android-${ORT_VERSION}.aar"
    "${ORT_AAR}.part"
    EXPECTED_HASH SHA256=07a8f71ef890afed8c6087a56220e6d558a492804276ee2dd7cb7f6262242027
    TLS_VERIFY ON STATUS st)
  list(GET st 0 code)
  if(NOT code EQUAL 0)
    message(FATAL_ERROR "DeepCW: onnxruntime-android laesst sich nicht laden: ${st}")
  endif()
  file(RENAME "${ORT_AAR}.part" "${ORT_AAR}")
endif()

if(NOT EXISTS "${ORT_DL}/headers/onnxruntime_c_api.h")
  file(ARCHIVE_EXTRACT INPUT "${ORT_AAR}" DESTINATION "${ORT_DL}"
    PATTERNS "headers/*")
endif()

add_library(cwdeep SHARED cw_deep.cpp saq_jni.cpp)
target_include_directories(cwdeep PRIVATE "${ORT_DL}/headers")
target_compile_features(cwdeep PRIVATE cxx_std_17)
target_compile_options(cwdeep PRIVATE -O2 -fvisibility=hidden)
target_link_libraries(cwdeep PRIVATE dl log)
# 16-KB-Seiten (Android 15+)
target_link_options(cwdeep PRIVATE "-Wl,-z,max-page-size=16384")
