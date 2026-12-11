// Install-time setup: while the package manager installs, the One. Unlock app shows branded setup screens and the person chooses what to
// switch on. prerm/postinst talk to it through the root helper with Darwin notifications (no files, no extra permissions):
//   setup.ask       state 1 while a setup is waiting (the app reads it when it opens)
//   setup.shown     the app says "I am showing it"
//   setup.answer    state = the choices (see MYBSetupMask in the app), posted when the person confirms
//   setup.progress  state = percent while the choices are applied (100 = finished)
// setupask prints one line for postinst: "none" (nobody showed it), "recommended", or "mask=<number>".
#include <notify.h>
#include <dlfcn.h>
// Opens an app by bundle id. SpringBoardServices first, then the workspace.
static BOOL MYBSetupOpenApp(NSString *bundle){
 void *handle=dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",RTLD_LAZY);
 typedef int (*Launch)(CFStringRef,Boolean);
 Launch launch=handle?(Launch)dlsym(handle,"SBSLaunchApplicationWithIdentifier"):NULL;
 if(launch&&launch((__bridge CFStringRef)bundle,NO)==0)return YES;
 Class workspace=NSClassFromString(@"LSApplicationWorkspace");
 id shared=[workspace respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(workspace,NSSelectorFromString(@"defaultWorkspace")):nil;
 SEL open=NSSelectorFromString(@"openApplicationWithBundleID:");
 if(shared&&[shared respondsToSelector:open])return ((BOOL(*)(id,SEL,id))objc_msgSend)(shared,open,bundle);
 return NO;
}
static int MYBSetupAskMain(void){
 int answerToken=-1,shownToken=-1,askToken=-1;
 if(notify_register_check("one.myxxdev.mybloxx.setup.answer",&answerToken)!=NOTIFY_STATUS_OK||notify_register_check("one.myxxdev.mybloxx.setup.shown",&shownToken)!=NOTIFY_STATUS_OK||notify_register_check("one.myxxdev.mybloxx.setup.ask",&askToken)!=NOTIFY_STATUS_OK){puts("none");fflush(stdout);return 0;}
 int first=0;notify_check(answerToken,&first);notify_check(shownToken,&first);
 notify_set_state(askToken,1);notify_post("one.myxxdev.mybloxx.setup.ask");
 NSDate *start=NSDate.date,*lastOpen=nil;BOOL shown=NO;int opens=0;
 for(;;){
  int changed=0;
  if(notify_check(shownToken,&changed)==NOTIFY_STATUS_OK&&changed)shown=YES;
  changed=0;
  if(notify_check(answerToken,&changed)==NOTIFY_STATUS_OK&&changed){
   uint64_t state=0;notify_get_state(answerToken,&state);
   notify_set_state(askToken,0);
   if(state&(1ull<<31)){puts("recommended");}
   else printf("mask=%llu\n",(unsigned long long)(state&0x3FFFFFFFull));
   fflush(stdout);break;
  }
  double waited=-[start timeIntervalSinceNow];
  if(!shown){
   // Open the app now and again until it says it is showing the screens; give up after about 20 seconds.
   if(!lastOpen||-[lastOpen timeIntervalSinceNow]>5){if(opens>=4){notify_set_state(askToken,0);puts("none");fflush(stdout);break;}MYBSetupOpenApp(@"one.myxxdev.mybloxx.unlock");lastOpen=NSDate.date;opens++;}
  }else if(waited>1500){notify_set_state(askToken,0);puts("none");fflush(stdout);break;}
  [NSThread sleepForTimeInterval:.25];
 }
 notify_cancel(answerToken);notify_cancel(shownToken);notify_cancel(askToken);
 return 0;
}
// setupprogress <percent>: moves the bar in the app (100 = done, the app returns to the package manager).
static void MYBSetupProgress(int percent){
 static int token=-1;static dispatch_once_t once;
 dispatch_once(&once,^{notify_register_check("one.myxxdev.mybloxx.setup.progress",&token);});
 if(token<0)return;
 notify_set_state(token,(uint64_t)percent);notify_post("one.myxxdev.mybloxx.setup.progress");
}
// setupflags <mask>: the switches that are plain preference flags. Bits: 1 in-app ads, 2 call screening, 3 known scammers, 4 community reports,
// 5 call alert, 6 message filter, 7 message alert, 8 per-app network access, 9 keep hotspot. (Protection, mode, supervision and updates have
// their own helper actions, which postinst runs for them.)
static BOOL MYBSetupWriteFlags(NSString *name,NSDictionary *flags){
 NSString *file=MYBDataPath([@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx." stringByAppendingString:name]);
 NSMutableDictionary *cur=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];
 [cur addEntriesFromDictionary:flags];
 [FM() createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if(![cur writeToFile:file atomically:YES])return NO;
 chown(file.fileSystemRepresentation,501,501);chmod(file.fileSystemRepresentation,0644);return YES;
}
static int MYBSetupApplyFlags(unsigned long long mask){
 #define B(n) ((mask>>(n))&1ull?@YES:@NO)
 BOOL ok=YES;
 {NSMutableDictionary *ads=[NSMutableDictionary dictionary];for(NSDictionary *e in MYBAdsCatalogue())ads[MYBAdsKey(e[@"module"])]=B(1);ok=MYBSetupWriteFlags(@"inappads.plist",ads)&&ok;}
 ok=MYBSetupWriteFlags(@"firewall.plist",@{MYB_FW_KEY_SWITCH:B(2),MYB_FW_KEY_JUNKCALLERS_ON:B(3),MYB_FW_KEY_JUNKREPORTED_ON:B(4),MYB_FW_KEY_NOTIFY_ON:B(5)})&&ok;
 ok=MYBSetupWriteFlags(@"msgfirewall.plist",@{MYB_MF_KEY_SWITCH:B(6),MYB_MF_KEY_NOTIFY_ON:B(7)})&&ok;
 ok=MYBSetupWriteFlags(@"connectivity.plist",@{MYB_CONN_KEY_NETWORK_MENU:B(8),MYB_CONN_KEY_HOTSPOT:B(9)})&&ok;
 #undef B
 notify_post(MYB_FW_NOTIFY);notify_post(MYB_MF_NOTIFY);notify_post(MYB_CONN_NOTIFY);
 {int filter=MYBWriteAdsFilter();if(filter)logLine([NSString stringWithFormat:@"SETUP: loader filters could not be written (%d)",filter]);}
 logLine(ok?@"SETUP: the chosen switches were written":@"SETUP: some chosen switches could not be written");
 return ok?0:73;
}
