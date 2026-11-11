#include "EntropyBridge.h"
#include <sodium/core.h>
#include <sodium/randombytes.h>
#include <stdatomic.h>
#include <string.h>
#include <unistd.h>

/* This handler reduces ordinary entropy-failure aborts. The pinned sodium
 * misuse path can skip it on an internal lock failure, so this is NOT a
 * no-tombstone or physical-erasure guarantee. Never log or callback into Java. */
static void entropy_unavailable(void) { _exit(86); }

/* 0 new, 1 initializing, 2 ready, 3 permanently refused. */
static atomic_int state = ATOMIC_VAR_INIT(0);

int docsafe_entropy_initialize(void) {
  int expected = 0;
  if (!atomic_compare_exchange_strong_explicit(&state, &expected, 1,
         memory_order_acq_rel, memory_order_acquire)) {
    if (expected == 2) return 0;
    /* An overlapping initializer refuses the process permanently. The first
     * initializer must not overwrite this refusal when its work completes. */
    atomic_store_explicit(&state, 3, memory_order_release);
    return -1;
  }
  /* Worker owns this sodium instance and has not started SQL/transfer work. */
  if (sodium_set_misuse_handler(entropy_unavailable) != 0 || sodium_init() < 0) {
    atomic_store_explicit(&state, 3, memory_order_release);
    return -1;
  }
  const char *name = randombytes_implementation_name();
  /* Diagnostic configuration guard, not authentication of an implementation. */
  if (name == NULL || strcmp(name, "sysrandom") != 0) {
    atomic_store_explicit(&state, 3, memory_order_release);
    return -1;
  }
  expected = 1;
  return atomic_compare_exchange_strong_explicit(&state, &expected, 2,
           memory_order_acq_rel, memory_order_acquire) ? 0 : -1;
}

unsigned long rng_get_bytes(unsigned char *out, unsigned long length,
                            void (*callback)(void)) {
  (void)callback;
  if (out == NULL || length == 0 || length > 65536UL ||
      atomic_load_explicit(&state, memory_order_acquire) != 2) return 0;
  /* The fixed bound fits size_t on every supported Android ABI. */
  randombytes_buf(out, (size_t)length);
  return length;
}
