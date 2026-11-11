/* Public patterned bytes and stubbed sodium calls ONLY. These tests do not
 * simulate kernel entropy faults, Android Binder death or SQL publication. */
#include "EntropyBridge.h"
#include <sodium/core.h>
#include <sodium/randombytes.h>
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int scenario, calls, ready_fd = -1;
static void (*misuse)(void);
static volatile sig_atomic_t owned_child;
static sigset_t cleanup_mask;
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t condition = PTHREAD_COND_INITIALIZER;
static int initializing, proceed;
static void finish(int code) {
  (void)sigprocmask(SIG_BLOCK, &cleanup_mask, NULL);
  const pid_t child = (pid_t)owned_child;
  if (child > 0) {
    (void)kill(child, SIGKILL);
    while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
  }
  _exit(code);
}
static void interrupted(int sig) { (void)sig; finish(2); }
static void check(int ok) { if (!ok) finish(1); }
int sodium_set_misuse_handler(void (*handler)(void)) {
  misuse = handler;
  return scenario == 1 ? -1 : 0;
}
int sodium_init(void) {
  if (scenario == 2) return -1;
  if (scenario == 7) {
    check(pthread_mutex_lock(&mutex) == 0);
    initializing = 1;
    check(pthread_cond_signal(&condition) == 0);
    while (!proceed) check(pthread_cond_wait(&condition, &mutex) == 0);
    check(pthread_mutex_unlock(&mutex) == 0);
  }
  return scenario == 4 ? 1 : 0;
}
const char *randombytes_implementation_name(void) {
  return scenario == 3 ? "deterministic-test" : "sysrandom";
}
void randombytes_buf(void *const out, const size_t size) {
  ++calls;
  if (scenario == 5) { misuse(); _exit(99); }
  if (scenario == 6) {
    check(write(ready_fd, "R", 1) == 1);
    for (;;) pause();
  }
  memset(out, 0xa7, size);
}
static void callback(void) { _exit(98); }
static void *initialize_thread(void *output) {
  *(int *)output = docsafe_entropy_initialize();
  return NULL;
}

static void exercise(int which) {
  scenario = which;
  unsigned char bytes[64]; memset(bytes, 0x5b, sizeof bytes);
  if (which == 7) {
    pthread_t thread; int result = 99;
    check(pthread_create(&thread, NULL, initialize_thread, &result) == 0);
    check(pthread_mutex_lock(&mutex) == 0);
    while (!initializing) check(pthread_cond_wait(&condition, &mutex) == 0);
    check(docsafe_entropy_initialize() == -1);
    proceed = 1;
    check(pthread_cond_signal(&condition) == 0);
    check(pthread_mutex_unlock(&mutex) == 0);
    check(pthread_join(thread, NULL) == 0 && result == -1);
    check(docsafe_entropy_initialize() == -1);
    check(rng_get_bytes(bytes, sizeof bytes, callback) == 0 && calls == 0);
    _exit(0);
  }
  if (which == 0) {
    check(rng_get_bytes(bytes, sizeof bytes, callback) == 0 && calls == 0);
    for (size_t i = 0; i < sizeof bytes; ++i) check(bytes[i] == 0x5b);
    _exit(0);
  }
  if (which >= 1 && which <= 3) {
    check(docsafe_entropy_initialize() == -1);
    check(docsafe_entropy_initialize() == -1);
    check(rng_get_bytes(bytes, sizeof bytes, callback) == 0 && calls == 0);
    for (size_t i = 0; i < sizeof bytes; ++i) check(bytes[i] == 0x5b);
    _exit(0);
  }
  check(docsafe_entropy_initialize() == 0);
  check(docsafe_entropy_initialize() == 0);
  check(rng_get_bytes(NULL, 32, callback) == 0);
  check(rng_get_bytes(bytes, 0, callback) == 0);
  check(rng_get_bytes(bytes, 65537, callback) == 0 && calls == 0);
  check(rng_get_bytes(bytes, sizeof bytes, callback) == sizeof bytes);
  for (size_t i = 0; i < sizeof bytes; ++i) check(bytes[i] == 0xa7);
  check(calls == 1);
  _exit(0);
}
int main(void) {
  check(sigemptyset(&cleanup_mask) == 0);
  check(sigaddset(&cleanup_mask, SIGALRM) == 0);
  check(sigaddset(&cleanup_mask, SIGTERM) == 0);
  check(sigaddset(&cleanup_mask, SIGINT) == 0);
  struct sigaction action; memset(&action, 0, sizeof action);
  action.sa_handler = interrupted; action.sa_mask = cleanup_mask;
  check(sigaction(SIGALRM, &action, NULL) == 0);
  check(sigaction(SIGTERM, &action, NULL) == 0);
  check(sigaction(SIGINT, &action, NULL) == 0);
  alarm(15);
  for (int which = 0; which <= 8; ++which) {
    int pipefd[2]; check(pipe(pipefd) == 0);
    sigset_t previous;
    check(sigprocmask(SIG_BLOCK, &cleanup_mask, &previous) == 0);
    const pid_t pid = fork(); check(pid >= 0);
    if (pid == 0) {
      owned_child = 0;
      alarm(4); /* Independent bound even if the test parent is killed. */
      check(sigprocmask(SIG_SETMASK, &previous, NULL) == 0);
      close(pipefd[0]); ready_fd = pipefd[1]; exercise(which);
    }
    owned_child = (sig_atomic_t)pid;
    check(sigprocmask(SIG_SETMASK, &previous, NULL) == 0);
    close(pipefd[1]);
    if (which == 6) {
      char marker; check(read(pipefd[0], &marker, 1) == 1 && marker == 'R');
      check(kill(pid, SIGKILL) == 0);
    }
    close(pipefd[0]);
    check(sigprocmask(SIG_BLOCK, &cleanup_mask, &previous) == 0);
    int status; pid_t reaped;
    do { reaped = waitpid(pid, &status, 0); } while (reaped < 0 && errno == EINTR);
    /* No cleanup callback can see a PID after this process has reaped it. */
    owned_child = 0;
    check(sigprocmask(SIG_SETMASK, &previous, NULL) == 0);
    check(reaped == pid);
    if (which == 6) check(WIFSIGNALED(status) && WTERMSIG(status) == SIGKILL);
    else check(WIFEXITED(status) && WEXITSTATUS(status) == (which == 5 ? 86 : 0));
  }
  puts("PASS_ENTROPY_ADAPTER_CONTRACT groups=9 stubs_only=true os_and_android_faults=false");
  return 0;
}
