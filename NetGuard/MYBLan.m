#import "MYBLan.h"
#import <sys/socket.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <netinet/in.h>
#import <net/if.h>
#import <ifaddrs.h>
#import <netdb.h>
#import <unistd.h>
#import <fcntl.h>
#import "../Shared/MYBNetMonitor.h"

// The neighbour table comes back as a list of routing messages. Each one is a fixed header (92 bytes on iOS) followed by a socket address for the
// IP address and one for the hardware address. Only those two are read.
static const size_t kRouteHeader=92;

static NSArray *ReadNeighbours(void){
 int mib[6]={CTL_NET,PF_ROUTE,0,AF_INET,6/*NET_RT_FLAGS*/,0x400/*RTF_LLINFO*/};size_t need=0;
 if(sysctl(mib,6,NULL,&need,NULL,0)!=0||need==0)return @[];
 char *buffer=malloc(need);if(!buffer)return @[];
 if(sysctl(mib,6,buffer,&need,NULL,0)!=0){free(buffer);return @[];}
 NSMutableArray *out=[NSMutableArray array];
 for(char *at=buffer;at+kRouteHeader<buffer+need;){
  u_short length;memcpy(&length,at,2);if(length<kRouteHeader+16||at+length>buffer+need)break;
  const unsigned char *ip=(const unsigned char *)at+kRouteHeader; // sockaddr_in: len, family, port(2), addr(4)
  size_t ipLen=ip[0]?((ip[0]+3)&~3u):4;const unsigned char *dl=ip+ipLen; // sockaddr_dl: len, family, index(2), type, nlen, alen, slen, data
  if(ip[1]==AF_INET&&(size_t)(dl-(const unsigned char *)at)+8<length){
   unsigned char nlen=dl[5],alen=dl[6];
   if(alen==6&&(size_t)(dl-(const unsigned char *)at)+8+nlen+6<=length){
    const unsigned char *mac=dl+8+nlen;char ipText[INET_ADDRSTRLEN]={0};inet_ntop(AF_INET,ip+4,ipText,sizeof ipText);
    BOOL empty=YES;for(int i=0;i<6;i++)if(mac[i])empty=NO;
    BOOL broadcast=mac[0]==0xff&&mac[1]==0xff&&mac[2]==0xff;
    if(!empty&&!broadcast)[out addObject:@{@"IP":@(ipText),@"MAC":[NSString stringWithFormat:@"%02x:%02x:%02x:%02x:%02x:%02x",mac[0],mac[1],mac[2],mac[3],mac[4],mac[5]],@"Private":@((mac[0]&2)!=0)}];
   }
  }
  at+=length;
 }
 free(buffer);return out;
}
void MYBLanScan(void(^log)(NSString *line)){
 NSString *state=@"ok",*mine=@"",*gateway=@"";NSMutableArray *devices=[NSMutableArray array];
 struct in_addr own={0},mask={0};BOOL found=NO;
 struct ifaddrs *list=NULL;
 if(getifaddrs(&list)==0){
  for(struct ifaddrs *a=list;a;a=a->ifa_next){
   if(!a->ifa_addr||a->ifa_addr->sa_family!=AF_INET||!a->ifa_name||strcmp(a->ifa_name,"en0")||!a->ifa_netmask)continue;
   own=((struct sockaddr_in *)a->ifa_addr)->sin_addr;mask=((struct sockaddr_in *)a->ifa_netmask)->sin_addr;found=YES;
  }
  freeifaddrs(list);
 }
 if(!found||own.s_addr==0){state=@"no-wifi";}
 else{
  char ipText[INET_ADDRSTRLEN]={0};inet_ntop(AF_INET,&own,ipText,sizeof ipText);mine=@(ipText);
  uint32_t ownHost=ntohl(own.s_addr),maskHost=ntohl(mask.s_addr);
  // A larger network than 1022 addresses is limited to the 1022 around this iPhone.
  if(maskHost<0xFFFFFC00u)maskHost=0xFFFFFC00u;
  uint32_t first=(ownHost&maskHost)+1,last=(ownHost|~maskHost)-1;
  int fd=socket(AF_INET,SOCK_DGRAM,0);
  if(fd>=0){
   fcntl(fd,F_SETFL,O_NONBLOCK);
   for(uint32_t host=first;host<=last;host++){
    if(host==ownHost)continue;
    struct sockaddr_in to;memset(&to,0,sizeof to);to.sin_len=sizeof to;to.sin_family=AF_INET;to.sin_port=htons(9);to.sin_addr.s_addr=htonl(host);
    char b=0;sendto(fd,&b,1,0,(struct sockaddr *)&to,sizeof to);
    if((host-first)%64==63)usleep(60000);
   }
   usleep(2500000);
   close(fd);
  }
  NSArray *neighbours=ReadNeighbours();
  uint32_t routerGuess=first; // the router is nearly always the first address; only labelled when it answers
  dispatch_group_t group=dispatch_group_create();NSLock *lock=[NSLock new];NSMutableDictionary *names=[NSMutableDictionary dictionary];
  for(NSDictionary *n in neighbours){
   NSString *ip=n[@"IP"];
   dispatch_group_async(group,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
    struct sockaddr_in sa;memset(&sa,0,sizeof sa);sa.sin_len=sizeof sa;sa.sin_family=AF_INET;inet_pton(AF_INET,ip.UTF8String,&sa.sin_addr);
    char host[256]={0};
    if(getnameinfo((struct sockaddr *)&sa,sizeof sa,host,sizeof host,NULL,0,NI_NAMEREQD)==0&&host[0]){[lock lock];names[ip]=@(host);[lock unlock];}
   });
  }
  dispatch_group_wait(group,dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC));
  [lock lock];
  for(NSDictionary *n in neighbours){
   NSMutableDictionary *e=[n mutableCopy];NSString *name=names[n[@"IP"]];if(name.length)e[@"Name"]=name;
   struct in_addr a;inet_pton(AF_INET,[n[@"IP"] UTF8String],&a);if(ntohl(a.s_addr)==routerGuess){e[@"Router"]=@YES;gateway=n[@"IP"];}
   [devices addObject:e];
  }
  [lock unlock];
  [devices sortUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y){
   struct in_addr a,b;inet_pton(AF_INET,[x[@"IP"] UTF8String],&a);inet_pton(AF_INET,[y[@"IP"] UTF8String],&b);
   return ntohl(a.s_addr)<ntohl(b.s_addr)?NSOrderedAscending:(ntohl(a.s_addr)>ntohl(b.s_addr)?NSOrderedDescending:NSOrderedSame);
  }];
 }
 NSDictionary *file=@{@"State":state,@"Mine":mine,@"Gateway":gateway,@"Devices":devices,@"Time":@(NSDate.date.timeIntervalSince1970)};
 NSString *path=MYBNetLanFile();[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([file writeToFile:path atomically:YES])chmod(path.fileSystemRepresentation,0644);
 log([NSString stringWithFormat:@"network scan: %@, %lu devices",state,(unsigned long)devices.count]);
}
