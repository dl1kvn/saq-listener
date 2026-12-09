// JNI-Bruecke von SAQ Listener (Kotlin, de.dl1kvn.saqlistener.CwDecoder) zur
// cwsk_*-Schnittstelle von cw_deep.cpp.
#include <jni.h>

#include <string>
#include <vector>

extern "C" {
void* cwsk_create_in(int sampleRate, const char* modelDir);
void cwsk_destroy(void* h);
int cwsk_open_focus(void* h, float hz);
void cwsk_retune(void* h, int id, float hz);
void cwsk_process(void* h, const float* samples, int n);
int cwsk_take_text(void* h, int id, char* buf, int cap);
int cwsk_last_error(char* buf, int cap);
}

#define JNI_FN(name) extern "C" JNIEXPORT __attribute__((visibility("default")))

JNI_FN(create) jlong JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeCreate(JNIEnv* env, jclass, jint rate, jstring dir) {
  const char* d = env->GetStringUTFChars(dir, nullptr);
  void* h = cwsk_create_in(rate, d);
  env->ReleaseStringUTFChars(dir, d);
  return reinterpret_cast<jlong>(h);
}

JNI_FN(destroy) void JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeDestroy(JNIEnv*, jclass, jlong h) {
  cwsk_destroy(reinterpret_cast<void*>(h));
}

JNI_FN(open) jint JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeOpenFocus(JNIEnv*, jclass, jlong h, jfloat hz) {
  return cwsk_open_focus(reinterpret_cast<void*>(h), hz);
}

JNI_FN(retune) void JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeRetune(JNIEnv*, jclass, jlong h, jint id, jfloat hz) {
  cwsk_retune(reinterpret_cast<void*>(h), id, hz);
}

JNI_FN(process) void JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeProcess(JNIEnv* env, jclass, jlong h, jfloatArray buf,
                                                 jint n) {
  void* data = env->GetPrimitiveArrayCritical(buf, nullptr);
  if (data == nullptr) return;
  cwsk_process(reinterpret_cast<void*>(h), static_cast<const float*>(data), n);
  env->ReleasePrimitiveArrayCritical(buf, data, JNI_ABORT);
}

JNI_FN(take) jstring JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeTakeText(JNIEnv* env, jclass, jlong h, jint id) {
  char buf[1024];
  const int n = cwsk_take_text(reinterpret_cast<void*>(h), id, buf, sizeof(buf));
  return env->NewStringUTF(std::string(buf, n).c_str());
}

JNI_FN(error) jstring JNICALL
Java_de_dl1kvn_saqlistener_CwDecoder_nativeLastError(JNIEnv* env, jclass) {
  char buf[512];
  const int n = cwsk_last_error(buf, sizeof(buf));
  return env->NewStringUTF(std::string(buf, n).c_str());
}
