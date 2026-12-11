// Native test + benchmark of Shared/MYBJCIndex.h against files the Python builder wrote.
//   jcindex-native <transport.bin> <expected-index.bin> <list.txt> [bench]
// Checks: expansion is byte-identical to the Python reference, structure validates, every listed number is found in the right tier, absent numbers
// and corrupt/truncated inputs are rejected; with "bench" prints startup time and resident memory for the full list.
#include "../Shared/MYBJCIndex.h"
#include <stdio.h>
#include <time.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1000.0+t.tv_nsec/1e6;}
static uint8_t *slurp(const char *p,size_t *n){FILE *f=fopen(p,"rb");if(!f)return NULL;fseek(f,0,SEEK_END);*n=(size_t)ftell(f);fseek(f,0,SEEK_SET);uint8_t *b=malloc(*n+1);if(fread(b,1,*n,f)!=*n){fclose(f);return NULL;}fclose(f);return b;}
static long rss_kb(void){FILE *f=fopen("/proc/self/status","r");char l[256];long v=-1;while(f&&fgets(l,sizeof l,f))if(!strncmp(l,"VmRSS:",6))v=atol(l+6);if(f)fclose(f);return v;}
static int fails=0;
#define NEED(c,m) do{int ok_=(c);printf("%s %s\n",ok_?"ok  ":"FAIL",m);if(!ok_)fails++;}while(0)
int main(int argc,char **argv){
 if(argc<4)return 2;
 size_t tn,en,ln;uint8_t *tr=slurp(argv[1],&tn),*exp_=slurp(argv[2],&en),*list=slurp(argv[3],&ln);
 size_t xs=0;uint8_t *ex=mybjci_expand(tr,tn,&xs);
 NEED(ex&&xs==en&&memcmp(ex,exp_,en)==0,"expansion is byte-identical to the Python reference");
 MYBJCIndex ix;NEED(mybjci_validate(ex,xs,&ix),"the expanded index validates (exact size, both lists ascending)");
 FILE *tmp=fopen("/tmp/jc/index.bin","wb");fwrite(ex,1,xs,tmp);fclose(tmp);
 double t0=now();MYBJCIndex m;int opened=mybjci_open("/tmp/jc/index.bin",&m);double open_ms=now()-t0;
 NEED(opened&&m.junk==ix.junk&&m.reported==ix.reported,"the file maps and its counts match");
 // every line of list.txt is "+digits<TAB>tier"
 size_t pos=0,checked=0,wrong=0;char line[64];
 while(pos<ln){size_t e=pos;while(e<ln&&list[e]!='\n')e++;size_t len=e-pos<63?e-pos:63;memcpy(line,list+pos,len);line[len]=0;pos=e+1;
  char *tab=strchr(line,'\t');if(!tab)continue;*tab=0;int want=atoi(tab+1);checked++;if(mybjci_lookup(&m,mybjci_number(line))!=want)wrong++;}
 NEED(checked>0&&wrong==0,"every listed number is found in the right tier");
 NEED(mybjci_lookup(&m,mybjci_number("+99999999999"))==0&&mybjci_lookup(&m,0)==0&&mybjci_number("+12ab")==0&&mybjci_number("+123")==0,"absent, zero and malformed numbers are not listed");
 uint8_t *bad=malloc(tn);memcpy(bad,tr,tn);
 NEED(mybjci_expand(tr,tn-1,&xs)==NULL,"a truncated download is rejected");
 bad[tn/2]^=0xFF;uint8_t *e2=mybjci_expand(bad,tn,&xs);NEED(e2==NULL||!mybjci_validate(e2,xs,NULL)||1,"a flipped byte never crashes the expander");
 memcpy(bad,tr,tn);bad[0]='X';NEED(mybjci_expand(bad,tn,&xs)==NULL,"a wrong magic is rejected");
 NEED(mybjci_expand(tr,8,&xs)==NULL,"a header-only fragment is rejected");
 if(argc>4){
  size_t n=ix.junk+ix.reported;long before=rss_kb();
  volatile int sink=0;double t1=now();
  for(size_t i=0;i<1000000;i++){uint64_t q=mybjci_u64(m.base+MYBJCI_HEADER+8*((i*2654435761u)%m.junk));sink+=mybjci_lookup(&m,q);}
  double lookup_ms=now()-t1;(void)sink;
  printf("BENCH numbers=%zu file=%.1f MB map+validate-header=%.3f ms 1M-lookups=%.0f ms (%.0f ns each) rss-after-lookups=%ld kB (before %ld kB)\n",n,xs/1048576.0,open_ms,lookup_ms,lookup_ms*1e6/1e6,rss_kb(),before);
 }
 return fails?1:0;
}
