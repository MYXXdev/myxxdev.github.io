#import "MYBPBPrivacy.h"

static WKWebsiteDataStore *Store;
static WKContentRuleList *CookieRule;

// Runs before any page script, in every frame. The page sees a browser with cookies and site storage switched off, the same thing Safari shows when "Block All
// Cookies" is on: reads are empty, writes are ignored or refused. This is the second layer; the content rule is the one that stops the network traffic.
static NSString *const GuardScript =
@"(function(){'use strict';"
"function deny(){throw new DOMException('The operation is insecure.','SecurityError');}"
"function def(o,k,g){try{Object.defineProperty(o,k,{get:g,configurable:false});}catch(e){}}"
"try{Object.defineProperty(Document.prototype,'cookie',{get:function(){return '';},set:function(v){},configurable:false});}catch(e){}"
"def(window,'localStorage',deny);def(window,'sessionStorage',deny);"
"def(window,'indexedDB',function(){return undefined;});def(window,'caches',function(){return undefined;});"
"try{def(Navigator.prototype,'serviceWorker',function(){return undefined;});}catch(e){}"
"try{if(window.openDatabase)window.openDatabase=undefined;}catch(e){}"
"})();";

@implementation MYBPBPrivacy
+ (WKWebsiteDataStore *)dataStore{static dispatch_once_t once;dispatch_once(&once,^{Store=[WKWebsiteDataStore nonPersistentDataStore];});return Store;}
+ (BOOL)ready{return CookieRule!=nil;}
+ (void)prepare:(void(^)(NSError *))done{
 if(CookieRule){dispatch_async(dispatch_get_main_queue(),^{done(nil);});return;}
 // The compiled rule list is stored in a throwaway folder that is emptied at launch. It holds one rule and no browsing data.
 NSURL *dir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"rules"] isDirectory:YES];
 [NSFileManager.defaultManager removeItemAtURL:dir error:NULL];
 WKContentRuleListStore *store=[WKContentRuleListStore storeWithURL:dir];
 NSString *json=@"[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block-cookies\"}}]";
 [store compileContentRuleListForIdentifier:@"mybpb-block-cookies" encodedContentRuleList:json completionHandler:^(WKContentRuleList *list,NSError *error){
  dispatch_async(dispatch_get_main_queue(),^{if(list)CookieRule=list;done(list?nil:(error?:[NSError errorWithDomain:@"MYBPB" code:1 userInfo:nil]));});
 }];
}
+ (WKWebViewConfiguration *)configuration{
 WKWebViewConfiguration *config=[WKWebViewConfiguration new];
 config.websiteDataStore=[self dataStore];
 config.allowsInlineMediaPlayback=YES;config.allowsAirPlayForMediaPlayback=NO;config.allowsPictureInPictureMediaPlayback=NO;
 config.suppressesIncrementalRendering=NO;config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAll;
 if(CookieRule)[config.userContentController addContentRuleList:CookieRule];
 WKUserScript *script=[[WKUserScript alloc] initWithSource:GuardScript injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];
 [config.userContentController addUserScript:script];
 return config;
}
+ (void)wipe:(void(^)(void))done{
 WKWebsiteDataStore *store=[self dataStore];
 NSSet *types=WKWebsiteDataStore.allWebsiteDataTypes;
 [NSURLCache.sharedURLCache removeAllCachedResponses];
 [store removeDataOfTypes:types modifiedSince:NSDate.distantPast completionHandler:^{
  [store fetchDataRecordsOfTypes:types completionHandler:^(NSArray<WKWebsiteDataRecord *> *records){
   void(^finish)(void)=^{dispatch_async(dispatch_get_main_queue(),^{if(done)done();});};
   if(!records.count){finish();return;}
   [store removeDataOfTypes:types forDataRecords:records completionHandler:finish];
  }];
 }];
}
@end
