// Focused check of Shared/MBXAppLockState.h: unlock bound to one activation, cancel/failure/stale results, device lock mid-prompt, eligibility (GNU runtime friendly).
#import "../Shared/MBXAppLockState.h"
static int fails=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL %s\n",m);fails++;}}while(0)
int main(void){@autoreleasepool{
 MBXLockState s=MBXLockInit();
 CHECK(!MBXLockIsOpen(&s),"starts locked");
 unsigned long t=MBXLockBeginPrompt(&s);CHECK(t!=0,"a prompt starts");
 CHECK(MBXLockBeginPrompt(&s)==0,"a second prompt cannot start while one is showing");
 CHECK(MBXLockFinish(&s,t,1)&&MBXLockIsOpen(&s),"success with the live ticket unlocks");
 CHECK(MBXLockBeginPrompt(&s)==0,"no prompt when already unlocked");
 // cancel and failure leave it locked and allow a retry
 MBXLockActivate(&s);t=MBXLockBeginPrompt(&s);CHECK(!MBXLockFinish(&s,t,0)&&!MBXLockIsOpen(&s),"cancel or failure keeps the cover");
 unsigned long retry=MBXLockBeginPrompt(&s);CHECK(retry!=0,"retry is possible after a failure");
 // stale completion: prompt started, app left and re-entered, old result arrives
 MBXLockActivate(&s);unsigned long old=MBXLockBeginPrompt(&s);MBXLockLeave(&s);MBXLockActivate(&s);
 CHECK(!MBXLockFinish(&s,old,1)&&!MBXLockIsOpen(&s),"a stale success from an earlier visit is ignored");
 unsigned long fresh=MBXLockBeginPrompt(&s);CHECK(fresh!=0&&fresh!=old,"the new visit gets its own ticket");
 CHECK(MBXLockFinish(&s,fresh,1)&&MBXLockIsOpen(&s),"the new visit can unlock");
 // device locks during a prompt
 MBXLockActivate(&s);t=MBXLockBeginPrompt(&s);MBXLockLeave(&s);CHECK(!MBXLockFinish(&s,t,1)&&!MBXLockIsOpen(&s),"device lock during a prompt: late success does not unlock");
 // leaving relocks an open app (default: lock again when leaving)
 MBXLockActivate(&s);t=MBXLockBeginPrompt(&s);MBXLockFinish(&s,t,1);MBXLockLeave(&s);CHECK(!MBXLockIsOpen(&s),"leaving an unlocked app locks it again");
 // rapid switching: many activations, only the last prompt counts
 unsigned long tickets[5];for(int i=0;i<5;i++){MBXLockActivate(&s);tickets[i]=MBXLockBeginPrompt(&s);}
 int opened=0;for(int i=0;i<5;i++)opened+=MBXLockFinish(&s,tickets[i],1);CHECK(opened==1&&MBXLockIsOpen(&s),"rapid switching: only the newest prompt can unlock");
 CHECK(!MBXLockFinish(&s,0,1),"ticket zero never unlocks");
 CHECK(!MBXLockEligible(@"com.apple.Preferences")&&!MBXLockEligible(@"com.apple.mobilephone")&&!MBXLockEligible(@"com.apple.InCallService")&&!MBXLockEligible(@"com.apple.springboard"),"Settings, phone and system UI are never selectable");
 CHECK(!MBXLockEligible(@"org.coolstar.SileoStore")&&!MBXLockEligible(@"com.opa334.Dopamine")&&!MBXLockEligible(@"net.myxxdev.mybloxx"),"recovery and MYbloXX routes are never selectable");
 CHECK(MBXLockEligible(@"com.apple.mobilesafari")&&MBXLockEligible(@"com.burbn.instagram")&&!MBXLockEligible(@"")&&!MBXLockEligible(nil),"ordinary apps are eligible; empty is not");
 if(fails){fprintf(stderr,"%d failed\n",fails);return 1;}puts("applock-state-native ok");return 0;}}
