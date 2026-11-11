/* Generated-only engine feasibility. Public fixture key, no real vault input.
 * Not an application adapter, database format or hardware-custody bypass. */
#include "sqlite3.h"
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef DOCSAFE_REFERENCE_ENTROPY
#include "EntropyBridge.h"
#endif

#ifndef DOCSAFE_REFERENCE_PROVIDER
#define DOCSAFE_REFERENCE_PROVIDER "commoncrypto"
#endif
#ifndef DOCSAFE_REFERENCE_TEMP_OPTION
#define DOCSAFE_REFERENCE_TEMP_OPTION "TEMP_STORE=3"
#endif
#ifndef DOCSAFE_REFERENCE_BANNER
#define DOCSAFE_REFERENCE_BANNER "PASS_SQLCIPHER_COMMONCRYPTO_REFERENCE"
#endif

static void require(int ok, const char *label) {
  if (!ok) { fprintf(stderr, "FAIL_SQLCIPHER_REFERENCE %s\n", label); exit(1); }
}
static void wipe(void *buffer, size_t length) {
  volatile unsigned char *p = buffer;
  while (length--) *p++ = 0;
}
static void key(sqlite3 *db, int wrong) {
  /* Produce x'<64hex>' in mutable storage, never a secret String/SQL text. */
  static const char hex[] = "0123456789abcdef";
  unsigned char raw[32], spec[67];
  memset(raw, 7, sizeof raw); if (wrong) raw[0] ^= 1;
  spec[0] = 'x'; spec[1] = '\''; spec[66] = '\'';
  for (int i = 0; i < 32; ++i) {
    spec[2 + i * 2] = hex[raw[i] >> 4];
    spec[3 + i * 2] = hex[raw[i] & 15];
  }
  const int rc = sqlite3_key(db, spec, sizeof spec);
  wipe(raw, sizeof raw); wipe(spec, sizeof spec);
  require(rc == SQLITE_OK, "key-api");
}
static void exec_ok(sqlite3 *db, const char *sql) {
  require(sqlite3_exec(db, sql, NULL, NULL, NULL) == SQLITE_OK, "statement");
}
static void scalar(sqlite3 *db, const char *sql, const char *expected) {
  sqlite3_stmt *s = NULL;
  require(sqlite3_prepare_v2(db, sql, -1, &s, NULL) == SQLITE_OK, "scalar-prepare");
  require(sqlite3_step(s) == SQLITE_ROW, "scalar-row");
  const unsigned char *value = sqlite3_column_text(s, 0);
  require(value && strcmp((const char *)value, expected) == 0, "scalar-value");
  require(sqlite3_step(s) == SQLITE_DONE, "scalar-end");
  require(sqlite3_finalize(s) == SQLITE_OK, "scalar-finalize");
}
static sqlite3 *open_keyed(const char *path, int wrong) {
  sqlite3 *db = NULL;
  require(sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK, "open");
  key(db, wrong);
  return db;
}
static void close_joined(sqlite3 *db) {
  /* Unlike close_v2 this refuses outstanding handles instead of deferring. */
  require(sqlite3_close(db) == SQLITE_OK, "joined-close");
}
static void rejected_schema(sqlite3 *db) {
  sqlite3_stmt *s = NULL;
  int rc = sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_schema", -1, &s, NULL);
  if (rc == SQLITE_OK) rc = sqlite3_step(s);
  if (s) sqlite3_finalize(s);
  const int primary = rc & 255;
  require(primary == SQLITE_NOTADB || primary == SQLITE_CORRUPT, "wrong-key-or-tamper");
  close_joined(db);
}
int main(int argc, char **argv) {
  require(argc == 2, "owned-fixture-directory-required");
#ifdef DOCSAFE_REFERENCE_ENTROPY
  require(docsafe_entropy_initialize() == 0, "entropy-initialize");
#endif
  char healthy[4096], altered[4096];
  const int a = snprintf(healthy, sizeof healthy, "%s/healthy.db", argv[1]);
  const int b = snprintf(altered, sizeof altered, "%s/altered.db", argv[1]);
  require(a > 0 && (size_t)a < sizeof healthy && b > 0 && (size_t)b < sizeof altered, "path-bound");
  int fd = open(healthy, O_CREAT | O_EXCL | O_WRONLY, 0600);
  require(fd >= 0, "new-exclusive-fixture"); require(close(fd) == 0, "fixture-close");
  sqlite3 *db = open_keyed(healthy, 0);
  require(sqlite3_compileoption_used(DOCSAFE_REFERENCE_TEMP_OPTION), "compiled-temp-policy");
  scalar(db, "PRAGMA cipher_version", "4.20.0 community");
  scalar(db, "PRAGMA cipher_provider", DOCSAFE_REFERENCE_PROVIDER);
  scalar(db, "PRAGMA cipher_status", "1");
  exec_ok(db, "PRAGMA cipher_memory_security=ON; PRAGMA temp_store=MEMORY;");
  scalar(db, "PRAGMA cipher_memory_security", "1");
  scalar(db, "PRAGMA temp_store", "2");
  scalar(db, "PRAGMA cipher_use_hmac", "1");
  scalar(db, "PRAGMA cipher_plaintext_header_size", "0");
  exec_ok(db, "CREATE TABLE generated(id INTEGER PRIMARY KEY, name TEXT);"
      "INSERT INTO generated VALUES(1,'DocSafe-generated-projection-marker');"
      "CREATE TEMP TABLE scratch(value TEXT); INSERT INTO scratch VALUES('DocSafe-generated-projection-marker');");
  scalar(db, "SELECT name FROM generated", "DocSafe-generated-projection-marker");
  scalar(db, "PRAGMA integrity_check", "ok");
  sqlite3_stmt *integrity = NULL;
  require(sqlite3_prepare_v2(db, "PRAGMA cipher_integrity_check", -1, &integrity, NULL) == SQLITE_OK, "cipher-check");
  require(sqlite3_step(integrity) == SQLITE_DONE, "cipher-check-empty-errors");
  require(sqlite3_finalize(integrity) == SQLITE_OK, "cipher-check-finalize");
  close_joined(db);
  db = open_keyed(healthy, 0);
  scalar(db, "SELECT name FROM generated", "DocSafe-generated-projection-marker");
  close_joined(db);
  rejected_schema(open_keyed(healthy, 1));
  fd = open(altered, O_CREAT | O_EXCL | O_WRONLY, 0600);
  require(fd >= 0, "new-exclusive-tamper-copy");
  FILE *in = fopen(healthy, "rb"), *out = fdopen(fd, "wb");
  require(in && out, "new-tamper-copy");
  unsigned char buffer[65536]; size_t got, total = 0;
  while ((got = fread(buffer, 1, sizeof buffer, in))) {
    total += got; require(total <= 1048576, "fixture-size-bound");
    require(fwrite(buffer, 1, got, out) == got, "fixture-copy");
  }
  require(!ferror(in) && fclose(in) == 0 && fclose(out) == 0, "copy-close");
  wipe(buffer, sizeof buffer);
  fd = open(altered, O_RDWR); require(fd >= 0 && total > 128, "tamper-open");
  unsigned char byte;
  require(pread(fd, &byte, 1, 128) == 1, "tamper-read"); byte ^= 1;
  require(pwrite(fd, &byte, 1, 128) == 1 && close(fd) == 0, "tamper-write");
  rejected_schema(open_keyed(altered, 0));
  db = open_keyed(healthy, 0);
  scalar(db, "SELECT count(*) FROM generated", "1"); close_joined(db);
  require(sqlite3_shutdown() == SQLITE_OK, "shutdown");
  printf("sqlite_version=%s\n", sqlite3_libversion());
  puts(DOCSAFE_REFERENCE_BANNER " groups=6 app_provider_hardware_and_temp_spill_admission=false");
  return 0;
}
