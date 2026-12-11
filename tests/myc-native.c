// Native check of the MYC1 reader in Shared/MYBJCIndex.h against the shipped baseline.
//   myc-native <Baseline.idx> <numbers.txt>   (numbers.txt: one "+digits" per line, the list the baseline was packed from)
#include "../Shared/MYBJCIndex.h"
#include <stdio.h>
int main(int argc,char **argv){
 if(argc<3){return 2;}
 int fails=0;
 MYBJCIndex ix;memset(&ix,0,sizeof ix);
 if(!mybjci_open(argv[1],&ix)||!ix.myc){puts("FAIL open");return 1;}
 FILE *f=fopen(argv[2],"r");char line[64];size_t n=0,miss=0,nbr=0;uint64_t prev=0;
 while(fgets(line,sizeof line,f)){line[strcspn(line,"\r\n")]=0;uint64_t v=mybjci_number(line);if(!v)continue;n++;
  if(mybjci_lookup(&ix,v)!=MYBJCI_JUNK)miss++;
  if(v>prev+1&&mybjci_lookup(&ix,v-1)!=MYBJCI_NOTLISTED){nbr++;}
  prev=v;}
 printf("%s listed numbers found (%zu of %zu, count in file %u)\n",miss==0&&n==ix.junk?"ok  ":"FAIL",n-miss,n,ix.junk);if(miss||n!=ix.junk)fails++;
 printf("%s the number just before each gap is not listed (%zu wrong)\n",nbr==0?"ok  ":"FAIL",nbr);if(nbr)fails++;
 printf("%s zero and malformed numbers are not listed\n",mybjci_lookup(&ix,0)==0&&mybjci_number("+12ab")==0?"ok  ":"FAIL");
 mybjci_close(&ix);
 FILE *b=fopen(argv[1],"rb");fseek(b,0,SEEK_END);long len=ftell(b);rewind(b);uint8_t *buf=malloc((size_t)len);if(fread(buf,1,(size_t)len,b)!=(size_t)len)return 1;
 MYBJCIndex t;int okfull=mybjci_validate(buf,(size_t)len,&t),okcut=!mybjci_validate(buf,(size_t)len-1,&t);buf[0]^=0x20;int okflip=!mybjci_validate(buf,(size_t)len,&t);
 printf("%s full validation passes; truncated and wrong-magic copies are refused\n",okfull&&okcut&&okflip?"ok  ":"FAIL");if(!(okfull&&okcut&&okflip))fails++;
 return fails;
}
