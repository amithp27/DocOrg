/* Bounded worker-only JNI transport. No R0, arbitrary native pointers, proof
 * entry points or Java secret Strings. The Android owner supplies private paths. */
#include <jni.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "docsafe_index.h"
#define JNI_NAME(x) Java_dev_docorg_docorg_index_NativeIndex_##x
#define MAX_PACKET 524288
static pthread_mutex_t gate=PTHREAD_MUTEX_INITIALIZER;
static docsafe_index *engine;
static unsigned readers;
static int opening,closing;
static void clear(void *p,size_t n) { volatile unsigned char *b=p;while(n--) *b++=0; }
static docsafe_index *acquire(void) {
  pthread_mutex_lock(&gate);docsafe_index *h=(!opening && !closing)?engine:0;
  if(h) readers++;pthread_mutex_unlock(&gate);return h;
}
static void release(void) { pthread_mutex_lock(&gate);if(readers)readers--;pthread_mutex_unlock(&gate); }
static unsigned char *owned(JNIEnv *env,jbyteArray array,size_t max,size_t *n) {
  if(!array) return 0;
  jsize length=(*env)->GetArrayLength(env,array);
  if(length<0 || (size_t)length>max) return 0;
  unsigned char *p=calloc((size_t)length+1,1);if(!p)return 0;
  (*env)->GetByteArrayRegion(env,array,0,length,(jbyte*)p);
  if((*env)->ExceptionCheck(env)) { clear(p,(size_t)length+1);free(p);return 0; }
  *n=(size_t)length;return p;
}
static void freed(unsigned char *p,size_t n) { if(p){clear(p,n+1);free(p);} }
JNIEXPORT jint JNICALL JNI_NAME(open)(JNIEnv *env,jclass cls,jstring path,jbyteArray key,jboolean create) {
  (void)cls;
  if(!key)return DI_ARGUMENT;
  jsize n=(*env)->GetArrayLength(env,key);
  unsigned char raw[32]={0};
  if(n!=32) {
    if(n>=0 && n<=4096) { void *v=(*env)->GetPrimitiveArrayCritical(env,key,0);if(v){clear(v,(size_t)n);(*env)->ReleasePrimitiveArrayCritical(env,key,v,0);} }
    return DI_ARGUMENT;
  }
  void *v=(*env)->GetPrimitiveArrayCritical(env,key,0);if(!v)return DI_SQL;
  memcpy(raw,v,32);clear(v,32);(*env)->ReleasePrimitiveArrayCritical(env,key,v,0);
  if(!path){clear(raw,32);return DI_ARGUMENT;}
  /* No JNI calls or IO while the critical primitive view was held. */
  pthread_mutex_lock(&gate);
  if(engine || opening || closing) { pthread_mutex_unlock(&gate);clear(raw,32);return DI_BUSY; }
  opening=1;pthread_mutex_unlock(&gate);
  const char *name=(*env)->GetStringUTFChars(env,path,0);
  docsafe_index *created=0;int rc=name?docsafe_index_open(name,raw,32,create==JNI_TRUE,&created):DI_SQL;
  clear(raw,32);if(name)(*env)->ReleaseStringUTFChars(env,path,name);
  pthread_mutex_lock(&gate);engine=created;opening=0;if(closing && !rc)rc=DI_INTERRUPTED;pthread_mutex_unlock(&gate);
  return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(close)(JNIEnv *env,jclass cls) {
  (void)env;(void)cls;pthread_mutex_lock(&gate);closing=1;
  if(opening || readers) { pthread_mutex_unlock(&gate);return DI_BUSY; }
  int rc=docsafe_index_close(&engine);if(!rc)closing=0;pthread_mutex_unlock(&gate);return rc;
}
JNIEXPORT void JNICALL JNI_NAME(interrupt)(JNIEnv *env,jclass cls) {
  (void)env;(void)cls;pthread_mutex_lock(&gate);
  if(engine)docsafe_index_interrupt(engine);pthread_mutex_unlock(&gate);
}
JNIEXPORT jint JNICALL JNI_NAME(begin)(JNIEnv *env,jclass cls,jbyteArray cookie,jbyteArray old) {
  (void)cls;size_t n=0,m=0;unsigned char *a=owned(env,cookie,1024,&n),*b=old?owned(env,old,1024,&m):0;
  if(!a || (old && !b)){freed(a,n);freed(b,m);return DI_ARGUMENT;}
  docsafe_index *h=acquire();int rc=h?(old?docsafe_index_begin_update(h,b,m,a,n):docsafe_index_begin(h,a,n)):DI_INCOMPLETE;
  if(h)release();freed(a,n);freed(b,m);return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(admit)(JNIEnv *env,jclass cls,jbyteArray cookie) {
  (void)cls;size_t n=0;unsigned char *a=owned(env,cookie,1024,&n);if(!a)return DI_ARGUMENT;
  docsafe_index *h=acquire();int rc=h?docsafe_index_admit(h,a,n):DI_INCOMPLETE;if(h)release();freed(a,n);return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(flush)(JNIEnv *env,jclass cls) {
  (void)env;(void)cls;docsafe_index *h=acquire();int rc=h?docsafe_index_flush(h):DI_INCOMPLETE;if(h)release();return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(finish)(JNIEnv *env,jclass cls,jlongArray counts) {
  (void)cls;if(!counts || (*env)->GetArrayLength(env,counts)!=3)return DI_ARGUMENT;
  jlong got[3];int64_t expected[3];(*env)->GetLongArrayRegion(env,counts,0,3,got);
  if((*env)->ExceptionCheck(env))return DI_ARGUMENT;
  for(int i=0;i<3;i++)expected[i]=got[i];
  docsafe_index *h=acquire();int rc=h?docsafe_index_finish(h,expected):DI_INCOMPLETE;if(h)release();return rc;
}
struct input { const unsigned char *p;size_t n,at;int ok; };
static const unsigned char *take(struct input *r,size_t n) {
  if(!r->ok || n>r->n-r->at){r->ok=0;return 0;}const unsigned char *p=r->p+r->at;r->at+=n;return p;
}
static uint32_t number(struct input *r,unsigned bytes) {
  const unsigned char *p=take(r,bytes);uint32_t v=0;if(p)for(unsigned i=0;i<bytes;i++)v|=(uint32_t)p[i]<<(8*i);return v;
}
static int64_t signed64(struct input *r) {
  const unsigned char *p=take(r,8);uint64_t v=0;if(p)for(unsigned i=0;i<8;i++)v|=(uint64_t)p[i]<<(8*i);return (int64_t)v;
}
/* Scalar UTF-8 only: no NUL, overlong sequences, surrogates or > U+10FFFF.
 * Applies to every text field, not just searchable text validated by the engine. */
static int scalar_utf8(const unsigned char *p,size_t n) {
  size_t i=0;
  while(i<n) {
    unsigned a=p[i++];
    if(a<0x80) { if(!a)return 0;continue; }
    unsigned count;uint32_t v,min;
    if(a>=0xc2 && a<=0xdf){count=1;v=a&31;min=0x80;}
    else if(a>=0xe0 && a<=0xef){count=2;v=a&15;min=0x800;}
    else if(a>=0xf0 && a<=0xf4){count=3;v=a&7;min=0x10000;}
    else return 0;
    if(count>n-i)return 0;
    while(count--){unsigned b=p[i++];if((b&0xc0)!=0x80)return 0;v=(v<<6)|(b&63);}
    if(v<min || v>0x10ffff || (v>=0xd800 && v<=0xdfff))return 0;
  }
  return 1;
}
static char *string(struct input *r,size_t max) {
  size_t n=number(r,2);if(n>max){r->ok=0;return 0;}const unsigned char *p=take(r,n);
  if(!p || !scalar_utf8(p,n)){r->ok=0;return 0;}char *v=calloc(n+1,1);if(!v){r->ok=0;return 0;}memcpy(v,p,n);return v;
}
static void free_string(const char *s) { if(s){size_t n=strlen(s);clear((void*)s,n);free((void*)s);} }
static int header(struct input *r,int op) {
  const unsigned char *p=take(r,8);
  return p && !memcmp(p,"DSIX",4) && p[4]==1 && p[5]==op && !p[6] && !p[7];
}
static int put_record(docsafe_index *h,struct input *r) {
  di_record item={0};const char *fields[32]={0};di_link links[64]={{0}};
  item.kind=(int)number(r,1);item.id=string(r,128);item.created_us=signed64(r);item.type=string(r,128);
  item.payload_bytes=number(r,4);
  if(item.payload_bytes>12288)r->ok=0;
  item.payload=take(r,item.payload_bytes);item.field_count=number(r,2);
  if(item.field_count>32)r->ok=0;
  for(size_t i=0;i<item.field_count && r->ok;i++)fields[i]=string(r,4096);
  item.normalized_fields=fields;item.link_count=number(r,2);if(item.link_count>64)r->ok=0;
  for(size_t i=0;i<item.link_count && r->ok;i++){links[i].kind=(int)number(r,1);links[i].id=string(r,128);}
  item.links=links;int rc=r->ok?docsafe_index_put(h,&item):DI_ARGUMENT;
  free_string(item.id);free_string(item.type);
  for(size_t i=0;i<32;i++)free_string(fields[i]);for(size_t i=0;i<64;i++)free_string(links[i].id);
  return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(putBatch)(JNIEnv *env,jclass cls,jbyteArray packet) {
  (void)cls;size_t n=0;unsigned char *p=owned(env,packet,MAX_PACKET,&n);if(!p)return DI_ARGUMENT;
  struct input r={p,n,0,1};int rc=header(&r,1)?DI_OK:DI_ARGUMENT;uint32_t count=number(&r,4);
  if(!r.ok || count>128)rc=DI_ARGUMENT;
  docsafe_index *h=acquire();if(!h)rc=DI_INCOMPLETE;
  for(uint32_t i=0;i<count && !rc;i++)rc=put_record(h,&r);
  if(!rc && (!r.ok || r.at!=n))rc=DI_ARGUMENT;
  if(h) { if(rc)docsafe_index_interrupt(h);release(); }
  freed(p,n);return rc;
}
JNIEXPORT jint JNICALL JNI_NAME(remove)(JNIEnv *env,jclass cls,jint kind,jbyteArray id) {
  (void)cls;size_t n=0;unsigned char *p=owned(env,id,128,&n);
  if(!p || !n || !scalar_utf8(p,n)){freed(p,n);return DI_ARGUMENT;}
  docsafe_index *h=acquire();int rc=h?docsafe_index_remove(h,kind,(const char*)p):DI_INCOMPLETE;if(h)release();freed(p,n);return rc;
}
struct output { unsigned char *p;size_t n,at;unsigned count; };
static int emit(struct output *w,const void *p,size_t n) {
  if(n>w->n-w->at)return 0;memcpy(w->p+w->at,p,n);w->at+=n;return 1;
}
static int integer(struct output *w,uint64_t v,unsigned bytes) {
  unsigned char b[8];for(unsigned i=0;i<bytes;i++)b[i]=(unsigned char)(v>>(8*i));return emit(w,b,bytes);
}
static int output_row(void *ctx,const char *id,int64_t created,const unsigned char *p,size_t n) {
  struct output *w=ctx;size_t m=strlen(id);if(m>128)return 1;
  if(!integer(w,m,2) || !emit(w,id,m) || !integer(w,(uint64_t)created,8) || !integer(w,n,4) || !emit(w,p,n))return 1;
  w->count++;return 0;
}
JNIEXPORT jbyteArray JNICALL JNI_NAME(query)(JNIEnv *env,jclass cls,jbyteArray packet) {
  (void)cls;size_t n=0;unsigned char *p=owned(env,packet,4096,&n);
  struct input r={p,n,0,p!=0};di_query q={0};int rc=header(&r,2)?DI_OK:DI_ARGUMENT;
  q.kind=(int)number(&r,1);q.newest=(int)number(&r,1);q.has_cursor=(int)number(&r,1);int reserved=(int)number(&r,1);
  q.limit=(int)number(&r,2);q.deadline_ms=(int)number(&r,2);
  q.from_us=signed64(&r);q.to_us=signed64(&r);q.cursor_us=signed64(&r);
  char *text=string(&r,1024),*person=string(&r,128),*trip=string(&r,128),*type=string(&r,128),*cursor=string(&r,128);
  q.normalized_text=text;q.person_id=person && *person?person:0;q.trip_id=trip && *trip?trip:0;q.type=type && *type?type:0;q.cursor_id=cursor;
  if(!r.ok || r.at!=n || q.newest>1 || q.has_cursor>1 || reserved)rc=DI_ARGUMENT;
  struct output w={calloc(MAX_PACKET,1),MAX_PACKET,12,0};int more=0;
  if(!w.p)rc=DI_SQL;
  docsafe_index *h=acquire();if(!h)rc=DI_INCOMPLETE;
  if(!rc)rc=docsafe_index_query(h,&q,output_row,&w,&more);
  if(h)release();
  jbyteArray result=0;
  if(w.p) {
    if(rc){w.at=12;w.count=0;more=0;}
    memcpy(w.p,"DSIR",4);w.p[4]=1;w.p[5]=2;w.p[6]=(unsigned char)rc;w.p[7]=(unsigned char)more;
    for(int i=0;i<4;i++)w.p[8+i]=(unsigned char)(w.count>>(i*8));
    result=(*env)->NewByteArray(env,(jsize)w.at);
    if(result)(*env)->SetByteArrayRegion(env,result,0,(jsize)w.at,(jbyte*)w.p);
    clear(w.p,MAX_PACKET);free(w.p);
  }
  free_string(text);free_string(person);free_string(trip);free_string(type);free_string(cursor);freed(p,n);return result;
}
