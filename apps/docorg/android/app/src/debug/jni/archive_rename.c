#define _GNU_SOURCE 1
#include <jni.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>

static int valid_name(const char *name, const char *suffix) {
    if (strlen(name) != 32 + strlen(suffix)) return 0;
    for (int i = 0; i < 32; ++i) {
        if (!((name[i] >= '0' && name[i] <= '9') ||
              (name[i] >= 'a' && name[i] <= 'f'))) return 0;
    }
    return strcmp(name + 32, suffix) == 0;
}

/* Only native-derived sibling archive names; never paths from a Flutter call.
 * API30 matches the archive bridge. No overwrite/copy/link fallback or retry.
 * No descriptors are acquired, so this adds no ambiguous-close ownership. */
JNIEXPORT void JNICALL
Java_dev_docorg_docorg_storage_ExperimentalArchiveRename_renameNoReplace(
        JNIEnv *env, jclass type, jstring source, jstring target) {
    (void)type;
    if (source == NULL || target == NULL) {
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"),
                        "Archive rename arguments required");
        return;
    }
    const char *from = (*env)->GetStringUTFChars(env, source, NULL);
    if (from == NULL) return;
    const char *to = (*env)->GetStringUTFChars(env, target, NULL);
    if (to == NULL) { (*env)->ReleaseStringUTFChars(env, source, from); return; }
    const char *from_name = strrchr(from, '/'), *to_name = strrchr(to, '/');
    int allowed = from[0] == '/' && to[0] == '/' &&
        strlen(from) < 4096 && strlen(to) < 4096 &&
        from_name != NULL && to_name != NULL &&
        (from_name - from) == (to_name - to) &&
        memcmp(from, to, (size_t)(from_name - from)) == 0 &&
        valid_name(from_name + 1, ".backup.pending") &&
        valid_name(to_name + 1, ".dsafe");
    int error = allowed
        ? (renameat2(AT_FDCWD, from, AT_FDCWD, to, RENAME_NOREPLACE) == 0 ? 0 : errno)
        : EINVAL;
    (*env)->ReleaseStringUTFChars(env, target, to);
    (*env)->ReleaseStringUTFChars(env, source, from);
    if (error != 0) {
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"),
                        strerror(error));
    }
}
