#pragma once
// Known Junk Callers index: the indexed exact-number lookup the Call Firewall and Settings share. Plain C (no Foundation), so the same code is
// built into the call-service hook, the helper and Settings, and runs unchanged in the desktop tests and benchmark.
//
// File layout ("MYJ2", little-endian, the same bytes tools/feeds/feedlib.py writes): a 32-byte header {char magic[4]; u32 format=1; u64 dataVersion;
// u32 junkCount; u32 reportedCount; u32 reserved}, then junkCount u64 numbers sorted ascending, then reportedCount u64 numbers sorted ascending.
// A number is its E.164 digits read as an integer. The file is memory-mapped, so start-up costs one mmap (no parsing, no copy) and only the pages a
// lookup touches ever become resident.
//
// The shipped baseline and the current feed use the compact "MYC1" form instead (see below; the reader accepts both, and every listed number is blocked).
// The update download ("MYJD") carries the same numbers as varint deltas (about a third of the size); mybjci_expand turns it into the layout above.
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>

#define MYBJCI_HEADER 32
#define MYBJCI_NOTLISTED 0
#define MYBJCI_JUNK 1
#define MYBJCI_REPORTED 2

typedef struct { const uint8_t *base; size_t size; uint64_t version; uint32_t junk, reported; int mapped; int myc; } MYBJCIndex;   // myc: 1 when the bytes are a compact "MYC1" snapshot (count in `junk`, version 0: the update record keeps the version)

static inline uint32_t mybjci_u32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static inline uint64_t mybjci_u64(const uint8_t *p){uint64_t v;memcpy(&v,p,8);return v;}
static inline void mybjci_put32(uint8_t *p,uint32_t v){memcpy(p,&v,4);}
static inline void mybjci_put64(uint8_t *p,uint64_t v){memcpy(p,&v,8);}

