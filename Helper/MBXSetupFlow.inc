// Install-time setup: while the package manager installs, the One. Unlock app shows branded setup screens and the person chooses what to
// switch on. prerm/postinst talk to it through the root helper with Darwin notifications (no files, no extra permissions):
//   setup.ask       state 1 while a setup is waiting (the app reads it when it opens)
//   setup.shown     the app says "I am showing it"
//   setup.answer    state = the choices (see MBXSetupMask in the app), posted when the person confirms
//   setup.progress  state = percent while the choices are applied (100 = finished)
// setupask prints one line for postinst: "none" (nobody showed it), "recommended", or "mask=<number>".
#include <notify.h>
#include <dlfcn.h>
// Opens an app by bundle id. SpringBoardServices first, then the workspace.
static BOOL MBXSetupOpenApp(NSString *bundle){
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
static int MBXSetupAskMain(void){
 int answerToken=-1,shownToken=-1,askToken=-1;
 if(notify_register_check("one.myxxdev.mybloxx.setup.answer",&answerToken)!=NOTIFY_STATUS_OK||notify_register_check("one.myxxdev.mybloxx.setup.shown",&shownToken)!=NOTIFY_STATUS_OK||notify_register_check("one.myxxdev.mybloxx.setup.ask",&askToken)!=NOTIFY_STATUS_OK){puts("none");fflush(stdout);return 0;}
 int first=0;notify_check(answerToken,&first);notify_check(shownToken,&first);
 notify_set_state(askToken,1);notify_post("one.myxxdev.mybloxx.setup.ask");
 NSDate *start=NSDate.date,*lastOpen=NSDate.date;BOOL shown=NO;int opens=0;   // SpringBoard shows the screens over the installer; the app is only the back-up, opened after a few seconds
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
   if(-[lastOpen timeIntervalSinceNow]>(opens?5:4)){if(opens>=4){notify_set_state(askToken,0);puts("none");fflush(stdout);break;}MBXSetupOpenApp(@"one.myxxdev.mybloxx.unlock");lastOpen=NSDate.date;opens++;}
  }else if(waited>1500){notify_set_state(askToken,0);puts("none");fflush(stdout);break;}
  [NSThread sleepForTimeInterval:.25];
 }
 notify_cancel(answerToken);notify_cancel(shownToken);notify_cancel(askToken);
 return 0;
}
// setupprogress <percent>: moves the bar in the app (100 = done, the app returns to the package manager).
static void MBXSetupProgress(int percent){
 static int token=-1;static dispatch_once_t once;
 dispatch_once(&once,^{notify_register_check("one.myxxdev.mybloxx.setup.progress",&token);});
 if(token<0)return;
 notify_set_state(token,(uint64_t)percent);notify_post("one.myxxdev.mybloxx.setup.progress");
}
// setupflags <mask>: the switches that are plain preference flags. Bits: 1 in-app ads, 2 call screening, 3 known scammers, 4 community reports,
// 5 call alert, 6 message filter, 7 message alert, 8 per-app network access, 9 keep hotspot, 12-14 text scams/orders/promos, 23-26 page cleanup,
// 27 pop-ups, 28 redirect Standard, 29 redirect Advanced (blocking modes are bits 18-22 and are applied by postinst). (Protection, mode, supervision and updates have
// their own helper actions, which postinst runs for them.)
static BOOL MBXSetupWriteFlags(NSString *name,NSDictionary *flags){
 NSString *file=MBXDataPath([@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx." stringByAppendingString:name]);
 NSMutableDictionary *cur=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];
 [cur addEntriesFromDictionary:flags];
 [FM() createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if(![cur writeToFile:file atomically:YES])return NO;
 chown(file.fileSystemRepresentation,501,501);chmod(file.fileSystemRepresentation,0644);return YES;
}
static int MBXSetupApplyFlags(unsigned long long mask){
 #define B(n) ((mask>>(n))&1ull?@YES:@NO)
 BOOL ok=YES;
 {NSMutableDictionary *ads=[NSMutableDictionary dictionary];for(NSDictionary *e in MBXAdsCatalogue())ads[MBXAdsKey(e[@"module"])]=B(1);ok=MBXSetupWriteFlags(@"inappads.plist",ads)&&ok;}
 ok=MBXSetupWriteFlags(@"firewall.plist",@{MBX_FW_KEY_SWITCH:B(2),MBX_FW_KEY_JUNKCALLERS_ON:B(3),MBX_FW_KEY_JUNKREPORTED_ON:B(4),MBX_FW_KEY_NOTIFY_ON:B(5)})&&ok;
 ok=MBXSetupWriteFlags(@"msgfirewall.plist",@{MBX_MF_KEY_SWITCH:B(6),MBX_MF_KEY_NOTIFY_ON:B(7),MBX_MF_KEY_PATTERNS_JUNK:B(12),MBX_MF_KEY_PATTERNS_TRANSACTION:B(13),MBX_MF_KEY_PATTERNS_PROMOTION:B(14)})&&ok;
 ok=MBXSetupWriteFlags(@"cleanup.plist",@{@"CleanupCookies":B(23),@"CleanupOpenInApp":B(24),@"CleanupChat":B(25),@"CleanupNewsletter":B(26)})&&ok;
 {BOOL store=(mask>>28)&1ull,other=store&&((mask>>29)&1ull); // Advanced includes Standard
  ok=MBXSetupWriteFlags(@"safariguard.plist",@{@"BlockPopups":B(27),MBX_REDIRECT_KEY_STORE:@(store),MBX_REDIRECT_KEY_OTHER:@(other)})&&ok;
  notify_post("one.myxxdev.mybloxx.safariguard.changed");notify_post("one.myxxdev.mybloxx.cleanup.changed");}
 ok=MBXSetupWriteFlags(@"connectivity.plist",@{MBX_CONN_KEY_HOTSPOT:B(9)})&&ok;
 #undef B
 notify_post(MBX_FW_NOTIFY);notify_post(MBX_MF_NOTIFY);notify_post(MBX_CONN_NOTIFY);
 {int filter=MBXWriteAdsFilter();if(filter)logLine([NSString stringWithFormat:@"SETUP: loader filters could not be written (%d)",filter]);}
 logLine(ok?@"SETUP: the chosen switches were written":@"SETUP: some chosen switches could not be written");
 return ok?0:73;
}
