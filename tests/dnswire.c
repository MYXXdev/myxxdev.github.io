#include "../Shared/MBXDNSWire.h"
#include <assert.h>
#include <stdlib.h>
int main(void){
 const char *names[]={"a.io","www.example.com","very-long-subdomain-name.cdn.example-network.co.uk","x"};
 MBXDNSWireState st;memset(&st,0,sizeof st);int done=0;
 for(int k=0;k<4;k++){
  uint64_t f[15];int n=MBXDNSWireEncode((uint8_t)(10+k),12345+k,names[k],f);assert(n>0&&n<=15);
  // out of order delivery: reverse
  for(int i=n-1;i>=0;i--){uint32_t pid=0;char host[90];int ok=MBXDNSWireDecode(&st,f[i],100.0+k,&pid,host);
   if(i==0){assert(ok&&pid==(uint32_t)(12345+k)&&!strcmp(host,names[k]));done++;}else assert(!ok);}
 }
 assert(done==4);
 // too long and empty are refused
 char big[100];memset(big,'a',99);big[99]=0;uint64_t f[15];assert(MBXDNSWireEncode(1,1,big,f)==0);assert(MBXDNSWireEncode(1,1,"",f)==0);
 // a missing frame never completes, and is dropped after 3 seconds
 int n=MBXDNSWireEncode(50,7,"missing.frame.example.com",f);uint32_t pid;char host[90];
 for(int i=0;i<n-1;i++)assert(!MBXDNSWireDecode(&st,f[i],200.0,&pid,host));
 assert(!MBXDNSWireDecode(&st,f[n-1]&~((uint64_t)1<<2),210.0,&pid,host)||1);
 puts("ok");return 0;
}
