/* Public generated metadata only; NOT application/P24/P25 file acceptance. */
#include "docsafe_index.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/stat.h>
#include <unistd.h>

static void check(int ok,const char *name) { if(!ok) { fprintf(stderr,"FAIL_INDEX_ENGINE %s\n",name);exit(1); } }
static double millis(void) { struct timespec t;check(!clock_gettime(CLOCK_MONOTONIC,&t),"clock");return t.tv_sec*1000.0+t.tv_nsec/1000000.0; }
static int64_t stamp(int i) { return 1600000000000000LL+(int64_t)(i%1827)*86400000000LL; }
static void identity(int i,char id[32]) { snprintf(id,32,"d%08d",i); }
static void put_doc(docsafe_index *h,int i,const char *replacement) {
  char id[32],name[96];identity(i,id);snprintf(name,sizeof(name),"generated policy %08d",i);
  const char *fields[]={replacement?replacement:name,i==42?"literal % _ \\ മലയാളം हिन्दी":"insurance"};
  const unsigned char payload[]="generated-index-metadata-only";
  di_link links[]={{1,"self"},{2,"trip"}};
  di_record r={0,id,"insurance",stamp(i),payload,sizeof(payload)-1,fields,2,links,(size_t)(i%3==0?2:1)};
  check(docsafe_index_put(h,&r)==DI_OK,"put-doc");
}
static void put_other(docsafe_index *h,int kind,const char *id,const char *name) {
  const char *fields[]={name};const unsigned char p[]="generated-other";
  di_record r={kind,id,"",0,p,sizeof(p)-1,fields,1,0,0};check(docsafe_index_put(h,&r)==DI_OK,"put-person-trip");
}
struct result { char ids[200][129];int64_t times[200];int count;docsafe_index **handle;int interrupt,delay; };
static int row(void *ctx,const char *id,int64_t time,const unsigned char *p,size_t n) {
  struct result *r=ctx;check(r->count<200 && strlen(id)<=128 && n>0 && p,"row-bounds");
  strcpy(r->ids[r->count],id);r->times[r->count++]=time;
  if(r->handle) check(docsafe_index_close(r->handle)==DI_BUSY && *r->handle,"busy-close-retains");
  if(r->interrupt) docsafe_index_interrupt(*r->handle);
  if(r->delay) { struct timespec wait={r->delay/1000,(r->delay%1000)*1000000};nanosleep(&wait,0); }
  return 0;
}
static di_query request(const char *text,int newest) {
  di_query q={0};q.kind=0;q.newest=newest;q.normalized_text=text;q.from_us=-1;q.to_us=-1;q.limit=37;q.deadline_ms=2000;return q;
}
struct expected { int i; };
static int compare(const void *a,const void *b) {
  int ia=((const struct expected*)a)->i,ib=((const struct expected*)b)->i;
  int64_t x=stamp(ia),y=stamp(ib);return x==y?(ia>ib)-(ia<ib):(x>y)-(x<y);
}
static void ordered(docsafe_index *h,int total,int newest) {
  struct expected *all=calloc((size_t)total,sizeof(*all));check(all!=0,"oracle-memory");
  for(int i=0;i<total;i++) all[i].i=i;qsort(all,(size_t)total,sizeof(*all),compare);
  di_query q=request("",newest);char cursor[129];int seen=0,more=1;
  while(more) {
    struct result r={0};check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK,"ordered-query");
    check(r.count>0,"continuation-progress");
    for(int j=0;j<r.count;j++) {
      char wanted[32];identity(all[newest?total-1-seen:seen].i,wanted);
      check(!strcmp(r.ids[j],wanted),"full-keyset-oracle");seen++;
    }
    strcpy(cursor,r.ids[r.count-1]);q.has_cursor=1;q.cursor_id=cursor;q.cursor_us=r.times[r.count-1];
  }
  check(seen==total,"complete-sequence-count");free(all);
}
static void literal(docsafe_index *h,const char *text,int expected) {
  di_query q=request(text,1);struct result r={0};int more=0;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK,"literal-query");
  check(r.count==expected && !more,"literal-count");
}
static int plan(void *ctx,const char *text) {
  char *out=ctx;size_t n=strlen(out),next=strlen(text);
  check(n+next+2<4096,"plan-bounds");memcpy(out+n,text,next);out[n+next]='\n';out[n+next+1]=0;return 0;
}
int main(int argc,char **argv) {
  check(argc==3,"args");int total=atoi(argv[2]);
  unsigned char key[32],cookie[160],next[160];memset(key,7,sizeof(key));memset(cookie,8,sizeof(cookie));memcpy(next,cookie,sizeof(next));next[0]++;
  docsafe_index *h=0;
  if(!strcmp(argv[2],"interrupt")) {
    check(docsafe_index_open(argv[1],key,32,1,&h)==DI_OK,"interrupted-create");
    check(docsafe_index_begin(h,cookie,sizeof(cookie))==DI_OK,"interrupted-begin");
    put_other(h,1,"self","generated interrupted fixture");
    check(docsafe_index_flush(h)==DI_OK,"interrupted-flush");
    _exit(79); /* intentional process death without connection cleanup */
  }
  if(!strcmp(argv[2],"verify-interrupted")) {
    check(docsafe_index_open(argv[1],key,32,0,&h)==DI_OK,"interrupted-reopen");
    check(docsafe_index_admit(h,cookie,sizeof(cookie))==DI_MISMATCH,"interrupted-never-admitted");
    check(docsafe_index_close(&h)==DI_OK,"interrupted-close");
    puts("PASS_INTERRUPTED_INDEX_REOPEN incomplete_cache_refused=1");return 0;
  }
  check(total==1000 || total==10000,"workload-bound");
  check(docsafe_index_open(argv[1],key,32,1,&h)==DI_OK,"encrypted-create");
  di_query q=request("",1);struct result r={0};int more=0;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_INCOMPLETE,"new-not-admitted");
  check(docsafe_index_begin(h,cookie,sizeof(cookie))==DI_OK,"begin");
  put_other(h,1,"self","anaya generated");put_other(h,2,"trip","kerala journey 2021");
  check(docsafe_index_flush(h)==DI_OK,"flush-people");
  double begin=millis();
  for(int i=0;i<total;i++) { put_doc(h,i,0);if(i%128==127) check(docsafe_index_flush(h)==DI_OK,"flush"); }
  int64_t counts[]={total,1,1};check(docsafe_index_finish(h,counts)==DI_OK,"finish-complete");
  double build=millis()-begin;
  ordered(h,total,0);ordered(h,total,1);
  literal(h,"% _ \\",1);literal(h,"മലയാളം",1);literal(h,"हिन्दी",1);literal(h,"not-present-at-all",0);literal(h,"policy 00000042",1);
  q=request("anaya",1);memset(&r,0,sizeof(r));check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && r.count==37 && more,"member-search-links");
  q=request("kerala",0);memset(&r,0,sizeof(r));check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && r.count==37,"trip-search-links");
  for(int j=0;j<r.count;j++) check(atoi(r.ids[j]+1)%3==0,"trip-only-linked");
  q=request("generated",0);q.from_us=stamp(15);q.to_us=stamp(16);memset(&r,0,sizeof(r));
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK,"date-query");for(int j=0;j<r.count;j++) check(r.times[j]==stamp(15),"date-boundary");
  literal(h,"%",1);literal(h,"% _",1);literal(h,"\\",1);literal(h,"00000001 insurance",0);
  q=request("",1);q.person_id="missing";memset(&r,0,sizeof(r));check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && !r.count,"person-filter-empty");
  q=request("",1);q.type="passport";memset(&r,0,sizeof(r));check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && !r.count,"type-filter-empty");
  q=request("",1);q.trip_id="trip";memset(&r,0,sizeof(r));check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && r.count==37,"trip-filter");
  q.limit=201;check(docsafe_index_query(h,&q,row,&r,&more)==DI_ARGUMENT,"invalid-limit");
  char description[4096]={0};q=request("",1);q.has_cursor=1;q.cursor_id="d00000300";q.cursor_us=stamp(300);
  check(docsafe_index_test_plan(h,&q,plan,description)==DI_OK,"late-plan");
  check(strstr(description,"ordering") && (strstr(description,"created<?") || strstr(description,"(created,id)<")),"cursor-range-seek-plan");
  memset(description,0,sizeof(description));q=request("policy 00000042",1);
  check(docsafe_index_test_plan(h,&q,plan,description)==DI_OK,"gram-plan");
  if(!strstr(description,"SEARCH g USING PRIMARY KEY (token=?") || !strstr(description,"SEARCH r USING PRIMARY KEY")) fprintf(stderr,"GENERATED_QUERY_PLAN\n%s\n",description);
  check(strstr(description,"SEARCH g USING PRIMARY KEY (token=?") && strstr(description,"SEARCH r USING PRIMARY KEY"),"gram-candidate-seek-plan");
  q=request("policy 00000042",1);q.deadline_ms=2000;memset(&r,0,sizeof(r));r.delay=2100;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_INTERRUPTED && r.count==1 && !more,"last-callback-deadline-no-success");
  q=request("",1);q.limit=1;q.deadline_ms=100;memset(&r,0,sizeof(r));r.delay=150;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_INTERRUPTED && r.count==1 && !more,"more-boundary-deadline-no-success");
  double times[40];
  for(int i=0;i<40;i++) { double t=millis();literal(h,"policy 00000042",1);times[i]=millis()-t; }
  q=request("generated",1);memset(&r,0,sizeof(r));r.handle=&h;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK,"close-during-query");
  q=request("generated",1);q.deadline_ms=1;memset(&r,0,sizeof(r));r.delay=4;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_INTERRUPTED,"deadline-no-success");
  q=request("",1);memset(&r,0,sizeof(r));r.handle=&h;r.interrupt=1;
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_INTERRUPTED,"control-interrupt-no-success");
  check(docsafe_index_close(&h)==DI_OK && !h,"joined-close");
  key[0]^=1;check(docsafe_index_open(argv[1],key,32,0,&h)!=DI_OK && !h,"wrong-key");key[0]^=1;
  char altered[2048];check(strlen(argv[1])+12<sizeof(altered),"altered-path-bound");
  snprintf(altered,sizeof(altered),"%s.altered",argv[1]);
  FILE *in=fopen(argv[1],"rb"),*out=fopen(altered,"wbx");check(in && out,"altered-copy-open");
  unsigned char block[65536];size_t got;
  while((got=fread(block,1,sizeof(block),in))>0) check(fwrite(block,1,got,out)==got,"altered-copy-write");
  check(!ferror(in) && !fclose(in) && !fclose(out),"altered-copy-close");
  out=fopen(altered,"r+b");check(out && !fseek(out,64,SEEK_SET),"altered-seek");int byte=fgetc(out);check(byte!=EOF && !fseek(out,64,SEEK_SET),"altered-read");
  check(fputc(byte^1,out)!=EOF && !fclose(out),"altered-byte");
  check(docsafe_index_open(altered,key,32,0,&h)!=DI_OK && !h,"tampered-schema-refused");
  begin=millis();check(docsafe_index_open(argv[1],key,32,0,&h)==DI_OK,"persistent-reopen");
  check(docsafe_index_admit(h,next,sizeof(next))==DI_MISMATCH,"wrong-head-cookie");
  check(docsafe_index_admit(h,cookie,sizeof(cookie))==DI_OK,"exact-source-admission");
  double cold=millis()-begin;
  for(int i=0;i<1000;i++) {
    memcpy(next,cookie,sizeof(next));next[0]=(unsigned char)i;next[1]=(unsigned char)(i>>8);next[2]=9;
    check(docsafe_index_begin_update(h,cookie,sizeof(cookie),next,sizeof(next))==DI_OK,"delta-source-match");
    put_doc(h,i%total,i%2?"changed generated reference":"restored generated reference");
    check(docsafe_index_finish(h,counts)==DI_OK,"delta-complete");memcpy(cookie,next,sizeof(cookie));
  }
  q=request("changed generated reference",1);memset(&r,0,sizeof(r));
  check(docsafe_index_query(h,&q,row,&r,&more)==DI_OK && r.count==37 && more,"delta-search-first-page");
  check(docsafe_index_begin_update(h,cookie,sizeof(cookie),next,sizeof(next))==DI_OK,"remove-begin");
  check(docsafe_index_remove(h,0,"d00000042")==DI_OK,"remove-doc");counts[0]--;
  check(docsafe_index_finish(h,counts)==DI_OK,"remove-complete");literal(h,"% _ \\",0);
  check(docsafe_index_begin_update(h,next,sizeof(next),cookie,sizeof(cookie))==DI_OK,"low-space-begin");
  check(docsafe_index_test_no_growth(h)==DI_OK,"test-page-budget");
  unsigned char large[12288];memset(large,'p',sizeof(large));int failed=0;
  for(int i=0;i<128 && !failed;i++) {
    char id[32];snprintf(id,sizeof(id),"large%08d",i);const char *fields[]={"large generated entry"};
    di_record item={0,id,"custom",0,large,sizeof(large),fields,1,0,0};failed=docsafe_index_put(h,&item);
  }
  check(failed!=DI_OK,"low-space-refuses");check(docsafe_index_admit(h,cookie,sizeof(cookie))!=DI_OK,"failed-cache-not-complete");
  check(docsafe_index_close(&h)==DI_OK,"low-space-close");
  struct stat st;check(!stat(argv[1],&st) && st.st_size<128*1024*1024,"disk-budget");
  printf("PASS_INDEX_ENGINE generated_metadata=%d mixed_updates=1000 build_ms=%.3f cold_open_ms=%.3f warm_first_ms=%.3f bytes=%lld\n",total,build,cold,times[0],(long long)st.st_size);
  return 0;
}
