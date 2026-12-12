#pragma once
// Wi-Fi and cellular traffic totals. Net Guard (a background service) samples the interface counters every half minute and keeps a short history in one
// file; the Network Pulse screen reads that file for its graph and reads the counters itself, once a second, for the live speed. Both use the
// 64-bit counters that the system keeps for every network interface (the same ones the "netstat -i" tool prints), so nothing is intercepted or inspected:
// only how many bytes went over en0 (Wi-Fi) and pdp_ip* (cellular) is counted. Which app used them is not known here.
#import <Foundation/Foundation.h>
#import <sys/types.h>
#import <sys/sysctl.h>
#import <sys/socket.h>
#import <net/if.h>
#import <ifaddrs.h>
#import <string.h>
#import <stddef.h>
#import <stdlib.h>
#import <net/if.h>
#ifndef NET_RT_IFLIST2
#define NET_RT_IFLIST2 6
#endif
#import "MYBWebsiteRules.h"

#pragma pack(push,4)
// The system's own layout for an interface report with 64-bit counters (if_msghdr2 / if_data64), repeated here because the SDK keeps it private.
struct MYBIfData64{u_int8_t type,typelen,physical,addrlen,hdrlen,recvquota,xmitquota,unused1;u_int32_t mtu,metric;u_int64_t baudrate,ipackets,ierrors,opackets,oerrors,collisions,ibytes,obytes,imcasts,omcasts,iqdrops,noproto;u_int32_t recvtiming,xmittiming;int32_t lastchangeSec;int32_t lastchangeUsec;};
struct MYBIfMsg2{u_short msglen;u_char version,type;int addrs,flags;u_short index;int sndLen,sndMaxLen,sndDrops,timer;struct MYBIfData64 data;};
#pragma pack(pop)

typedef struct{unsigned long long wifiRx,wifiTx,cellRx,cellTx;BOOL ok;}MYBNetTotals;
// Cumulative bytes since the interfaces came up. ok is NO when the counters could not be read.
static inline MYBNetTotals MYBNetReadTotals(void){
 MYBNetTotals t;memset(&t,0,sizeof t);
 int mib[6]={CTL_NET,PF_ROUTE,0,0,NET_RT_IFLIST2,0};size_t need=0;
 if(sysctl(mib,6,NULL,&need,NULL,0)!=0||need==0)return t;
 char *buffer=(char *)malloc(need);if(!buffer)return t;
 if(sysctl(mib,6,buffer,&need,NULL,0)!=0){free(buffer);return t;}
 for(char *at=buffer;at+sizeof(u_short)+2<=buffer+need;){
  struct MYBIfMsg2 *m=(struct MYBIfMsg2 *)at;if(m->msglen<8||at+m->msglen>buffer+need)break;
  if(m->type==0x12&&m->msglen>=offsetof(struct MYBIfMsg2,data.obytes)+sizeof(u_int64_t)){ // RTM_IFINFO2
   char name[IFNAMSIZ+1];memset(name,0,sizeof name);
   if(if_indextoname(m->index,name)){
    if(!strcmp(name,"en0")){t.wifiRx+=m->data.ibytes;t.wifiTx+=m->data.obytes;t.ok=YES;}
    else if(!strncmp(name,"pdp_ip",6)){t.cellRx+=m->data.ibytes;t.cellTx+=m->data.obytes;t.ok=YES;}
   }
  }
  at+=m->msglen;
 }
 free(buffer);return t;
}
static inline NSString *MYBNetHistoryFile(void){return MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.traffic.plist");}
static inline NSString *MYBNetStatusFile(void){return MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.status.plist");}
// History file: {Minutes:{"<minute number>":[wifiRx,wifiTx,cellRx,cellTx]}, Hours:{"<hour number>":[...]}}. A minute number is seconds since 1970 / 60.
static inline NSString *MYBBytesText(double bytes){
 const char *unit[]={"B","KB","MB","GB","TB"};int i=0;while(bytes>=1000&&i<4){bytes/=1000;i++;}
 return i==0?[NSString stringWithFormat:@"%.0f %s",bytes,unit[i]]:[NSString stringWithFormat:bytes<10?@"%.2f %s":(bytes<100?@"%.1f %s":@"%.0f %s"),bytes,unit[i]];
}
