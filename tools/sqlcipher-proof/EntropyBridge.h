/* Generated-only native index candidate. Never install in the app process. */
#ifndef DOCSAFE_ENTROPY_BRIDGE_H
#define DOCSAFE_ENTROPY_BRIDGE_H

/* Call before SQLCipher initialization or key transfer in the owned worker.
 * Failure is permanent for this process; replacement requires observed death.
 * Successful initialization is idempotent. No runtime RNG setter is permitted. */
int docsafe_entropy_initialize(void);

/* Sole replacement for LTC's rng_get_bytes.c, which MUST NOT be linked.
 * Public LTC ABI; callback is deliberately unused. Requests are bounded to
 * 64 KiB (the pinned SQLCipher provider asks for FORTUNA_MAX_SZ=32 bytes).
 * Returns zero without accessing output on precondition failure; otherwise
 * default libsodium supplies every byte or does not return normally. */
unsigned long rng_get_bytes(unsigned char *out, unsigned long length,
                            void (*callback)(void));
#endif
