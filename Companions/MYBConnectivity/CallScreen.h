#pragma once
// SpringBoard: open the live call screen the way tapping the Dynamic Island does, and notice a tap on the "silenced a call" notification.
// Method names come from this phone (iOS 16.5.1). A short log of which route ran (names only) is kept for checking.
#import <UIKit/UIKit.h>
#import <notify.h>
#import "../../Shared/MYBShowCall.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import "../../Shared/MYBConnectivity.h"

static __weak id MYBInCallManager;
static NSMutableSet *MYBAnswerIds;
static void (^MYBAnswerTapped)(void);

static void MYBCallNote(NSString *line){
 NSString *file=MYBRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.callui.txt");
 NSString *old=[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL]?:@"";
 if(old.length>12000||[old hasPrefix:@"##"])old=@"";
 [[old stringByAppendingFormat:@"%@\n",line] writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static id MYBScreenGet(id object,NSString *name){SEL s=NSSelectorFromString(name);return [object respondsToSelector:s]?((id(*)(id,SEL))objc_msgSend)(object,s):nil;}
// A muted call never asks for its screen, so the call app is told to (see PCShow.h). It is started quietly first; if it has not
// answered shortly after, it is brought forward so it is certainly running.
static void MYBLaunchCallApp(BOOL quietly){
 id app=UIApplication.sharedApplication;
 SEL launch=NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
 if([app respondsToSelector:launch])((BOOL(*)(id,SEL,id,BOOL))objc_msgSend)(app,launch,@"com.apple.InCallService",quietly);
}
static void MYBOpenCallScreen(void){
 static int doneToken;static BOOL answered;
 if(!doneToken)notify_register_dispatch(MYB_SHOWCALL_DONE,&doneToken,dispatch_get_main_queue(),^(int t){(void)t;answered=YES;MYBCallNote(@"screen: call app showed it");});
 answered=NO;
 MYBLaunchCallApp(YES);   // warm it up now
 int token=0;
 if(notify_register_check(MYB_SHOWCALL,&token)==NOTIFY_STATUS_OK){notify_set_state(token,(uint64_t)[NSDate date].timeIntervalSince1970);notify_post(MYB_SHOWCALL);notify_cancel(token);}
 MYBCallNote(@"screen: asked call app");
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.15*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(!answered)notify_post(MYB_SHOWCALL);});
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(!answered){MYBCallNote(@"screen: bringing call app forward");MYBLaunchCallApp(NO);notify_post(MYB_SHOWCALL);}});
}

// A tap on our notification travels as a "response"; clearing it must never answer.
static void MYBResponseSeen(id response,NSString *route){
 @try{
  NSString *ident=MYBScreenGet(response,@"bulletinID");
  if(!ident||![MYBAnswerIds containsObject:ident])return;
  NSString *action=[MYBScreenGet(response,@"actionID") description].lowercaseString?:@"";
  MYBCallNote([NSString stringWithFormat:@"tap: %@ %@",route,action]);
  if([action containsString:@"dismiss"]||[action containsString:@"clear"])return;
  [MYBAnswerIds removeObject:ident];
  dispatch_async(dispatch_get_main_queue(),^{if(MYBAnswerTapped)MYBAnswerTapped();});
 }@catch(NSException *e){(void)e;}
}
static void MYBCallScreenInstall(void){
 MYBAnswerIds=[NSMutableSet set];
 Class manager=NSClassFromString(@"SBInCallPresentationManager");
 SEL init=NSSelectorFromString(@"initWithWindowSceneManager:applicationController:bannerManager:");
 Method m=manager?class_getInstanceMethod(manager,init):NULL;
 if(m){
  id (*orig)(id,SEL,id,id,id)=(id(*)(id,SEL,id,id,id))method_getImplementation(m);
  method_setImplementation(m,imp_implementationWithBlock(^id(__unsafe_unretained id me,id a,id b,id c){id made=orig(me,init,a,b,c);MYBInCallManager=made;return made;}));
 }
 Class response=NSClassFromString(@"BBResponse");
 SEL send=NSSelectorFromString(@"send");
 Method s=response?class_getInstanceMethod(response,send):NULL;
 if(s){
  void (*orig)(id,SEL)=(void(*)(id,SEL))method_getImplementation(s);
  method_setImplementation(s,imp_implementationWithBlock(^(__unsafe_unretained id me){MYBResponseSeen(me,@"send");orig(me,send);}));
 }
 Class server=NSClassFromString(@"BBServer");
 SEL handle=NSSelectorFromString(@"observer:handleResponse:withCompletion:");
 Method h=server?class_getInstanceMethod(server,handle):NULL;
 if(h){
  void (*orig)(id,SEL,id,id,id)=(void(*)(id,SEL,id,id,id))method_getImplementation(h);
  method_setImplementation(h,imp_implementationWithBlock(^(__unsafe_unretained id me,id observer,id r,id done){MYBResponseSeen(r,@"server");orig(me,handle,observer,r,done);}));
 }
}
