#include "../Shared/MBXWebKitPattern.h"
#include <stdlib.h>
// prints one JSON line per domain: {"d":domain,"p":[pattern0,pattern1]} ; refused domains print {"d":..,"p":null}
int main(int argc,char **argv){
 for(int i=1;i<argc;i++){char a[800],b[800];
  if(MBXWKPattern(argv[i],0,a,sizeof a)&&MBXWKPattern(argv[i],1,b,sizeof b)){
   printf("{\"p\":[\"");for(char *c=a;*c;c++){if(*c=='\\'||*c=='"')putchar('\\');putchar(*c);}printf("\",\"");
   for(char *c=b;*c;c++){if(*c=='\\'||*c=='"')putchar('\\');putchar(*c);}printf("\"]}\n");
  }else printf("{\"p\":null}\n");}
 return 0;}
