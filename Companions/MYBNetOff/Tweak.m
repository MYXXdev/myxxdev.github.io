// MYbloXX® One. Disable Internet, the in-app half. The helper writes a loader filter that names only the apps set to Off, so this library is never in any other app.
// In such an app every new network connection to anything but the phone itself fails at once as "network unreachable", exactly as if the phone had no
// connection: connect, connectx, UDP sends and name lookups. The app keeps running. Cellular is denied through iOS's own setting by Settings; this part is what
// keeps the app off Wi-Fi, which iOS does not keep on this iPhone. Switching the app back removes it from the list and this library lets everything through again straight away.
#import <Foundation/Foundation.h>
#import <substrate.h>
#import <notify.h>
#import <sys/socket.h>
#import <sys/types.h>
#import <sys/uio.h>
#import <netdb.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <errno.h>
#import <string.h>
#import "../../Shared/MYBNetOff.h"

static volatile int gOff=0;
static NSString *gBundle;

static BOOL ShouldBlock(const struct sockaddr *a){
 if(!gOff||!a)return NO;
 if(a->sa_family==AF_INET){const struct sockaddr_in *s=(const struct sockaddr_in *)(const void *)a;return (ntohl(s->sin_addr.s_addr)>>24)!=127;}
 if(a->sa_family==AF_INET6){const struct sockaddr_in6 *s=(const struct sockaddr_in6 *)(const void *)a;return !IN6_IS_ADDR_LOOPBACK(&s->sin6_addr);}
 return NO; // Unix sockets and anything else are on the phone itself
}
static int (*origConnect)(int,const struct sockaddr *,socklen_t);
static int hookConnect(int fd,const struct sockaddr *a,socklen_t l){if(ShouldBlock(a)){errno=ENETUNREACH;return -1;}return origConnect(fd,a,l);}
static int (*origConnectx)(int,const sa_endpoints_t *,sae_associd_t,unsigned int,const struct iovec *,unsigned int,size_t *,sae_connid_t *);
static int hookConnectx(int fd,const sa_endpoints_t *e,sae_associd_t assoc,unsigned int flags,const struct iovec *iov,unsigned int iovcnt,size_t *len,sae_connid_t *cid){
 if(e&&ShouldBlock(e->sae_dstaddr)){errno=ENETUNREACH;return -1;}
 return origConnectx(fd,e,assoc,flags,iov,iovcnt,len,cid);
}
static ssize_t (*origSendto)(int,const void *,size_t,int,const struct sockaddr *,socklen_t);
static ssize_t hookSendto(int fd,const void *b,size_t n,int f,const struct sockaddr *a,socklen_t l){if(ShouldBlock(a)){errno=ENETUNREACH;return -1;}return origSendto(fd,b,n,f,a,l);}
static ssize_t (*origSendmsg)(int,const struct msghdr *,int);
static ssize_t hookSendmsg(int fd,const struct msghdr *m,int f){if(m&&m->msg_name&&ShouldBlock((const struct sockaddr *)m->msg_name)){errno=ENETUNREACH;return -1;}return origSendmsg(fd,m,f);}
static int (*origGetaddrinfo)(const char *,const char *,const struct addrinfo *,struct addrinfo **);
static int hookGetaddrinfo(const char *node,const char *service,const struct addrinfo *hints,struct addrinfo **res){
 if(gOff&&node&&strcmp(node,"localhost")!=0&&strncmp(node,"127.",4)!=0&&strcmp(node,"::1")!=0)return EAI_NONAME;
 return origGetaddrinfo(node,service,hints,res);
}
static void Refresh(void){gOff=[MYBNetOffRead() containsObject:gBundle]?1:0;}

__attribute__((constructor)) static void MYBNetOffInit(void){
 @autoreleasepool{
  gBundle=NSBundle.mainBundle.bundleIdentifier;
  if(!gBundle.length)return;
  Refresh();
  if(!gOff)return; // not an app that is switched off: nothing is hooked
  static int token=0;
  notify_register_dispatch(MYB_NETOFF_NOTIFY,&token,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(int t){(void)t;Refresh();});
  MSHookFunction((void *)connect,(void *)hookConnect,(void **)&origConnect);
  MSHookFunction((void *)connectx,(void *)hookConnectx,(void **)&origConnectx);
  MSHookFunction((void *)sendto,(void *)hookSendto,(void **)&origSendto);
  MSHookFunction((void *)sendmsg,(void *)hookSendmsg,(void **)&origSendmsg);
  MSHookFunction((void *)getaddrinfo,(void *)hookGetaddrinfo,(void **)&origGetaddrinfo);
 }
}
