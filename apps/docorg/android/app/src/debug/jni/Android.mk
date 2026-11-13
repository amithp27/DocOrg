LOCAL_PATH := $(call my-dir)
ifeq ($(DOCSAFE_DEBUG_ARCHIVE),1)
include $(CLEAR_VARS)
LOCAL_MODULE := docsafe_archive
LOCAL_SRC_FILES := archive_rename.c
LOCAL_CFLAGS := -Wall -Wextra -Werror
include $(BUILD_SHARED_LIBRARY)
endif
