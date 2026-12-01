#include "crypto.h"
#include <stdio.h>
#include <stdlib.h>
static size_t unhex(const char *s,uint8_t *o){size_t n=strlen(s)/2;for(size_t i=0;i<n;i++){unsigned v;sscanf(s+2*i,"%2x",&v);o[i]=(uint8_t)v;}return n;}
int main(int argc,char **argv){
 FILE *f=fopen(argv[1],"r");static char line[400000];int fails=0,n=0;
 while(fgets(line,sizeof line,f)){
  char a[400000],b[400000],c[400000],d[8];
  if(!strncmp(line,"H256",4)||!strncmp(line,"H512",4)){
   int is256=line[1]=='2'&&line[2]=='5';char kind[8];sscanf(line,"%7s %399999s %399999s",kind,a,b);
   static uint8_t msg[200000],want[64],got[64];size_t ml=strlen(a)>0&&a[0]=='-'?0:unhex(a,msg);size_t wl=unhex(b,want);
   if(is256)mybed_sha256(msg,ml,got);else{mybed_sha512_ctx cx;mybed_sha512_init(&cx);mybed_sha512_update(&cx,msg,ml);mybed_sha512_final(&cx,got);}
   n++;if(memcmp(got,want,wl)){printf("FAIL %s len=%zu\n",kind,ml);fails++;}
   continue;
  }
  if(sscanf(line,"%399999s %399999s %399999s %7s",a,b,c,d)!=4)continue;
  static uint8_t pk[32],sig[64],msg[200000];unhex(a,pk);unhex(b,sig);size_t ml=c[0]=='-'?0:unhex(c,msg);
  int got=myb_ed25519_verify(sig,msg,ml,pk);n++;
  if(got!=atoi(d)){printf("FAIL case %d expected %s got %d (msg len %zu)\n",n,d,got,ml);fails++;}
 }
 printf("%s: %d cases, %d failures\n",fails?"FAIL":"ok  ",n,fails);return fails?1:0;
}
