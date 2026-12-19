#pragma once
// Wire format for the DNS watch. The lookup service (mDNSResponder) is sandboxed and cannot write any shared file (build 235 counted every attempt failing),
// but it can post Darwin notifications with a 64-bit state value. So each lookup (the asking process id and the name) is sent as a few "frames",
// one per notification key in a ring of MBX_DNS_SLOTS keys, and Net Guard (which is not sandboxed) puts them back together.
// Frame (64 bits): [63..56] message id | [55..52] frame index | [51..48] frame count | [47..0] six data bytes (little endian).
// Payload: 4 bytes process id (little endian) then the name, padded with zeros. At most 15 frames, so a name of up to 86 characters; longer names are not sent.
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#define MBX_DNS_SLOTS 128
#define MBX_DNS_WIRE_MAX_NAME 86
static inline void MBXDNSWireKey(int slot,char *out,size_t size){snprintf(out,size,"one.myxxdev.mybloxx.dns.%d",slot);}
// Splits one lookup into frames. Returns the frame count (0 when the name is empty or too long).
static inline int MBXDNSWireEncode(uint8_t messageID,uint32_t pid,const char *host,uint64_t frames[15]){
 size_t n=host?strlen(host):0;if(n==0||n>MBX_DNS_WIRE_MAX_NAME)return 0;
 uint8_t payload[90];memset(payload,0,sizeof payload);
 for(int i=0;i<4;i++){payload[i]=(uint8_t)(pid>>(8*i));}
 memcpy(payload+4,host,n);
 int total=(int)((4+n+5)/6);
 for(int f=0;f<total;f++){
  uint64_t v=((uint64_t)messageID<<56)|((uint64_t)(f&15)<<52)|((uint64_t)(total&15)<<48);
  for(int b=0;b<6;b++)v|=(uint64_t)payload[f*6+b]<<(8*b);
  frames[f]=v;
 }
 return total;
}
typedef struct{uint8_t id;uint8_t total;uint16_t have;double first;uint8_t data[90];}MBXDNSWireSlot;
typedef struct{MBXDNSWireSlot slot[8];int next;}MBXDNSWireState;
// Feeds one received frame. When it completes a lookup, fills pid and host (host must hold 90 bytes) and returns 1.
static inline int MBXDNSWireDecode(MBXDNSWireState *st,uint64_t v,double now,uint32_t *pid,char *host){
 uint8_t id=(uint8_t)(v>>56);int index=(int)((v>>52)&15),total=(int)((v>>48)&15);
 if(total<1||total>15||index>=total)return 0;
 MBXDNSWireSlot *s=NULL;
 for(int i=0;i<8;i++)if(st->slot[i].total&&st->slot[i].id==id&&now-st->slot[i].first<3){s=&st->slot[i];break;}
 if(!s||s->total!=total){
  s=&st->slot[st->next];st->next=(st->next+1)%8;memset(s,0,sizeof *s);s->id=id;s->total=(uint8_t)total;s->first=now;
 }
 for(int b=0;b<6;b++)s->data[index*6+b]=(uint8_t)(v>>(8*b));
 s->have|=(uint16_t)(1u<<index);
 if(s->have!=(uint16_t)((1u<<total)-1))return 0;
 uint32_t p=0;for(int i=0;i<4;i++)p|=(uint32_t)s->data[i]<<(8*i);
 size_t n=0;while(4+n<(size_t)total*6&&s->data[4+n]&&n<MBX_DNS_WIRE_MAX_NAME){host[n]=(char)s->data[4+n];n++;}
 host[n]=0;s->total=0;
 if(!n){return 0;}
 *pid=p;
 return 1;
}