// ---- "MYC1": the compact snapshot (one sorted set of numbers, block-indexed Rice coding; layout in tools/feeds/myc.py). Every listed number is blocked, there is no
// second tier. Header: "MYC1", u32 count, u32 block size (512), u32 payload length; then one 13-byte row per block {u64 first number, u32 payload offset, u8 k}.
#define MYC_HEADER 16
#define MYC_ROW 13
#define MYC_BLOCK 512
#define MYC_MAX 999999999999999ULL
static inline uint64_t mycl(const uint8_t *p,unsigned w){uint64_t v=0;for(unsigned i=0;i<w;i++)v|=(uint64_t)p[i]<<(8*i);return v;}
typedef struct { const uint8_t *next,*end;unsigned byte,remaining; } MYCBits;
static inline int myc_bits(MYCBits *r,unsigned width,uint64_t *v){
 *v=0;
 while(width--){if(!r->remaining){if(r->next==r->end)return 0;r->byte=*r->next++;r->remaining=8;}*v=(*v<<1)|((r->byte>>--r->remaining)&1);}
 return 1;
}
static inline int myc_advance(MYCBits *r,unsigned k,uint64_t *number){
 unsigned q=0;uint64_t bit,value;
 while(q<8){if(!myc_bits(r,1,&bit))return 0;if(bit)break;q++;}
 if(q<8){if(!myc_bits(r,k,&value))return 0;value+=((uint64_t)q<<k)+1;}
 else{
  unsigned zeros=0;
  do{if(!myc_bits(r,1,&bit))return 0;if(!bit&&++zeros>=50)return 0;}while(!bit);
  if(!myc_bits(r,zeros,&value))return 0;
  value|=1ULL<<zeros;if(((value-1)>>k)<8)return 0;
 }
 if(value>MYC_MAX-*number)return 0;
 *number+=value;return 1;
}
static inline MYCBits myc_block(const uint8_t *b,uint32_t blocks,uint32_t payloadSize,uint32_t i){
 const uint8_t *rows=b+MYC_HEADER,*payload=rows+(size_t)blocks*MYC_ROW;
 uint32_t start=(uint32_t)mycl(rows+(size_t)i*MYC_ROW+8,4),stop=i+1<blocks?(uint32_t)mycl(rows+(size_t)(i+1)*MYC_ROW+8,4):payloadSize;
 MYCBits r={payload+start,payload+stop,0,0};return r;
}
// Checks a snapshot's structure; `full` also decodes every number once (done when an update is staged, never on the call path).
static inline int myc_check(const uint8_t *b,size_t size,int full,uint32_t *countOut){
 if(!b||size<MYC_HEADER||memcmp(b,"MYC1",4)!=0||mycl(b+8,4)!=MYC_BLOCK)return 0;
 uint32_t count=(uint32_t)mycl(b+4,4);if(!count)return 0;
 uint32_t blocks=(count-1)/MYC_BLOCK+1;size_t rowsSize=(size_t)blocks*MYC_ROW;uint32_t payloadSize=(uint32_t)mycl(b+12,4);
 if(rowsSize>size-MYC_HEADER||payloadSize!=size-MYC_HEADER-rowsSize)return 0;
 const uint8_t *rows=b+MYC_HEADER;uint32_t prev=0;uint64_t prevFirst=0;
 for(uint32_t i=0;i<blocks;i++){
  const uint8_t *row=rows+(size_t)i*MYC_ROW;uint32_t off=(uint32_t)mycl(row+8,4);uint64_t first=mycl(row,8);
  if((i==0&&off!=0)||off<prev||off>payloadSize||row[12]>49||first==0||first>MYC_MAX||(i&&first<=prevFirst))return 0;
  prev=off;prevFirst=first;
 }
 if(full){
  uint64_t previous=0;
  for(uint32_t i=0;i<blocks;i++){
   const uint8_t *row=rows+(size_t)i*MYC_ROW;uint64_t number=mycl(row,8);
   if(number<=previous)return 0;
   MYCBits r=myc_block(b,blocks,payloadSize,i);uint32_t remaining=count-i*MYC_BLOCK,n=remaining<MYC_BLOCK?remaining:MYC_BLOCK;
   for(uint32_t j=1;j<n;j++)if(!myc_advance(&r,row[12],&number))return 0;
   if(r.next!=r.end||(r.byte&((1u<<r.remaining)-1)))return 0;
   previous=number;
  }
 }
 if(countOut){*countOut=count;}
 return 1;
}
static inline int myc_contains(const uint8_t *b,uint64_t n){
 uint32_t count=(uint32_t)mycl(b+4,4),blocks=(count-1)/MYC_BLOCK+1,payloadSize=(uint32_t)mycl(b+12,4);
 const uint8_t *rows=b+MYC_HEADER;uint32_t lo=0,hi=blocks;
 while(lo<hi){uint32_t mid=lo+(hi-lo)/2;if(mycl(rows+(size_t)mid*MYC_ROW,8)<=n)lo=mid+1;else hi=mid;}
 if(!lo)return 0;
 uint32_t i=lo-1;const uint8_t *row=rows+(size_t)i*MYC_ROW;uint64_t number=mycl(row,8);
 MYCBits r=myc_block(b,blocks,payloadSize,i);uint32_t remaining=count-i*MYC_BLOCK,c=remaining<MYC_BLOCK?remaining:MYC_BLOCK;
 for(uint32_t j=1;j<c&&number<n;j++)if(!myc_advance(&r,row[12],&number))return 0;
 return number==n;
}

