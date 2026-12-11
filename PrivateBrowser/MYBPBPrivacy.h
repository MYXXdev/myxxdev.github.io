#import <WebKit/WebKit.h>
// What "private" means in this app, in one place. Two independent mechanisms, because either alone is not enough:
//   1. EPHEMERAL STORAGE: every tab uses one nonpersistent WKWebsiteDataStore. Nothing is written to disk, and it is replaced on Wipe.
//   2. COOKIES OFF: a content rule (block-cookies) stops cookies being sent or stored for every request, first or third party, and a script at the start of
//      every frame removes the page's own access to cookies and to localStorage, sessionStorage, IndexedDB, Cache Storage and service workers.
// A nonpersistent store by itself still lets a site set and read cookies for the whole session, and that is not what this app promises.
// If the cookie rule cannot be built the browser refuses to load pages at all: it never browses with cookies on.
@interface MYBPBPrivacy : NSObject
+ (WKWebsiteDataStore *)dataStore;
+ (void)prepare:(void(^)(NSError *error))done;          // compiles the cookie rule once; calls back on the main queue
+ (BOOL)ready;
+ (WKWebViewConfiguration *)configuration;               // every web view, including window.open() popups and the self-test, is built from this
+ (void)wipe:(void(^)(void))done;                        // clears the store, the cookie jar, URL caches, and and releases every web view
@end
