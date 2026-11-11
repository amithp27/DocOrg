/* Owned ARM64 standalone test only. Filters this fresh process, never adb,
 * the app, another process or system settings. No app keys or database input.
 * Combined OS-source denial is NOT attribution to a particular failure path. */
#include "EntropyBridge.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#if !defined(__aarch64__)
#error This generated fault driver is ARM64 only
#endif

static int emit(const char *message) {
  const size_t size = strlen(message);
  return write(STDOUT_FILENO, message, size) == (ssize_t)size;
}
static int install_filter(void) {
  struct sock_filter filter[] = {
    BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_AARCH64, 1, 0),
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | ENOSYS),
    BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_getrandom, 0, 1),
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EIO),
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_read, 0, 1),
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EIO),
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_openat, 0, 1),
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EACCES),
#ifdef SYS_open
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_open, 0, 1),
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EACCES),
#endif
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
  };
  struct sock_fprog program = {(unsigned short)(sizeof filter / sizeof filter[0]), filter};
  return prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL) == 0 &&
         prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program, 0UL, 0UL) == 0;
}
static int verify_denials(void) {
  unsigned char byte = 0x5b;
  errno = 0;
  if (syscall(SYS_getrandom, &byte, (size_t)1, 0) != -1 || errno != EIO) return 0;
  errno = 0;
  if (syscall(SYS_read, -1, &byte, (size_t)1) != -1 || errno != EIO) return 0;
  errno = 0;
  if (syscall(SYS_openat, AT_FDCWD, "/dev/urandom", O_RDONLY | O_CLOEXEC, 0) != -1 ||
      errno != EACCES) return 0;
#ifdef SYS_open
  errno = 0;
  if (syscall(SYS_open, "/dev/urandom", O_RDONLY | O_CLOEXEC, 0) != -1 || errno != EACCES) return 0;
#endif
  return byte == 0x5b;
}
static void clear(unsigned char *bytes, size_t size) {
  volatile unsigned char *p = bytes;
  while (size--) *p++ = 0;
}
int main(int argc, char **argv) {
  if (argc != 2 || (strcmp(argv[1], "before") && strcmp(argv[1], "after"))) return 2;
  const int after = strcmp(argv[1], "after") == 0;
  unsigned char bytes[32]; memset(bytes, 0x5b, sizeof bytes);
  if (after) {
    if (docsafe_entropy_initialize() != 0 ||
        rng_get_bytes(bytes, sizeof bytes, NULL) != sizeof bytes) return 1;
    clear(bytes, sizeof bytes);
    if (!emit("READY_ENTROPY_AFTER_BASELINE\n")) return 1;
  } else if (!emit("READY_ENTROPY_BEFORE_INITIALIZATION\n")) return 1;
  if (!install_filter() || !verify_denials()) {
    (void)emit("NOT_RUN_ENTROPY_FILTER_SETUP\n");
    return 77;
  }
  if (!emit("VERIFIED_ENTROPY_OS_DENIALS\nENTER_ENTROPY_ADAPTER\n")) return 1;
  if (!after && docsafe_entropy_initialize() != 0) return 1;
  (void)rng_get_bytes(bytes, sizeof bytes, NULL);
  clear(bytes, sizeof bytes);
  (void)emit("FAIL_ENTROPY_RETURNED_NORMALLY\n");
  return 1; /* Only the real adapter misuse handler may exit86. */
}
