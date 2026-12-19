#pragma once
#include <stdio.h>
// One normal form for a host name, shared by Activity and the rule matcher so they always agree (plain C; tested by tests/hostname.c).
// Lower case, no trailing dot, no port, and non-ASCII labels turned into their xn-- (punycode, RFC 3492) form. Returns 0 when the text is not a usable name
// (empty, IPv6 literal, spaces or other characters, label longer than 63, whole name longer than 253).
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmisleading-indentation"
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
static inline int MBXPunyEncode(const uint32_t *in,size_t n,char *out,size_t cap){
 const uint32_t base=36,tmin=1,tmax=26,skew=38,damp=700;uint32_t nn=128,delta=0,bias=72;size_t o=0,h=0,b=0;
 for(size_t i=0;i<n;i++)if(in[i]<128){if(o+1>=cap)return 0;out[o++]=(char)in[i];b++;}
 h=b;if(b){if(o+1>=cap)return 0;out[o++]='-';}
 while(h<n){
  uint32_t m=0xFFFFFFFF;for(size_t i=0;i<n;i++)if(in[i]>=nn&&in[i]<m)m=in[i];
  if((m-nn)>(0xFFFFFFFFu-delta)/(uint32_t)(h+1))return 0;delta+=(m-nn)*(uint32_t)(h+1);nn=m;
  for(size_t i=0;i<n;i++){
   if(in[i]<nn){delta++;}
   if(in[i]==nn){
    uint32_t q=delta;
    for(uint32_t k=base;;k+=base){
     uint32_t t=k<=bias?tmin:(k>=bias+tmax?tmax:k-bias);if(q<t)break;
     uint32_t d=t+(q-t)%(base-t);if(o+1>=cap)return 0;out[o++]=(char)(d<26?'a'+d:'0'+d-26);q=(q-t)/(base-t);
    }
    if(o+1>=cap)return 0;out[o++]=(char)(q<26?'a'+q:'0'+q-26);
    uint32_t dd=delta;dd=(h==b)?dd/damp:dd/2;dd+=dd/(uint32_t)(h+1);uint32_t k=0;while(dd>((base-tmin)*tmax)/2){dd/=base-tmin;k+=base;}bias=k+(base-tmin+1)*dd/(dd+skew);
    delta=0;h++;
   }
  }
  delta++;nn++;
 }
 out[o]=0;return 1;
}
static inline int MBXHostNormalize(const char *in,char *out,size_t cap){
 if(!in||!out||cap<8)return 0;size_t n=strlen(in);if(!n||n>1000)return 0;
 char buf[1024];memcpy(buf,in,n+1);
 for(size_t i=0;i<n;i++)if(buf[i]=='['||buf[i]==']'||buf[i]==' '||buf[i]=='/'||buf[i]=='@')return 0;
 char *colon=strrchr(buf,':');if(colon){if(strchr(buf,':')!=colon)return 0;for(char *c=colon+1;*c;c++)if(*c<'0'||*c>'9')return 0;*colon=0;}
 n=strlen(buf);while(n&&buf[n-1]=='.')buf[--n]=0;if(!n||buf[0]=='.')return 0;
 size_t o=0;char *p=buf;
 while(1){
  char *dot=strchr(p,'.');size_t ln=dot?(size_t)(dot-p):strlen(p);if(!ln||ln>250)return 0;
  int ascii=1;for(size_t i=0;i<ln;i++)if((unsigned char)p[i]>=128)ascii=0;
  if(ascii){
   if(ln>63||o+ln+2>cap)return 0;
   for(size_t i=0;i<ln;i++){char c=p[i];if(c>='A'&&c<='Z')c=(char)(c+32);if(!((c>='a'&&c<='z')||(c>='0'&&c<='9')||c=='-'||c=='_'))return 0;out[o++]=c;}
  }else{
   uint32_t cps[260];size_t cn=0;
   for(size_t i=0;i<ln;){unsigned char c=(unsigned char)p[i];uint32_t cp;int len;
    if(c<0x80){cp=c;len=1;}else if((c&0xE0)==0xC0){cp=c&0x1F;len=2;}else if((c&0xF0)==0xE0){cp=c&0x0F;len=3;}else if((c&0xF8)==0xF0){cp=c&0x07;len=4;}else return 0;
    if(i+(size_t)len>ln)return 0;for(int k=1;k<len;k++){unsigned char d=(unsigned char)p[i+k];if((d&0xC0)!=0x80)return 0;cp=(cp<<6)|(d&0x3F);}
    if(cp>='A'&&cp<='Z')cp+=32;if(cn>=255)return 0;cps[cn++]=cp;i+=(size_t)len;}
   char enc[300];if(!MBXPunyEncode(cps,cn,enc,sizeof enc))return 0;size_t el=strlen(enc);if(el+4>63||o+el+6>cap)return 0;
   memcpy(out+o,"xn--",4);o+=4;memcpy(out+o,enc,el);o+=el;
  }
  if(!dot)break;if(o+2>=cap)return 0;out[o++]='.';p=dot+1;
 }
 out[o]=0;return o>0&&o<=253;
}
// Does `host` fall under a PAC-style rule? A plain rule means that name and everything under it; a wildcard rule ("ads*.example.com") also covers
// names under it. Same meaning as the PAC terms in MBXRuleEntryTerm: (h===d||dnsDomainIs(h,"."+d)) and (shExpMatch(h,d)||shExpMatch(h,"*."+d)).
static inline int MBXGlobMatch(const char *p,const char *s){
 while(*p){
  if(*p=='*'){while(*p=='*')p++;if(!*p)return 1;for(;*s;s++)if(MBXGlobMatch(p,s))return 1;return 0;}
  if(*p!=*s)return 0;p++;s++;
 }
 return *s==0;
}
static inline int MBXHostMatchesRule(const char *host,const char *rule){
 if(!host||!rule||!*rule)return 0;
 if(strchr(rule,'*')){char pre[300];if(strlen(rule)>250)return 0;snprintf(pre,sizeof pre,"*.%s",rule);return MBXGlobMatch(rule,host)||MBXGlobMatch(pre,host);}
 size_t hn=strlen(host),rn=strlen(rule);if(hn==rn)return strcmp(host,rule)==0;
 return hn>rn&&host[hn-rn-1]=='.'&&strcmp(host+hn-rn,rule)==0;
}
#pragma clang diagnostic pop