// Validates the structure of an index held in memory (header, exact size, both lists strictly ascending). O(n); run once when an update is staged.
static inline int mybjci_validate(const uint8_t *b,size_t size,MYBJCIndex *out){
 if(b&&size>=MYC_HEADER&&memcmp(b,"MYC1",4)==0){uint32_t count=0;if(!myc_check(b,size,1,&count))return 0;if(out){out->base=b;out->size=size;out->version=0;out->junk=count;out->reported=0;out->mapped=0;out->myc=1;}return 1;}
 if(!b||size<MYBJCI_HEADER||memcmp(b,"MYJ2",4)!=0||mybjci_u32(b+4)!=1)return 0;
 uint32_t j=mybjci_u32(b+16),r=mybjci_u32(b+20);
 if(size!=(size_t)MYBJCI_HEADER+8*((size_t)j+(size_t)r))return 0;
 for(int tier=0;tier<2;tier++){
  size_t start=MYBJCI_HEADER+(tier?8*(size_t)j:0),count=tier?r:j;uint64_t prev=0;
  for(size_t i=0;i<count;i++){uint64_t v=mybjci_u64(b+start+8*i);if(v==0||(i&&v<=prev))return 0;prev=v;}
 }
 if(out){out->base=b;out->size=size;out->version=mybjci_u64(b+8);out->junk=j;out->reported=r;out->mapped=0;out->myc=0;}
 return 1;
}
// Maps a file read-only. Cheap structural checks only (header and exact size, first/last of each list in order): the full validation happened
// when the update was staged, and the file is never modified in place.
static inline int mybjci_open(const char *path,MYBJCIndex *out){
 int fd=open(path,O_RDONLY);if(fd<0)return 0;
 struct stat st;if(fstat(fd,&st)!=0||st.st_size<MYC_HEADER){close(fd);return 0;}
 void *map=mmap(NULL,(size_t)st.st_size,PROT_READ,MAP_PRIVATE,fd,0);close(fd);
 if(map==MAP_FAILED)return 0;
 const uint8_t *b=(const uint8_t *)map;size_t size=(size_t)st.st_size;
 if(size>=MYC_HEADER&&memcmp(b,"MYC1",4)==0){
  uint32_t count=0;if(!myc_check(b,size,0,&count)){munmap(map,size);return 0;}
  out->base=b;out->size=size;out->version=0;out->junk=count;out->reported=0;out->mapped=1;out->myc=1;return 1;
 }
 uint32_t j=0,r=0;int ok=size>=MYBJCI_HEADER&&memcmp(b,"MYJ2",4)==0&&mybjci_u32(b+4)==1;
 if(ok){j=mybjci_u32(b+16);r=mybjci_u32(b+20);ok=size==(size_t)MYBJCI_HEADER+8*((size_t)j+(size_t)r);}
 if(ok&&j>1)ok=mybjci_u64(b+MYBJCI_HEADER)<mybjci_u64(b+MYBJCI_HEADER+8*(size_t)(j-1));
 if(ok&&r>1)ok=mybjci_u64(b+MYBJCI_HEADER+8*(size_t)j)<mybjci_u64(b+MYBJCI_HEADER+8*((size_t)j+r-1));
 if(!ok){munmap(map,size);return 0;}
 out->base=b;out->size=size;out->version=mybjci_u64(b+8);out->junk=j;out->reported=r;out->mapped=1;out->myc=0;return 1;
}
static inline void mybjci_close(MYBJCIndex *ix){if(ix&&ix->mapped&&ix->base)munmap((void *)ix->base,ix->size);if(ix){ix->base=NULL;ix->size=0;ix->junk=ix->reported=0;}}
static inline int mybjci_search(const uint8_t *list,size_t count,uint64_t n){
 size_t lo=0,hi=count;
 while(lo<hi){size_t mid=lo+(hi-lo)/2;uint64_t v=mybjci_u64(list+8*mid);if(v<n)lo=mid+1;else hi=mid;}
 return lo<count&&mybjci_u64(list+8*lo)==n;
}
// 0 not listed, 1 known junk, 2 community-reported (only an older two-tier file carries that tier; the compact files keep it in a separate file).
static inline int mybjci_lookup(const MYBJCIndex *ix,uint64_t number){
 if(!ix||!ix->base||!number)return MYBJCI_NOTLISTED;
 if(ix->myc)return myc_contains(ix->base,number)?MYBJCI_JUNK:MYBJCI_NOTLISTED;
 if(mybjci_search(ix->base+MYBJCI_HEADER,ix->junk,number))return MYBJCI_JUNK;
 if(mybjci_search(ix->base+MYBJCI_HEADER+8*(size_t)ix->junk,ix->reported,number))return MYBJCI_REPORTED;
 return MYBJCI_NOTLISTED;
}
// Where the person's own private baseline lives (under the jailbreak root). It is provisioned or migrated on the phone and is never part of the public
// source, the shared feed or the shared package. An update only reads it: nothing in the update path writes, replaces or deletes it.
#define MYBJCI_PRIVATE_PATH "/usr/share/mybloxx-one/private/Baseline.idx"
#define MYBJCI_PRIVATE_COMMUNITY_PATH "/usr/share/mybloxx-one/private/Community.idx"   // the shipped Community Reports list; read only when that switch is on
// The live (signed shared) feed and the private baseline answer together. A number the live feed lists in any way (junk, or reported because a source
// retired or corrected it) keeps the live label, so a correction takes effect. A number the live feed does not list keeps the label of the private baseline,
// so the person's own list is never erased by an update. Personal allow rules are applied by the caller before this lookup is consulted.
static inline int mybjci_combine(int live,int priv){return live!=MYBJCI_NOTLISTED?live:priv;}
static inline int mybjci_lookup_both(const MYBJCIndex *live,const MYBJCIndex *priv,uint64_t number){return mybjci_combine(mybjci_lookup(live,number),mybjci_lookup(priv,number));}
// Digits of an E.164 key ("+14155550101" or "14155550101") as the integer the index stores; 0 when it is not 8-15 digits.
static inline uint64_t mybjci_number(const char *s){
 if(!s)return 0;
 if(*s=='+')s++;
 uint64_t v=0;size_t n=0;
 for(;*s;s++,n++){if(*s<'0'||*s>'9'||n>=15)return 0;v=v*10+(uint64_t)(*s-'0');}
 return (n>=8&&v)?v:0;
}
// Expands a "MYJD" transport buffer into a freshly malloc'd "MYJ2" index. Returns NULL on any malformed input (never reads past `size`).
static inline uint8_t *mybjci_expand(const uint8_t *d,size_t size,size_t *outSize){
 if(!d||size<MYBJCI_HEADER||memcmp(d,"MYJD",4)!=0||mybjci_u32(d+4)!=1)return NULL;
 uint32_t j=mybjci_u32(d+16),r=mybjci_u32(d+20);
 if((uint64_t)j+(uint64_t)r>200000000u)return NULL;
 size_t total=(size_t)MYBJCI_HEADER+8*((size_t)j+(size_t)r);
 uint8_t *out=(uint8_t *)malloc(total);if(!out)return NULL;
 memcpy(out,"MYJ2",4);mybjci_put32(out+4,1);memcpy(out+8,d+8,8);mybjci_put32(out+16,j);mybjci_put32(out+20,r);mybjci_put32(out+24,0);mybjci_put32(out+28,0);
 size_t pos=MYBJCI_HEADER,w=MYBJCI_HEADER;
 for(int tier=0;tier<2;tier++){
  size_t count=tier?r:j;uint64_t prev=0;
  for(size_t i=0;i<count;i++){
   uint64_t delta=0;int shift=0;
   for(;;){
    if(pos>=size){free(out);return NULL;}
    uint8_t byte=d[pos++];delta|=(uint64_t)(byte&0x7F)<<shift;
    if(!(byte&0x80))break;
    shift+=7;if(shift>63){free(out);return NULL;}
   }
   prev+=delta;mybjci_put64(out+w,prev);w+=8;
  }
 }
 if(pos!=size){free(out);return NULL;}
 if(outSize)*outSize=total;
 return out;
}
