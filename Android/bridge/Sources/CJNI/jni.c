#ifdef __ANDROID__
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>

// Written in Swift, in TaxBridge.
extern int32_t tax_load(const uint8_t *json, int32_t count);
extern uint8_t *tax_call(const uint8_t *json, int32_t count, int32_t *outCount);

// Bytes, not strings: Java's own string bytes are not standard UTF-8.
JNIEXPORT jboolean JNICALL Java_com_flehnerz_cotaxwidget_Engine_load(JNIEnv *env, jobject self, jbyteArray json) {
    jsize n = (*env)->GetArrayLength(env, json);
    jbyte *bytes = (*env)->GetByteArrayElements(env, json, NULL);
    if (!bytes) return JNI_FALSE;
    int32_t ok = tax_load((const uint8_t *)bytes, n);
    (*env)->ReleaseByteArrayElements(env, json, bytes, JNI_ABORT);
    return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jbyteArray JNICALL Java_com_flehnerz_cotaxwidget_Engine_call(JNIEnv *env, jobject self, jbyteArray text) {
    jsize n = (*env)->GetArrayLength(env, text);
    jbyte *bytes = (*env)->GetByteArrayElements(env, text, NULL);
    if (!bytes) return NULL;
    int32_t count = 0;
    uint8_t *result = tax_call((const uint8_t *)bytes, n, &count);
    (*env)->ReleaseByteArrayElements(env, text, bytes, JNI_ABORT);
    jbyteArray out = (*env)->NewByteArray(env, count);
    if (out) (*env)->SetByteArrayRegion(env, out, 0, count, (const jbyte *)result);
    free(result);
    return out;
}
#endif
