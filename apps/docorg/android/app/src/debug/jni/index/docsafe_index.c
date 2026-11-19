#include "docsafe_index.h"
#include "sqlite3.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <stdio.h>

#define DI_MAX_PAYLOAD 12288
#define DI_MAX_REPLY 524288
#define DI_MAX_TEXT 4096
struct docsafe_index {
  sqlite3 *db;
  atomic_int cancelled;
  atomic_flag busy;
  int building, admitted, batch_count, transaction, updating;
  int64_t deadline_ns;
};
static void wipe(void *p, size_t n) { volatile unsigned char *b=p; while(n--) *b++=0; }
static int64_t now_ns(void) {
  struct timespec t;
  if(clock_gettime(CLOCK_MONOTONIC,&t)) return -1;
  return (int64_t)t.tv_sec*1000000000LL+t.tv_nsec;
}
static int progress(void *ctx) {
  docsafe_index *h=ctx; int64_t now=now_ns();
  return atomic_load(&h->cancelled) || now<0 || (h->deadline_ns && now>=h->deadline_ns);
}
static int status(int rc) {
  if(rc==SQLITE_OK || rc==SQLITE_DONE) return DI_OK;
  if((rc&255)==SQLITE_INTERRUPT) return DI_INTERRUPTED;
  if((rc&255)==SQLITE_BUSY || (rc&255)==SQLITE_LOCKED) return DI_BUSY;
  return DI_SQL;
}
static int enter(docsafe_index *h) {
  if(!h) return DI_ARGUMENT;
  if(atomic_flag_test_and_set(&h->busy)) return DI_BUSY;
  return DI_OK;
}
static int leave(docsafe_index *h,int rc) { atomic_flag_clear(&h->busy); return rc; }
static int sql(docsafe_index *h,const char *text) { return status(sqlite3_exec(h->db,text,0,0,0)); }
static int text_bound(const char *s,size_t max,int empty) {
  if(!s) return 0;
  size_t n=strnlen(s,max+1); return n<=max && (empty || n>0);
}
/* Strict Unicode scalar boundaries. Normalization is supplied by portable Dart.
 * Non-NUL controls are literal text too: joined search fields contain LF, and
 * pasted query characters must retain the portable reference semantics. Every
 * SQL value/gram is length-bound data, never interpolated SQL or a log string. */
static int offsets(const char *s,size_t *at,size_t *count) {
  size_t n=strlen(s),i=0,c=0;
  if(n>DI_MAX_TEXT) return 0;
  while(i<n) {
    at[c++]=i;
    unsigned char a=(unsigned char)s[i++]; uint32_t cp; unsigned more;
    if(a<0x80) { if(!a) return 0; continue; }
    if(a>=0xc2 && a<=0xdf) { cp=a&31; more=1; }
    else if(a>=0xe0 && a<=0xef) { cp=a&15; more=2; }
    else if(a>=0xf0 && a<=0xf4) { cp=a&7; more=3; }
    else return 0;
    unsigned width=more;
    while(more--) { if(i>=n) return 0; unsigned char b=(unsigned char)s[i++]; if((b&0xc0)!=0x80) return 0; cp=(cp<<6)|(b&63); }
    if((width==2 && cp<0x800) || (width==3 && cp<0x10000) || cp>0x10ffff || (cp>=0xd800 && cp<=0xdfff)) return 0;
  }
  at[c]=n; *count=c; return 1;
}
/* Bind failure must never silently turn a filter into NULL or publish an
 * incomplete row. One worker executes statements; interruption binds nothing. */
