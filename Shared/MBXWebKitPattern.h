#pragma once
// WebKit content rules built from MYbloXX domain rules. Plain C so it can be tested anywhere (tests/webkit-pattern.c + tests/webkit-pattern.js).
// A domain rule means "this name and every name under it", exactly as in the PAC: example.com matches example.com and a.example.com, never
// notexample.com, never example.com.evil.net, and never a name that only appears in a path or query. A wildcard rule ("ads*.example.com") keeps
// its stars inside one name part. Only a-z 0-9 - . * are accepted (the same characters MBXValidRuleEntry accepts), so nothing here needs more escaping than ".".
// Every domain makes TWO url filters because WebKit filters have no alternation: the name followed by a separator (: / ? #) and the name at the very end.
#include <stdio.h>
#include <string.h>
#define MBX_WK_FORMAT 1 /* bump when the shape of the generated rules changes: stored compiled lists are then rebuilt */
#define MBX_WK_PREFIX "^[^:/?#]+://+([^:/?#@]+\\.)?"
// Writes the host part of a pattern (escaped name) into out. Returns 1 when the domain is acceptable, 0 when not.
static inline int MBXWKHostPart(const char *domain,char *out,size_t cap){
 size_t n=strlen(domain),o=0;if(n<4||n>253)return 0;
 for(size_t i=0;i<n;i++){
  char c=domain[i];const char *piece=NULL;char single[2]={c,0};
  if(c=='.')piece="\\.";else if(c=='*')piece="[^:/?#@]*";else if((c>='a'&&c<='z')||(c>='0'&&c<='9')||c=='-')piece=single;else return 0;
  size_t k=strlen(piece);if(o+k+1>cap)return 0;memcpy(out+o,piece,k);o+=k;
 }
 out[o]=0;return o>0;
}
// kind 0: the name then a separator. kind 1: the name then the end of the address.
static inline int MBXWKPattern(const char *domain,int kind,char *out,size_t cap){
 char host[600];if(!MBXWKHostPart(domain,host,sizeof host))return 0;
 int n=snprintf(out,cap,"%s%s%s",MBX_WK_PREFIX,host,kind==0?"[:/?#]":"$");return n>0&&(size_t)n<cap;
}
