#import "MYBPBProbe.h"
#import "MYBPBPrivacy.h"
#import <WebKit/WebKit.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>

// ---- the loopback server --------------------------------------------------------------------------------------------------------------------
// Records, for every request, the path, the Host and the Cookie header it received. Sets a cookie from a header on /set, and from a third-party host on /pix.
@interface MYBPBServer : NSObject
@property(nonatomic,readonly) int port;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *seen;   // {path, host, cookie}
- (BOOL)start;
- (void)stop;
- (NSArray<NSDictionary *> *)requestsForPath:(NSString *)path;
@end
@implementation MYBPBServer{int _fd;dispatch_queue_t _queue;dispatch_source_t _source;}
- (instancetype)init{if((self=[super init])){_seen=[NSMutableArray array];_queue=dispatch_queue_create("mybpb.probe",DISPATCH_QUEUE_CONCURRENT);}return self;}
- (BOOL)start{
 _fd=socket(AF_INET,SOCK_STREAM,0);if(_fd<0)return NO;
 int on=1;setsockopt(_fd,SOL_SOCKET,SO_REUSEADDR,&on,sizeof on);
 struct sockaddr_in addr;memset(&addr,0,sizeof addr);addr.sin_family=AF_INET;addr.sin_len=sizeof addr;addr.sin_addr.s_addr=htonl(INADDR_LOOPBACK);addr.sin_port=0;
 if(bind(_fd,(struct sockaddr *)&addr,sizeof addr)!=0||listen(_fd,16)!=0){close(_fd);return NO;}
 socklen_t len=sizeof addr;getsockname(_fd,(struct sockaddr *)&addr,&len);_port=ntohs(addr.sin_port);
 _source=dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,(uintptr_t)_fd,0,_queue);
 __weak typeof(self) weak=self;int listener=_fd;
 dispatch_source_set_event_handler(_source,^{int c=accept(listener,NULL,NULL);if(c<0)return;typeof(self) me=weak;if(!me){close(c);return;}dispatch_async(me->_queue,^{[me serve:c];});});
 dispatch_resume(_source);return YES;
}
- (void)stop{if(_source){dispatch_source_cancel(_source);_source=nil;}if(_fd>0){close(_fd);_fd=0;}}
- (NSArray<NSDictionary *> *)requestsForPath:(NSString *)path{
 @synchronized(self){NSMutableArray *out=[NSMutableArray array];for(NSDictionary *r in _seen)if([r[@"path"] isEqual:path])[out addObject:r];return out;}
}
- (void)serve:(int)c{
 char buffer[8192];ssize_t n=recv(c,buffer,sizeof buffer-1,0);if(n<=0){close(c);return;}buffer[n]=0;
 NSString *request=[NSString stringWithUTF8String:buffer]?:@"";
 NSArray *lines=[request componentsSeparatedByString:@"\r\n"];
 NSArray *first=[lines.firstObject componentsSeparatedByString:@" "];NSString *path=first.count>1?first[1]:@"/";
 NSRange q=[path rangeOfString:@"?"];if(q.location!=NSNotFound)path=[path substringToIndex:q.location];
 NSString *host=@"",*cookie=@"";
 for(NSString *line in lines){
  NSString *lower=line.lowercaseString;
  if([lower hasPrefix:@"host:"])host=[[line substringFromIndex:5] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  if([lower hasPrefix:@"cookie:"])cookie=[[line substringFromIndex:7] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
 }
 @synchronized(self){[_seen addObject:@{@"path":path,@"host":host,@"cookie":cookie}];}
 NSString *body,*type=@"text/html; charset=utf-8",*extra=@"";
 if([path isEqual:@"/set"]){
  extra=@"Set-Cookie: probe_first=header; Path=/; Max-Age=3600\r\n";
  body=[NSString stringWithFormat:@"<html><body>set<img src='http://localhost:%d/pix'><script>try{document.cookie='probe_js=1; path=/; max-age=3600';}catch(e){}try{localStorage.setItem('p','1');}catch(e){}try{sessionStorage.setItem('p','1');}catch(e){}try{indexedDB.open('p');}catch(e){}try{caches.open('p');}catch(e){}</script></body></html>",_port];
 }else if([path isEqual:@"/pix"]){
  extra=@"Set-Cookie: probe_third=header; Path=/; Max-Age=3600\r\n";type=@"image/gif";body=@"GIF89a";
 }else if([path isEqual:@"/embed"]){
  body=[NSString stringWithFormat:@"<html><body>embed<img src='http://localhost:%d/pix'></body></html>",_port];
 }else{body=@"<html><body>echo</body></html>";}
 NSData *payload=[body dataUsingEncoding:NSUTF8StringEncoding];
 NSString *head=[NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: %@\r\nContent-Length: %lu\r\nCache-Control: no-store\r\n%@Connection: close\r\n\r\n",type,(unsigned long)payload.length,extra];
 NSData *h=[head dataUsingEncoding:NSUTF8StringEncoding];send(c,h.bytes,h.length,0);send(c,payload.bytes,payload.length,0);close(c);
}
@end

// ---- the checks -------------------------------------------------------------------------------------------------------------------------------
@interface MYBPBRun : NSObject <WKNavigationDelegate>
@property(nonatomic,strong) MYBPBServer *server;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *results;
@property(nonatomic,copy) void(^progress)(NSArray<NSDictionary *> *,BOOL);
@property(nonatomic,strong) WKWebView *view;
@property(nonatomic,copy) void(^loaded)(void);
@property(nonatomic,strong) UIWindow *host;
@end
static MYBPBRun *Current;

@implementation MYBPBRun
- (void)add:(NSString *)title status:(NSString *)status detail:(NSString *)detail{
 [self.results addObject:@{@"title":title,@"status":status,@"detail":detail?:@""}];
 if(self.progress)self.progress([self.results copy],NO);
}
- (void)check:(NSString *)title ok:(BOOL)ok pass:(NSString *)pass fail:(NSString *)fail{[self add:title status:ok?@"pass":@"fail" detail:ok?pass:fail];}
- (WKWebView *)freshView{
 WKWebView *v=[[WKWebView alloc] initWithFrame:CGRectMake(0,0,320,480) configuration:[MYBPBPrivacy configuration]];v.navigationDelegate=self;
 // A web view that is not on screen may not load; a tiny off-screen window keeps it alive without showing anything.
 if(!self.host){self.host=[[UIWindow alloc] initWithFrame:CGRectMake(-400,-600,320,480)];self.host.windowLevel=UIWindowLevelNormal-1;self.host.rootViewController=[UIViewController new];self.host.hidden=NO;}
 [self.host.rootViewController.view addSubview:v];return v;
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation{(void)webView;(void)navigation;void(^l)(void)=self.loaded;self.loaded=nil;if(l)l();}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error{(void)webView;(void)navigation;(void)error;void(^l)(void)=self.loaded;self.loaded=nil;if(l)l();}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error{(void)webView;(void)navigation;(void)error;void(^l)(void)=self.loaded;self.loaded=nil;if(l)l();}
- (void)load:(NSString *)path in:(WKWebView *)view host:(NSString *)host then:(void(^)(void))next{
 self.loaded=next;
 NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%d%@",host,self.server.port,path]];
 [view loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8]];
 // A page that never finishes must not hang the whole check.
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{void(^l)(void)=self.loaded;if(l&&self.loaded==l){self.loaded=nil;l();}});
}
- (void)js:(NSString *)source in:(WKWebView *)view then:(void(^)(id))next{
 [view evaluateJavaScript:source completionHandler:^(id value,NSError *error){(void)error;next(value);}];
}
- (void)finish{
 [self.server stop];
 [self.view removeFromSuperview];self.view=nil;self.host.hidden=YES;self.host=nil;
 if(self.progress)self.progress([self.results copy],YES);
 Current=nil;
}
- (BOOL)anyCookie:(NSArray *)requests{for(NSDictionary *r in requests)if([r[@"cookie"] length])return YES;return NO;}
- (void)start{
 self.results=[NSMutableArray array];self.server=[MYBPBServer new];
 if(![MYBPBPrivacy ready]){[self add:@"Cookie blocking" status:@"fail" detail:@"The cookie rule is not loaded, so the browser would not load pages."];[self finish];return;}
 if(![self.server start]){[self add:@"Test server" status:@"fail" detail:@"Could not start the local test server, so nothing could be checked."];[self finish];return;}
 [MYBPBPrivacy wipe:^{[self stepSet];}];
}
// 1. A page that sets cookies (by header, by script, and from another host) and tries every kind of site storage.
- (void)stepSet{
 self.view=[self freshView];
 [self load:@"/set" in:self.view host:@"127.0.0.1" then:^{
  [self js:@"(function(){var r={};try{r.cookie=document.cookie;}catch(e){r.cookie='ERR';}"
   "try{localStorage.setItem('a','1');r.local='writable';}catch(e){r.local='blocked';}"
   "try{sessionStorage.setItem('a','1');r.session='writable';}catch(e){r.session='blocked';}"
   "r.idb=(typeof indexedDB==='undefined')?'blocked':'present';r.cache=(typeof caches==='undefined')?'blocked':'present';"
   "r.sw=(navigator.serviceWorker===undefined)?'blocked':'present';return JSON.stringify(r);})()" in:self.view then:^(id value){
   NSDictionary *r=[NSJSONSerialization JSONObjectWithData:[[value description] dataUsingEncoding:NSUTF8StringEncoding]?:NSData.data options:0 error:NULL]?:@{};
   [self check:@"Page cannot read or set cookies" ok:[r[@"cookie"] isEqual:@""] pass:@"document.cookie stays empty, even after the page tried to set one." fail:@"The page can see a cookie in script."];
   [self check:@"localStorage disabled" ok:[r[@"local"] isEqual:@"blocked"] pass:@"Reading or writing it is refused." fail:@"A page can write to localStorage."];
   [self check:@"sessionStorage disabled" ok:[r[@"session"] isEqual:@"blocked"] pass:@"Reading or writing it is refused." fail:@"A page can write to sessionStorage."];
   [self check:@"IndexedDB disabled" ok:[r[@"idb"] isEqual:@"blocked"] pass:@"Not available to pages." fail:@"IndexedDB is available to pages."];
   [self check:@"Cache Storage disabled" ok:[r[@"cache"] isEqual:@"blocked"] pass:@"Not available to pages." fail:@"Cache Storage is available to pages."];
   [self check:@"Service workers disabled" ok:[r[@"sw"] isEqual:@"blocked"] pass:@"Not available to pages. (iOS 16.5 only allows them for app-bound domains anyway.)" fail:@"Service workers are available to pages."];
   [self stepReload];
  }];
 }];
}
// 2. What the SERVER receives on a reload, in a new load, and in a second tab.
- (void)stepReload{
 [self load:@"/echo" in:self.view host:@"127.0.0.1" then:^{
  NSArray *echo=[self.server requestsForPath:@"/echo"];
  [self check:@"No cookie sent after navigating" ok:echo.count&&![self anyCookie:echo] pass:@"The server saw no Cookie header on the next request." fail:echo.count?@"The server received a Cookie header that this app should not store.":@"The test page did not load, so this could not be judged."];
  [self.view reload];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
   NSArray *again=[self.server requestsForPath:@"/echo"];
   [self check:@"No cookie sent after reload" ok:again.count>=2&&![self anyCookie:again] pass:@"The server saw no Cookie header after a reload." fail:again.count>=2?@"A Cookie header was sent after a reload.":@"The reload did not reach the server, so this could not be judged."];
   [self stepSecondTab];
  });
 }];
}
- (void)stepSecondTab{
 WKWebView *second=[self freshView];
 [self load:@"/echo" in:second host:@"127.0.0.1" then:^{
  NSArray *echo=[self.server requestsForPath:@"/echo"];
  [self check:@"No cookie shared with a second tab" ok:echo.count>=3&&![self anyCookie:echo] pass:@"A second tab sent no cookie either." fail:@"A Cookie header reached the server from a second tab."];
  [second removeFromSuperview];[self stepThirdParty];
 }];
}
// 3. A third-party host (localhost, while the page is on 127.0.0.1) tries to set a cookie; a later page that embeds it must not send it back.
- (void)stepThirdParty{
 [self load:@"/embed" in:self.view host:@"127.0.0.1" then:^{
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1*NSEC_PER_SEC),dispatch_get_main_queue(),^{
   NSArray *pix=[self.server requestsForPath:@"/pix"];
   [self check:@"No third-party cookie sent back" ok:pix.count>=2&&![self anyCookie:pix] pass:@"The embedded third-party request carried no cookie, although it set one earlier." fail:pix.count>=2?@"A third-party Cookie header reached the server.":@"The embedded request did not run, so this could not be judged."];
   [self stepStore];
  });
 }];
}
// 4. What WebKit itself is holding: the cookie jar and the stored site data.
- (void)stepStore{
 WKWebsiteDataStore *store=MYBPBPrivacy.dataStore;
 [store.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies){
  [self check:@"Cookie jar is empty" ok:cookies.count==0 pass:@"WebKit holds no cookies." fail:[NSString stringWithFormat:@"WebKit is holding %lu cookie%@.",(unsigned long)cookies.count,cookies.count==1?@"":@"s"]];
  NSSet *durable=[NSSet setWithObjects:WKWebsiteDataTypeCookies,WKWebsiteDataTypeLocalStorage,WKWebsiteDataTypeSessionStorage,WKWebsiteDataTypeIndexedDBDatabases,WKWebsiteDataTypeWebSQLDatabases,WKWebsiteDataTypeOfflineWebApplicationCache,WKWebsiteDataTypeFetchCache,WKWebsiteDataTypeServiceWorkerRegistrations,WKWebsiteDataTypeDiskCache,nil];
  [store fetchDataRecordsOfTypes:durable completionHandler:^(NSArray<WKWebsiteDataRecord *> *records){
   [self check:@"No stored site data" ok:records.count==0 pass:@"No cookies, local or session storage, databases, offline caches, service workers or disk cache are stored." fail:[NSString stringWithFormat:@"%lu site%@ left stored data.",(unsigned long)records.count,records.count==1?@" has":@"s have"]];
   [self stepWipe];
  }];
 }];
}
// 5. Wipe Everything: nothing remains, and the next request is clean.
- (void)stepWipe{
 [MYBPBPrivacy wipe:^{
  [MYBPBPrivacy.dataStore fetchDataRecordsOfTypes:WKWebsiteDataStore.allWebsiteDataTypes completionHandler:^(NSArray<WKWebsiteDataRecord *> *records){
   [self check:@"Wipe Everything leaves nothing" ok:records.count==0 pass:@"Every kind of website data is gone." fail:[NSString stringWithFormat:@"%lu record%@ remained after the wipe.",(unsigned long)records.count,records.count==1?@"":@"s"]];
   [self add:@"Still true after quitting and reopening" status:@"info" detail:@"Nothing is written to disk, so a quit or relaunch starts empty. Check it by hand: quit the app, reopen it, and run this check again."];
   [self add:@"Not changed by this app" status:@"info" detail:@"iOS keeps its own copies of two things no app can switch off: the keyboard may learn words you type, and DNS lookups are cached by the system for a short time. Neither stores page content."];
   [self finish];
  }];
 }];
}
@end

@implementation MYBPBProbe
+ (void)runWithProgress:(void(^)(NSArray<NSDictionary *> *,BOOL))progress{
 if(Current){return;}
 MYBPBRun *run=[MYBPBRun new];run.progress=progress;Current=run;[run start];
}
@end
