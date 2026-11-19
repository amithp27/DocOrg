#ifndef DOCSAFE_INDEX_H
#define DOCSAFE_INDEX_H
#include <stddef.h>
#include <stdint.h>
/* Disposable encrypted metadata only. The caller owns a private, non-shared
 * path, one worker/handle, and exact handle lifetime across interrupt/close.
 * No function confers authority to read, change, delete or publish vault files. */
typedef struct docsafe_index docsafe_index;
enum { DI_OK=0, DI_ARGUMENT=1, DI_SQL=2, DI_MISMATCH=3, DI_INTERRUPTED=4,
       DI_BUSY=5, DI_CIPHER=6, DI_INCOMPLETE=7 };
typedef struct { int kind; const char *id; } di_link;
typedef struct {
  int kind; /* 0 document, 1 member, 2 trip */
  const char *id, *type;
  int64_t created_us;
  const unsigned char *payload; size_t payload_bytes;
  const char *const *normalized_fields; size_t field_count;
  const di_link *links; size_t link_count; /* document -> member/trip */
} di_record;
typedef struct {
  int kind, newest, has_cursor;
  const char *normalized_text, *person_id, *trip_id, *type, *cursor_id;
  int64_t from_us, to_us, cursor_us; /* from inclusive; to exclusive; -1 absent */
  int limit; /* 1..200, <=512 KiB reply */
  int deadline_ms; /* 1..2000; earliest-opportunity cancellation, not IO kill */
} di_query;
typedef int (*di_row)(void *, const char *, int64_t, const unsigned char *, size_t);
/* Keys are exactly 32 high-entropy bytes; no password/passphrase fallback. */
int docsafe_index_open(const char *path, const unsigned char *key, size_t key_bytes,
                      int create, docsafe_index **out);
int docsafe_index_begin(docsafe_index *, const unsigned char *cookie, size_t bytes);
int docsafe_index_begin_update(docsafe_index *, const unsigned char *old_cookie, size_t old_bytes, const unsigned char *new_cookie, size_t new_bytes);
int docsafe_index_remove(docsafe_index *, int kind, const char *id);
int docsafe_index_put(docsafe_index *, const di_record *);
int docsafe_index_flush(docsafe_index *); /* batches at most128 records */
int docsafe_index_finish(docsafe_index *, const int64_t expected_counts[3]);
int docsafe_index_admit(docsafe_index *, const unsigned char *cookie, size_t bytes);
/* Callback rows/more are provisional until DI_OK; discard them on failure. */
int docsafe_index_query(docsafe_index *, const di_query *, di_row, void *, int *more);
void docsafe_index_interrupt(docsafe_index *); /* caller retains exact live handle */
int docsafe_index_close(docsafe_index **); /* BUSY retains handle, never close_v2 */
#ifdef DI_TESTING
int docsafe_index_test_plan(docsafe_index *, const di_query *, int (*)(void *, const char *), void *);
int docsafe_index_test_no_growth(docsafe_index *);
#endif
#endif
