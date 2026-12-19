// Private Calls: the root side of the one store. Phone cannot always write the privacy file, so it leaves a request in its own preferences and
// posts a notification; this applies it through the same function Settings uses. It also merges the r18 Phone list once. Numbers are never logged.
#import "../Shared/MBXPrivateCallsStore.h"
static NSString *MBXPCStoreFile(void){return MBXDataPath(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.privacy.plist");}
static NSString *MBXPCStampFile(void){return MBXDataPath(@"/var/mobile/Library/MYbloXXOne/PrivateCallsReset.plist");}
static int MBXPCApplyNow(void){
 NSDictionary *phone=[NSDictionary dictionaryWithContentsOfFile:MBXDataPath(@"/var/mobile/Library/Preferences/com.apple.mobilephone.plist")];
 NSArray *queue=[phone[MBX_PC_PHONE_QUEUE] isKindOfClass:NSArray.class]?phone[MBX_PC_PHONE_QUEUE]:nil,*old=[phone[MBX_PC_PHONE_LOG] isKindOfClass:NSArray.class]?phone[MBX_PC_PHONE_LOG]:nil;
 BOOL failed=NO;int n=MBXPCApplyPending(MBXPCStoreFile(),MBXPCStampFile(),queue,old,&failed);
 if(failed){logLine(@"PRIVATE_CALLS: the store could not be updated; nothing was changed");return 74;}
 if(n)notify_post("one.myxxdev.mybloxx.privacy.changed");
 return 0;
}
// The daemon wakes on Phone's request and otherwise checks every half minute. Cheap: one small plist read.
static int MBXPCRequestToken=-1;
static void MBXPCWatchPrepare(void){if(MBXPCRequestToken<0)notify_register_check(MBX_PC_REQUEST_NOTIFY,&MBXPCRequestToken);}
static BOOL MBXPCRequestPending(void){int dirty=0;return MBXPCRequestToken>=0&&notify_check(MBXPCRequestToken,&dirty)==0&&dirty;}
