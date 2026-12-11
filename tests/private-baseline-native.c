// The person's private baseline and the signed shared feed answer together (Shared/MYBJCIndex.h). Builds small MYJ2 files and checks the rules:
// a number only the private baseline lists stays found after the first shared update; a live label (junk or reported) wins; an update never writes the
// private file; a missing or corrupt private file just means the live feed answers alone.
#include "../Shared/MYBJCIndex.h"
#include <stdio.h>
static int fails=0;
#define NEED(c,m) do{int ok_=(c);printf("%s %s\n",ok_?"ok  ":"FAIL",m);if(!ok_)fails++;}while(0)
static int cmp(const void *a,const void *b){uint64_t x=*(const uint64_t*)a,y=*(const uint64_t*)b;return x<y?-1:x>y;}
static void write_index(const char *path,uint64_t version,uint64_t *junk,uint32_t nj,uint64_t *rep,uint32_t nr){
 qsort(junk,nj,8,cmp);qsort(rep,nr,8,cmp);uint8_t h[MYBJCI_HEADER];memset(h,0,sizeof h);memcpy(h,"MYJ2",4);mybjci_put32(h+4,1);mybjci_put64(h+8,version);mybjci_put32(h+16,nj);mybjci_put32(h+20,nr);
 FILE *f=fopen(path,"wb");fwrite(h,1,sizeof h,f);for(uint32_t i=0;i<nj;i++){uint8_t b[8];mybjci_put64(b,junk[i]);fwrite(b,1,8,f);}for(uint32_t i=0;i<nr;i++){uint8_t b[8];mybjci_put64(b,rep[i]);fwrite(b,1,8,f);}fclose(f);}
int main(void){
 system("mkdir -p /tmp/pb");
 uint64_t onlyPrivate=mybjci_number("+14155550001"),both=mybjci_number("+14155550002"),corrected=mybjci_number("+14155550003"),privReported=mybjci_number("+14155550004"),newLive=mybjci_number("+14155550005"),unknown=mybjci_number("+14155550006");
 uint64_t pj[]={onlyPrivate,both,corrected},pr[]={privReported};write_index("/tmp/pb/private.idx",1,pj,3,pr,1);
 FILE *f=fopen("/tmp/pb/private.idx","rb");fseek(f,0,SEEK_END);long privSize=ftell(f);fclose(f);
 MYBJCIndex priv;NEED(mybjci_open("/tmp/pb/private.idx",&priv),"the private baseline opens");
 NEED(mybjci_lookup_both(NULL,&priv,onlyPrivate)==MYBJCI_JUNK,"before any update the private baseline answers alone");
 // first shared update installs a live index that knows other numbers, lists "both", and reports "corrected" (a source retired it)
 uint64_t lj[]={both,newLive},lr[]={corrected};write_index("/tmp/pb/live.idx",20261129,lj,2,lr,1);
 MYBJCIndex live;NEED(mybjci_open("/tmp/pb/live.idx",&live),"the live index opens");
 NEED(mybjci_lookup_both(&live,&priv,onlyPrivate)==MYBJCI_JUNK,"a number unique to the private baseline is still found, as junk, after the first shared update");
 NEED(mybjci_lookup_both(&live,&priv,privReported)==MYBJCI_REPORTED,"a private baseline Reported entry stays Reported");
 NEED(mybjci_lookup_both(&live,&priv,both)==MYBJCI_JUNK,"a number on both lists is junk");
 NEED(mybjci_lookup_both(&live,&priv,corrected)==MYBJCI_REPORTED,"a live correction (reported) wins over the private baseline's junk label");
 NEED(mybjci_lookup_both(&live,&priv,newLive)==MYBJCI_JUNK&&mybjci_lookup_both(&live,&priv,unknown)==MYBJCI_NOTLISTED,"a live-only number is found and an unlisted one is not");
 NEED(mybjci_lookup_both(&live,NULL,onlyPrivate)==MYBJCI_NOTLISTED&&mybjci_lookup_both(&live,NULL,newLive)==MYBJCI_JUNK,"without a private baseline the live feed answers alone");
 // the update only ever writes the live file
 f=fopen("/tmp/pb/private.idx","rb");fseek(f,0,SEEK_END);long after=ftell(f);fclose(f);NEED(after==privSize,"installing the live index leaves the private file untouched");
 // a corrupt private file is rejected, never trusted
 f=fopen("/tmp/pb/bad.idx","wb");fwrite("MYJ2xxxx",1,8,f);fclose(f);MYBJCIndex bad;NEED(!mybjci_open("/tmp/pb/bad.idx",&bad),"a corrupt private baseline is rejected");
 mybjci_close(&live);mybjci_close(&priv);
 return fails?1:0;}
