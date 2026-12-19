// Focused check of Shared/MBXRedirectPolicy.h (no object subscripting so it also builds with the GNU runtime).
#import "../Shared/MBXRedirectPolicy.h"
static int fails=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL %s\n",m);fails++;}}while(0)
static BOOL apps(NSString *b){return [b hasPrefix:@"org."]||[b hasPrefix:@"com.google"]||[b hasPrefix:@"com.apple.mobilesafari"]||[b hasPrefix:@"com.apple.Maps"]||[b hasPrefix:@"com.apple.AppStore"]||[b isEqual:@"test.app"];}
int main(void){@autoreleasepool{
 NSDictionary *none=@{};
 // fresh install: store on, other off
 CHECK(MBXRedirectAskAppStore(none)&&!MBXRedirectAskOtherApps(none),"fresh defaults: App Store on, other apps off");
 // legacy effective choices
 NSDictionary *bothOn=@{@"RedirectEnabled":@YES,@"RedirectOtherApps":@YES},*storeOnly=@{@"RedirectEnabled":@YES,@"RedirectOtherApps":@NO},*masterOff=@{@"RedirectEnabled":@NO,@"RedirectOtherApps":@YES},*bothOff=@{@"RedirectEnabled":@NO,@"RedirectOtherApps":@NO};
 CHECK(MBXRedirectAskAppStore(bothOn)&&MBXRedirectAskOtherApps(bothOn),"old both on stays both on");
 CHECK(MBXRedirectAskAppStore(storeOnly)&&!MBXRedirectAskOtherApps(storeOnly),"old App Store on, Other Apps off stays exactly that");
 CHECK(!MBXRedirectAskAppStore(masterOff)&&!MBXRedirectAskOtherApps(masterOff),"old master off: both off (Other Apps was ignored while it was off)");
 CHECK(!MBXRedirectAskAppStore(bothOff)&&!MBXRedirectAskOtherApps(bothOff),"old both off stays off");
 // touching one switch never changes the other
 NSArray *olds=@[none,bothOn,storeOnly,masterOff,bothOff];
 for(NSDictionary *old in olds){
  for(int on=0;on<2;on++){
   NSMutableDictionary *a=[old mutableCopy];BOOL otherBefore=MBXRedirectAskOtherApps(old),storeBefore=MBXRedirectAskAppStore(old);
   MBXRedirectSetAskAppStore(a,on);CHECK(MBXRedirectAskAppStore(a)==(BOOL)on&&MBXRedirectAskOtherApps(a)==otherBefore,"setting App Store leaves other apps as it was");
   NSMutableDictionary *b=[old mutableCopy];MBXRedirectSetAskOtherApps(b,on);CHECK(MBXRedirectAskOtherApps(b)==(BOOL)on&&MBXRedirectAskAppStore(b)==storeBefore,"setting other apps leaves App Store as it was");
   id e1=[a objectForKey:@"RedirectEnabled"],e0=[old objectForKey:@"RedirectEnabled"],o1=[a objectForKey:@"RedirectOtherApps"],o0=[old objectForKey:@"RedirectOtherApps"];
   CHECK((e1==e0||[e1 isEqual:e0])&&(o1==o0||[o1 isEqual:o0]),"older keys are never rewritten");
  }
  NSMutableDictionary *m=[old mutableCopy];BOOL s=MBXRedirectAskAppStore(old),o=MBXRedirectAskOtherApps(old);MBXRedirectMaterialize(m);
  CHECK(MBXRedirectAskAppStore(m)==s&&MBXRedirectAskOtherApps(m)==o,"materialising an upgrade keeps the effective choice");
 }
 { // an explicit new key beats the old ones, a single new key does not drag the other along
  NSDictionary *mixed=@{@"RedirectEnabled":@NO,@"RedirectAskAppStore":@YES};
  CHECK(MBXRedirectAskAppStore(mixed)&&!MBXRedirectAskOtherApps(mixed),"new App Store key wins, other apps still follows the old master");
 }
 // classification: App Store
 NSString *safari=@"com.apple.mobilesafari",*ff=@"org.mozilla.ios.Firefox",*store=@"com.apple.AppStore",*kit=@"com.apple.ios.StoreKitUIService",*yt=@"com.google.ios.youtube";
 BOOL(^isApp)(NSString *)=^BOOL(NSString *b){return apps(b);};
 #define D(s,src,tr,dst,ex) MBXRedirectDecide(s,src,tr,dst,ex,isApp)
 CHECK(D(none,safari,MBXSourceProcess,store,YES)==MBXRedirectAppStore,"an app opening the App Store is covered");
 CHECK(D(none,ff,MBXSourceProcess,kit,YES)==MBXRedirectAppStore,"StoreKit UI service counts as the App Store");
 CHECK(D(none,@"com.apple.springboard",MBXSourceProcess,store,YES)==MBXRedirectNone,"App Store from the Home Screen works normally");
 CHECK(D(none,@"com.apple.Spotlight",MBXSourceProcess,store,YES)==MBXRedirectNone,"Spotlight is system UI");
 CHECK(D(none,safari,MBXSourceNone,store,YES)==MBXRedirectNone,"an unidentified sender is left alone");
 CHECK(D(none,safari,MBXSourceProcess,store,NO)==MBXRedirectNone,"a screen change without an open request is left alone");
 CHECK(D(none,store,MBXSourceProcess,yt,YES)==MBXRedirectNone&&D(bothOn,store,MBXSourceProcess,yt,YES)==MBXRedirectNone,"Open inside the App Store is a normal launch");
 CHECK(D(none,safari,MBXSourceFront,store,YES)==MBXRedirectAppStore,"App Store may use the corroborated app in front");
 CHECK(D(none,@"com.example.notinstalled",MBXSourceProcess,store,YES)==MBXRedirectNone,"a source that is not an installed app is left alone");
 NSDictionary *storeOff=@{@"RedirectAskAppStore":@NO,@"RedirectAskOtherApps":@YES};
 CHECK(D(storeOff,safari,MBXSourceProcess,store,YES)==MBXRedirectNone,"App Store switch off: App Store left alone");
 // classification: other apps
 NSDictionary *linksOn=@{@"RedirectAskAppStore":@NO,@"RedirectAskOtherApps":@YES};
 CHECK(D(linksOn,safari,MBXSourceProcess,yt,YES)==MBXRedirectApp,"verified app-to-app link is covered when the switch is on");
 CHECK(D(linksOn,safari,MBXSourceBroker,yt,YES)==MBXRedirectApp,"LaunchServices open naming the app counts");
 CHECK(D(linksOn,safari,MBXSourceFront,yt,YES)==MBXRedirectApp,"Advanced asks even when only the app in front is known");
 CHECK(D(linksOn,safari,MBXSourceNone,yt,YES)==MBXRedirectNone,"a daemon sender is not an app");
 CHECK(D(none,safari,MBXSourceProcess,yt,YES)==MBXRedirectNone,"other apps are off by default");
 CHECK(D(linksOn,safari,MBXSourceProcess,@"com.apple.mobilephone",YES)==MBXRedirectNone&&D(linksOn,safari,MBXSourceProcess,@"com.apple.InCallService",YES)==MBXRedirectNone,"calls are left alone");
 CHECK(D(linksOn,safari,MBXSourceProcess,@"com.apple.Preferences",YES)==MBXRedirectNone&&D(linksOn,@"com.apple.Preferences",MBXSourceProcess,yt,YES)==MBXRedirectNone,"Settings is left alone either way");
 CHECK(D(linksOn,@"com.apple.springboard",MBXSourceProcess,yt,YES)==MBXRedirectNone,"launches from SpringBoard are left alone");
 CHECK(D(linksOn,safari,MBXSourceProcess,@"com.apple.springboard",YES)==MBXRedirectNone,"a move to SpringBoard is never intercepted");
 CHECK(D(linksOn,safari,MBXSourceProcess,@"com.example.notinstalled",YES)==MBXRedirectNone,"a destination that is not an installed app is left alone");
 CHECK(D(linksOn,safari,MBXSourceProcess,safari,YES)==MBXRedirectNone,"moves within one app are never touched");
 // independence in the decision itself
 NSDictionary *both=@{@"RedirectAskAppStore":@YES,@"RedirectAskOtherApps":@YES};
 CHECK(D(both,safari,MBXSourceProcess,store,YES)==MBXRedirectAppStore&&D(both,safari,MBXSourceProcess,yt,YES)==MBXRedirectApp,"both on covers both");
 CHECK(D(masterOff,safari,MBXSourceProcess,store,YES)==MBXRedirectNone&&D(masterOff,safari,MBXSourceProcess,yt,YES)==MBXRedirectNone,"old master off covers nothing");
 CHECK(D(storeOnly,safari,MBXSourceProcess,yt,YES)==MBXRedirectNone&&D(storeOnly,safari,MBXSourceProcess,store,YES)==MBXRedirectAppStore,"old mixed state is not widened");
 // prompt plan
 __block int rate=0;BOOL(^yes)(void)=^BOOL{rate++;return YES;};
 CHECK(MBXRedirectPlanFor(NO,YES,nil,@"k",yes)==MBXPromptLeaveAlone&&rate==0,"locked: leave alone");
 CHECK(MBXRedirectPlanFor(YES,NO,nil,@"k",yes)==MBXPromptUnavailable&&rate==0,"no way to show a sheet: unavailable (request is not declined)");
 CHECK(MBXRedirectPlanFor(YES,YES,@"k",@"k",yes)==MBXPromptSuppressed&&rate==0,"same attempt already being asked: suppressed");
 CHECK(MBXRedirectPlanFor(YES,YES,@"other",@"k",yes)==MBXPromptUnavailable&&rate==0,"a different attempt while a sheet is open is not declined");
 CHECK(MBXRedirectPlanFor(YES,YES,nil,@"k",yes)==MBXPromptShow&&rate==1,"otherwise ask");
 // outcomes
 CHECK(MBXRedirectOutcomeForReason(@"block-this-time")==MBXOutcomeBlocked&&MBXRedirectOutcomeForReason(@"appstore")==MBXOutcomeBlocked,"block this time is a blocked event");
 CHECK(MBXRedirectOutcomeForReason(@"permission-saved-temp")==MBXOutcomeSaved&&MBXRedirectOutcomeForReason(@"allowed-reopen-failed")==MBXOutcomeSaved,"saved permission is distinct");
 CHECK(MBXRedirectOutcomeForReason(@"allowed-released")==MBXOutcomeContinued&&![[MBXRedirectOutcomeTitle(MBXOutcomeContinued) lowercaseString] containsString:@"opened"],"no event claims an open");
 for(NSString *r in @[@"appstore",@"block-this-time",@"allowed-released",@"permission-saved-once",@"prompt-unavailable"])CHECK(![[MBXRedirectReasonText(r) lowercaseString] containsString:@"opened it"],"wording never claims an open");
 CHECK(MBXRedirectKindIsRedirect(@"appstore")&&MBXRedirectKindIsRedirect(@"appredirect")&&!MBXRedirectKindIsRedirect(@"popup")&&!MBXRedirectKindIsRedirect(@"website"),"popups and websites are not redirects");
 // the older combined mapping still reads as before
 CHECK(MBXRedirectProtectionState(storeOnly)==MBXRedirectProtectionAppStoreOnly&&MBXRedirectProtectionState(masterOff)==MBXRedirectProtectionOff,"legacy mapping unchanged");
 if(fails){fprintf(stderr,"%d failures\n",fails);return 1;}printf("redirect policy ok\n");
}return 0;}
