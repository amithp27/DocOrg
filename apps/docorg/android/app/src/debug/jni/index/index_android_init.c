/* Android worker-only owned entropy initialization before any SQLCipher call. */
#include <jni.h>
#include "EntropyBridge.h"
JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm,void *reserved) {
  (void)vm;(void)reserved;
  return docsafe_entropy_initialize()==0 ? JNI_VERSION_1_6 : JNI_ERR;
}