static _Thread_local int binding_failure;
static void bound(int rc) { if(rc!=SQLITE_OK) binding_failure=rc; }
static int di_bind_text(sqlite3_stmt *s,int n,const char *p,int len,sqlite3_destructor_type d) { int rc=sqlite3_bind_text(s,n,p,len,d);bound(rc);return rc; }
static int di_bind_blob(sqlite3_stmt *s,int n,const void *p,int len,sqlite3_destructor_type d) { int rc=sqlite3_bind_blob(s,n,p,len,d);bound(rc);return rc; }
static int di_bind_int(sqlite3_stmt *s,int n,int v) { int rc=sqlite3_bind_int(s,n,v);bound(rc);return rc; }
static int di_bind_int64(sqlite3_stmt *s,int n,sqlite3_int64 v) { int rc=sqlite3_bind_int64(s,n,v);bound(rc);return rc; }
static int di_bind_null(sqlite3_stmt *s,int n) { int rc=sqlite3_bind_null(s,n);bound(rc);return rc; }
static int di_step(sqlite3_stmt *s) { return binding_failure?binding_failure:sqlite3_step(s); }
#define sqlite3_bind_text di_bind_text
#define sqlite3_bind_blob di_bind_blob
#define sqlite3_bind_int di_bind_int
#define sqlite3_bind_int64 di_bind_int64
#define sqlite3_bind_null di_bind_null
#define sqlite3_step di_step
static int prepare(docsafe_index *h,const char *q,sqlite3_stmt **s) { binding_failure=0; return status(sqlite3_prepare_v2(h->db,q,-1,s,0)); }
static void bind_text(sqlite3_stmt *s,int n,const char *v) {
  if(v) sqlite3_bind_text(s,n,v,-1,SQLITE_TRANSIENT); else sqlite3_bind_null(s,n);
}
static int scalar(docsafe_index *h,const char *q,const char *expected) {
  sqlite3_stmt *s=0; int out=prepare(h,q,&s);
  if(out==DI_OK) {
    int rc=sqlite3_step(s); const unsigned char *v=rc==SQLITE_ROW?sqlite3_column_text(s,0):0;
    if(!v || strcmp((const char*)v,expected) || sqlite3_step(s)!=SQLITE_DONE) out=DI_CIPHER;
  }
  int end=sqlite3_finalize(s); return out?out:status(end);
}
int docsafe_index_open(const char *path,const unsigned char *key,size_t bytes,int create,docsafe_index **out) {
  if(!path || !key || bytes!=32 || !out || *out || (create!=0 && create!=1)) return DI_ARGUMENT;
  struct stat st;
  if(create) {
    int fd=open(path,O_RDWR|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
    if(fd<0) return DI_SQL;
    if(close(fd)) return DI_SQL;
  } else if(lstat(path,&st) || !S_ISREG(st.st_mode)) return DI_ARGUMENT;
  docsafe_index *h=calloc(1,sizeof(*h)); if(!h) return DI_SQL;
  atomic_init(&h->cancelled,0); atomic_flag_clear(&h->busy);
  int rc=sqlite3_open_v2(path,&h->db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,0);
  unsigned char spec[67]; static const char hex[]="0123456789abcdef";
  spec[0]='x'; spec[1]='\''; spec[66]='\'';
  for(int i=0;i<32;i++) { spec[2+2*i]=hex[key[i]>>4]; spec[3+2*i]=hex[key[i]&15]; }
  if(rc==SQLITE_OK) rc=sqlite3_key(h->db,spec,sizeof(spec)); wipe(spec,sizeof(spec));
  int result=status(rc);
  if(!result) result=sql(h,"PRAGMA cipher_memory_security=ON; PRAGMA temp_store=MEMORY; PRAGMA synchronous=FULL; PRAGMA journal_mode=DELETE; PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF;");
  if(!result) result=scalar(h,"PRAGMA cipher_status","1");
  if(!result) result=scalar(h,"PRAGMA cipher_plaintext_header_size","0");
  if(!result) result=scalar(h,"PRAGMA cipher_use_hmac","1");
  if(!result) result=scalar(h,"PRAGMA temp_store","2");
  if(!result && create) result=sql(h,
    "CREATE TABLE meta(one INTEGER PRIMARY KEY CHECK(one=1), schema INTEGER NOT NULL, cookie BLOB NOT NULL, complete INTEGER NOT NULL, n0 INTEGER NOT NULL,n1 INTEGER NOT NULL,n2 INTEGER NOT NULL);"
    "INSERT INTO meta VALUES(1,1,X'',0,0,0,0);"
    "CREATE TABLE entity(kind INTEGER NOT NULL CHECK(kind BETWEEN 0 AND 2),id TEXT NOT NULL,created INTEGER NOT NULL,type TEXT NOT NULL,payload BLOB NOT NULL,PRIMARY KEY(kind,id)) WITHOUT ROWID;"
    "CREATE INDEX ordering ON entity(kind,created,id);"
    "CREATE TABLE field(kind INTEGER NOT NULL,id TEXT NOT NULL,ordinal INTEGER NOT NULL,norm TEXT NOT NULL,PRIMARY KEY(kind,id,ordinal),FOREIGN KEY(kind,id) REFERENCES entity ON DELETE CASCADE) WITHOUT ROWID;"
    "CREATE TABLE gram(token TEXT NOT NULL,kind INTEGER NOT NULL,id TEXT NOT NULL,ordinal INTEGER NOT NULL,PRIMARY KEY(token,kind,id,ordinal),FOREIGN KEY(kind,id,ordinal) REFERENCES field ON DELETE CASCADE) WITHOUT ROWID;"
    "CREATE TABLE edge(doc TEXT NOT NULL,kind INTEGER NOT NULL CHECK(kind IN (1,2)),target TEXT NOT NULL,PRIMARY KEY(doc,kind,target)) WITHOUT ROWID;"
    "CREATE INDEX edge_target ON edge(kind,target,doc);");
  if(!result) result=scalar(h,"SELECT schema FROM meta WHERE one=1","1");
  if(result) { if(sqlite3_close(h->db)!=SQLITE_OK) { *out=h; return DI_BUSY; } wipe(h,sizeof(*h)); free(h); return result; }
  *out=h; return DI_OK;
}
static int begin_work(docsafe_index *h,const unsigned char *cookie,size_t n,int preserve) {
  if(!cookie || !n || n>1024) return DI_ARGUMENT;
  int rc=enter(h); if(rc) return rc;
  if(h->building) return leave(h,DI_BUSY);
  atomic_store(&h->cancelled,0); h->admitted=0;
  rc=sql(h,"BEGIN IMMEDIATE");
  if(!rc && !preserve) rc=sql(h,"DELETE FROM edge; DELETE FROM entity;");
  if(!rc) rc=sql(h,"UPDATE meta SET complete=0,n0=0,n1=0,n2=0 WHERE one=1;");
  sqlite3_stmt *s=0;
  if(!rc) rc=prepare(h,"UPDATE meta SET cookie=? WHERE one=1",&s);
  if(!rc) { sqlite3_bind_blob(s,1,cookie,(int)n,SQLITE_TRANSIENT); rc=status(sqlite3_step(s)); }
  sqlite3_finalize(s);
  if(!rc) rc=sql(h,"COMMIT");
  if(rc) sql(h,"ROLLBACK"); else { h->building=1; h->batch_count=0; h->updating=preserve; }
  return leave(h,rc);
}
int docsafe_index_begin(docsafe_index *h,const unsigned char *cookie,size_t n) { return begin_work(h,cookie,n,0); }
int docsafe_index_begin_update(docsafe_index *h,const unsigned char *old_cookie,size_t old_n,const unsigned char *next,size_t n) {
  int rc=docsafe_index_admit(h,old_cookie,old_n); return rc?rc:begin_work(h,next,n,1);
}
static int remove_record(docsafe_index *h,int kind,const char *id) {
  sqlite3_stmt *s=0; int rc=prepare(h,"DELETE FROM entity WHERE kind=? AND id=?",&s);
  if(!rc) { sqlite3_bind_int(s,1,kind);bind_text(s,2,id);rc=status(sqlite3_step(s)); }
  sqlite3_finalize(s);s=0;
  if(!rc && kind==0) {
    rc=prepare(h,"DELETE FROM edge WHERE doc=?",&s);
    if(!rc) { bind_text(s,1,id);rc=status(sqlite3_step(s)); }
    sqlite3_finalize(s);
  }
  return rc;
}
static int fail_batch(docsafe_index *h,int rc) {
  if(h->transaction) sql(h,"ROLLBACK");
  h->transaction=0; h->building=0; h->admitted=0; return rc;
}
int docsafe_index_remove(docsafe_index *h,int kind,const char *id) {
  if(kind<0 || kind>2 || !text_bound(id,128,0)) return DI_ARGUMENT;
  int rc=enter(h);if(rc) return rc;
  if(!h->building || !h->updating || h->batch_count>=128) return leave(h,DI_INCOMPLETE);
  if(atomic_load(&h->cancelled)) return leave(h,fail_batch(h,DI_INTERRUPTED));
  if(!h->transaction) { rc=sql(h,"BEGIN IMMEDIATE");if(rc) return leave(h,rc);h->transaction=1; }
  rc=remove_record(h,kind,id);
  if(rc) rc=fail_batch(h,rc);else h->batch_count++;
  return leave(h,rc);
}
int docsafe_index_put(docsafe_index *h,const di_record *r) {
  if(!r || r->kind<0 || r->kind>2 || !text_bound(r->id,128,0) || !text_bound(r->type,128,1) ||
      r->created_us<0 || r->created_us>9007199254740991LL || !r->payload || !r->payload_bytes || r->payload_bytes>DI_MAX_PAYLOAD ||
      r->field_count>32 || (r->field_count && !r->normalized_fields) || r->link_count>64 || (r->link_count && !r->links)) return DI_ARGUMENT;
  size_t at[DI_MAX_TEXT+1],count;
  for(size_t i=0;i<r->field_count;i++) if(!text_bound(r->normalized_fields[i],DI_MAX_TEXT,1) || !offsets(r->normalized_fields[i],at,&count)) return DI_ARGUMENT;
  for(size_t i=0;i<r->link_count;i++) if(r->kind!=0 || r->links[i].kind<1 || r->links[i].kind>2 || !text_bound(r->links[i].id,128,0)) return DI_ARGUMENT;
  int rc=enter(h); if(rc) return rc;
  if(!h->building || h->batch_count>=128 || atomic_load(&h->cancelled)) return leave(h,DI_INCOMPLETE);
  if(!h->transaction) { rc=sql(h,"BEGIN IMMEDIATE"); if(rc) return leave(h,rc); h->transaction=1; }
  sqlite3_stmt *s=0;
  if(h->updating) rc=remove_record(h,r->kind,r->id);
  if(!rc) rc=prepare(h,"INSERT INTO entity VALUES(?,?,?,?,?)",&s);
  if(!rc) { sqlite3_bind_int(s,1,r->kind); bind_text(s,2,r->id); sqlite3_bind_int64(s,3,r->created_us); bind_text(s,4,r->type); sqlite3_bind_blob(s,5,r->payload,(int)r->payload_bytes,SQLITE_TRANSIENT); rc=status(sqlite3_step(s)); }
  sqlite3_finalize(s); s=0;
  for(size_t i=0;i<r->field_count && !rc;i++) {
    rc=prepare(h,"INSERT INTO field VALUES(?,?,?,?)",&s);
    if(!rc) { sqlite3_bind_int(s,1,r->kind); bind_text(s,2,r->id); sqlite3_bind_int(s,3,(int)i); bind_text(s,4,r->normalized_fields[i]); rc=status(sqlite3_step(s)); }
    sqlite3_finalize(s); s=0;
    if(rc) break;
    offsets(r->normalized_fields[i],at,&count);
    rc=prepare(h,"INSERT OR IGNORE INTO gram VALUES(?,?,?,?)",&s);
    for(size_t j=0;j+3<=count && !rc;j++) {
      sqlite3_bind_text(s,1,r->normalized_fields[i]+at[j],(int)(at[j+3]-at[j]),SQLITE_TRANSIENT);
      sqlite3_bind_int(s,2,r->kind); bind_text(s,3,r->id); sqlite3_bind_int(s,4,(int)i);
      rc=status(sqlite3_step(s)); sqlite3_reset(s); sqlite3_clear_bindings(s);
      if(atomic_load(&h->cancelled)) rc=DI_INTERRUPTED;
    }
    sqlite3_finalize(s); s=0;
  }
  if(!rc && r->link_count) rc=prepare(h,"INSERT INTO edge VALUES(?,?,?)",&s);
  for(size_t i=0;i<r->link_count && !rc;i++) {
    bind_text(s,1,r->id); sqlite3_bind_int(s,2,r->links[i].kind); bind_text(s,3,r->links[i].id);
    rc=status(sqlite3_step(s)); sqlite3_reset(s); sqlite3_clear_bindings(s);
  }
  sqlite3_finalize(s);
  if(rc) rc=fail_batch(h,rc); else h->batch_count++;
  return leave(h,rc);
}
int docsafe_index_flush(docsafe_index *h) {
  int rc=enter(h); if(rc) return rc;
  if(!h->building) return leave(h,DI_INCOMPLETE);
  if(atomic_load(&h->cancelled)) return leave(h,fail_batch(h,DI_INTERRUPTED));
  rc=h->transaction?sql(h,"COMMIT"):DI_OK;
  if(rc) rc=fail_batch(h,rc); else { h->transaction=0; h->batch_count=0; }
  return leave(h,rc);
}
int docsafe_index_finish(docsafe_index *h,const int64_t expected[3]) {
  if(!expected || expected[0]<0 || expected[1]<0 || expected[2]<0) return DI_ARGUMENT;
  int rc=docsafe_index_flush(h); if(rc) return rc;
  rc=enter(h); if(rc) return rc;
  sqlite3_stmt *s=0;
  rc=prepare(h,"SELECT (SELECT count(*) FROM entity WHERE kind=0),(SELECT count(*) FROM entity WHERE kind=1),(SELECT count(*) FROM entity WHERE kind=2)",&s);
  if(!rc) {
    if(sqlite3_step(s)!=SQLITE_ROW) rc=DI_SQL;
    else for(int i=0;i<3;i++) if(sqlite3_column_int64(s,i)!=expected[i]) rc=DI_MISMATCH;
  }
  sqlite3_finalize(s); s=0;
  if(!rc) rc=prepare(h,"SELECT 1 FROM edge e WHERE NOT EXISTS(SELECT 1 FROM entity d WHERE d.kind=0 AND d.id=e.doc) OR NOT EXISTS(SELECT 1 FROM entity t WHERE t.kind=e.kind AND t.id=e.target) LIMIT 1",&s);
  if(!rc && sqlite3_step(s)!=SQLITE_DONE) rc=DI_MISMATCH;
  sqlite3_finalize(s); s=0;
  if(!rc) rc=prepare(h,"UPDATE meta SET complete=1,n0=?,n1=?,n2=? WHERE one=1",&s);
  if(!rc) { for(int i=0;i<3;i++) sqlite3_bind_int64(s,i+1,expected[i]); rc=status(sqlite3_step(s)); }
  sqlite3_finalize(s);
  if(!rc) { h->building=0; h->admitted=1; }
  return leave(h,rc);
}
int docsafe_index_admit(docsafe_index *h,const unsigned char *cookie,size_t n) {
  if(!cookie || !n || n>1024) return DI_ARGUMENT;
  int rc=enter(h); if(rc) return rc;
  h->admitted=0;
  if(h->building) return leave(h,DI_INCOMPLETE);
  sqlite3_stmt *s=0;
  rc=prepare(h,"SELECT cookie,complete,n0,n1,n2,(SELECT count(*) FROM entity WHERE kind=0),(SELECT count(*) FROM entity WHERE kind=1),(SELECT count(*) FROM entity WHERE kind=2) FROM meta WHERE one=1",&s);
  if(!rc) {
    if(sqlite3_step(s)!=SQLITE_ROW || sqlite3_column_int(s,1)!=1 || sqlite3_column_bytes(s,0)!=(int)n || memcmp(sqlite3_column_blob(s,0),cookie,n)) rc=DI_MISMATCH;
    else for(int i=0;i<3;i++) if(sqlite3_column_int64(s,2+i)!=sqlite3_column_int64(s,5+i)) rc=DI_MISMATCH;
  }
  sqlite3_finalize(s); if(!rc) h->admitted=1;
  return leave(h,rc);
}
/* Select the rarest query trigram. Short text deliberately scans bounded
 * metadata fields; its actual latency is measured separately, never called an
 * indexed trigram lookup. All matching is exact literal UTF-8 substring. */
static int rare_gram(docsafe_index *h,const char *text,char out[13],int *has) {
  size_t at[DI_MAX_TEXT+1],count;
  *has=0; if(!offsets(text,at,&count)) return DI_ARGUMENT;
  if(count<3) return DI_OK;
  sqlite3_stmt *s=0; int rc=prepare(h,"SELECT count(*) FROM gram WHERE token=?",&s); int64_t best=INT64_MAX;
  for(size_t i=0;i+3<=count && !rc;i++) {
    size_t n=at[i+3]-at[i]; sqlite3_bind_text(s,1,text+at[i],(int)n,SQLITE_TRANSIENT);
    int step=sqlite3_step(s);
    if(step!=SQLITE_ROW) { rc=step==SQLITE_DONE?DI_SQL:status(step); break; }
    int64_t found=sqlite3_column_int64(s,0);
    if(found<best) { memcpy(out,text+at[i],n);out[n]=0;best=found;*has=1; }
    sqlite3_reset(s); sqlite3_clear_bindings(s); if(!found) break;
  }
  sqlite3_finalize(s); return rc;
}
static int query_sql(const di_query *q,char *out,size_t capacity) {
  const char *cte=*q->normalized_text?
    "WITH matched AS (SELECT DISTINCT f.kind,f.id FROM gram g JOIN field f ON f.kind=g.kind AND f.id=g.id AND f.ordinal=g.ordinal WHERE g.token=?2 AND instr(f.norm,?1)>0 UNION SELECT kind,id FROM field WHERE ?2 IS NULL AND instr(norm,?1)>0),"
    "hits AS (SELECT kind,id FROM matched UNION SELECT 0,e.doc FROM edge e JOIN matched m ON m.kind=e.kind AND m.id=e.target) ":"";
  const char *from=*q->normalized_text?"FROM hits m CROSS JOIN entity r ":
    (q->kind==0 && q->person_id)?"FROM edge e JOIN entity r ON r.kind=0 AND r.id=e.doc AND e.kind=1 AND e.target=?4 ":
    (q->kind==0 && q->trip_id)?"FROM edge e JOIN entity r ON r.kind=0 AND r.id=e.doc AND e.kind=2 AND e.target=?5 ":"FROM entity r ";
  const char *cursor=!q->has_cursor?"1":q->newest?"(r.created,r.id)<(?10,?11)":"(r.created,r.id)>(?10,?11)";
  /* Only fixed program fragments enter SQL; all query/identity values are bound.
   * Do not wrap cursor/type predicates in OR: keep chronological seeks sargable. */
  int n=snprintf(out,capacity,
    "%s SELECT r.id,r.created,r.payload %s WHERE r.kind=?3 %s "
    "AND (?4 IS NULL OR EXISTS(SELECT 1 FROM edge e WHERE e.doc=r.id AND e.kind=1 AND e.target=?4)) "
    "AND (?5 IS NULL OR EXISTS(SELECT 1 FROM edge e WHERE e.doc=r.id AND e.kind=2 AND e.target=?5)) "
    "AND %s AND (?7<0 OR r.created>=?7) AND (?8<0 OR r.created<?8) "
    "AND %s ORDER BY r.created %s,r.id %s LIMIT ?12",
    cte,from,*q->normalized_text?"AND r.kind=m.kind AND r.id=m.id":"",q->type?"r.type=?6":"1",cursor,q->newest?"DESC":"ASC",q->newest?"DESC":"ASC");
  return n<0 || (size_t)n>=capacity?DI_ARGUMENT:DI_OK;
}
static void bind_query(sqlite3_stmt *s,const di_query *q,const char *gram,int has_gram) {
  bind_text(s,1,q->normalized_text);bind_text(s,2,has_gram?gram:0);sqlite3_bind_int(s,3,q->kind);
  bind_text(s,4,q->person_id);bind_text(s,5,q->trip_id);bind_text(s,6,q->type);
  sqlite3_bind_int64(s,7,q->from_us);sqlite3_bind_int64(s,8,q->to_us);sqlite3_bind_int(s,9,q->has_cursor);
  sqlite3_bind_int64(s,10,q->cursor_us);bind_text(s,11,q->has_cursor?q->cursor_id:"");sqlite3_bind_int(s,12,q->limit+1);
}
int docsafe_index_query(docsafe_index *h,const di_query *q,di_row row,void *context,int *more) {
  if(!q || !row || !more || q->kind<0 || q->kind>2 || q->limit<1 || q->limit>200 || q->deadline_ms<1 || q->deadline_ms>2000 ||
    !text_bound(q->normalized_text,1024,1) || (q->has_cursor && (!text_bound(q->cursor_id,128,0) || q->cursor_us<0)) ||
    (q->person_id && !text_bound(q->person_id,128,0)) || (q->trip_id && !text_bound(q->trip_id,128,0)) || (q->type && !text_bound(q->type,128,0)) ||
    q->from_us< -1 || q->to_us< -1 || (q->from_us>=0 && q->to_us>=0 && q->from_us>q->to_us)) return DI_ARGUMENT;
  int rc=enter(h); if(rc) return rc;
  *more=0; if(!h->admitted || h->building) return leave(h,DI_INCOMPLETE);
  if(atomic_load(&h->cancelled)) return leave(h,DI_INTERRUPTED);
  int64_t start=now_ns(); if(start<0) return leave(h,DI_INTERRUPTED);
  h->deadline_ns=start+(int64_t)q->deadline_ms*1000000LL;
  sqlite3_progress_handler(h->db,1000,progress,h);
  char gram[13]={0};int has_gram=0;
  rc=rare_gram(h,q->normalized_text,gram,&has_gram);
  char statement[3072];
  if(!rc) rc=query_sql(q,statement,sizeof(statement));
  sqlite3_stmt *s=0;
  if(!rc) rc=prepare(h,statement,&s);
  if(!rc) {
    bind_query(s,q,gram,has_gram);
    int count=0,step; size_t bytes=0;
    while((step=sqlite3_step(s))==SQLITE_ROW) {
      int n=sqlite3_column_bytes(s,2);
      if(n<1 || n>DI_MAX_PAYLOAD) { rc=DI_MISMATCH;break; }
      if(count==q->limit || bytes+(size_t)n+256>DI_MAX_REPLY) { *more=1;break; }
      if(progress(h)) { rc=DI_INTERRUPTED;break; }
      if(row(context,(const char*)sqlite3_column_text(s,0),sqlite3_column_int64(s,1),sqlite3_column_blob(s,2),(size_t)n)) { rc=DI_INTERRUPTED;break; }
      count++;bytes+=(size_t)n+256;
    }
    if(step!=SQLITE_ROW && step!=SQLITE_DONE && !rc) rc=status(step);
  }
  int end=sqlite3_finalize(s); if(!rc) rc=status(end);
  if(!rc && progress(h)) rc=DI_INTERRUPTED;
  if(rc) *more=0;
  sqlite3_progress_handler(h->db,0,0,0);h->deadline_ns=0;wipe(gram,sizeof(gram));
  return leave(h,rc);
}
void docsafe_index_interrupt(docsafe_index *h) {
  if(h) { atomic_store(&h->cancelled,1);sqlite3_interrupt(h->db); }
}
int docsafe_index_close(docsafe_index **ref) {
  if(!ref || !*ref) return DI_OK;
  docsafe_index *h=*ref; int rc=enter(h);if(rc) return rc;
  if(h->transaction) { rc=sql(h,"ROLLBACK");if(rc) return leave(h,rc);h->transaction=0; }
  int close=sqlite3_close(h->db);
  if(close!=SQLITE_OK) return leave(h,status(close));
  wipe(h,sizeof(*h));free(h);*ref=0;return DI_OK;
}

#ifdef DI_TESTING
int docsafe_index_test_plan(docsafe_index *h,const di_query *q,int (*emit)(void *,const char *),void *context) {
  if(!q || !emit) return DI_ARGUMENT;
  int rc=enter(h);if(rc) return rc;
  char body[3072],statement[3100],gram[13]={0};int has=0;
  rc=rare_gram(h,q->normalized_text,gram,&has);
  if(!rc) rc=query_sql(q,body,sizeof(body));
  if(!rc) snprintf(statement,sizeof(statement),"EXPLAIN QUERY PLAN %s",body);
  sqlite3_stmt *s=0;
  if(!rc) rc=prepare(h,statement,&s);
  if(!rc) {
    bind_query(s,q,gram,has);int step;
    while((step=sqlite3_step(s))==SQLITE_ROW) {
      const char *text=(const char*)sqlite3_column_text(s,3);
      if(!text || emit(context,text)) { rc=DI_INTERRUPTED;break; }
    }
    if(!rc && step!=SQLITE_DONE) rc=status(step);
  }
  sqlite3_finalize(s);return leave(h,rc);
}
int docsafe_index_test_no_growth(docsafe_index *h) {
  int rc=enter(h);if(rc) return rc;
  sqlite3_stmt *s=0;int pages=0;
  rc=prepare(h,"PRAGMA page_count",&s);
  if(!rc && sqlite3_step(s)==SQLITE_ROW) pages=sqlite3_column_int(s,0);else rc=DI_SQL;
  sqlite3_finalize(s);
  if(!rc) { char setting[80];snprintf(setting,sizeof(setting),"PRAGMA max_page_count=%d",pages);rc=sql(h,setting); }
  return leave(h,rc);
}
#endif
