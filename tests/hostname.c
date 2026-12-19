#include "../Shared/MBXHostName.h"
static int bad;
static void N(const char *in,const char *want){char o[400];int ok=MBXHostNormalize(in,o,sizeof o);if(want==NULL){if(ok){printf("FAIL: %s should be refused, got %s\n",in,o);bad++;}}else if(!ok||strcmp(o,want)){printf("FAIL: %s -> %s, wanted %s\n",in,ok?o:"(refused)",want);bad++;}}
static void M(const char *h,const char *r,int want){if(MBXHostMatchesRule(h,r)!=want){printf("FAIL: %s vs %s wanted %d\n",h,r,want);bad++;}}
int main(void){
 N("Example.COM","example.com");N("example.com.","example.com");N("example.com:443","example.com");N("a.b.example.com.:8080","a.b.example.com");
 N("_dmarc.example.com","_dmarc.example.com");N("bücher.de","xn--bcher-kva.de");N("münchen.de","xn--mnchen-3ya.de");N("日本語.jp","xn--wgv71a119e.jp");
 N("[::1]",NULL);N("::1",NULL);N("exa mple.com",NULL);N("",NULL);N(".example.com",NULL);N("a..b.com",NULL);N("xn--bcher-kva.de","xn--bcher-kva.de");
 N("https://example.com",NULL);N("user@example.com",NULL);N("1.2.3.4","1.2.3.4");
 M("example.com","example.com",1);M("a.example.com","example.com",1);M("notexample.com","example.com",0);M("example.com.evil.net","example.com",0);M("example.company","example.com",0);
 M("ads1.example.com","ads*.example.com",1);M("x.ads1.example.com","ads*.example.com",1);M("bads.example.com","ads*.example.com",0);M("ads.example.com","ads*.example.com",1);M("ads.other.com","ads*.example.com",0);
 if(!bad)printf("hostname: all checks passed\n");return bad?1:0;}
