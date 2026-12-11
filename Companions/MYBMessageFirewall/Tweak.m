// MYbloXX Message Firewall, the live hook. Blocks a text before it is ever stored or shown, inside imagent's own incoming-message handling:
// a sender on the blocked list, a keyword, or a known scam pattern makes the hook drop the message before it reaches storage (no storage, no
// notification, no badge). Every other message is untouched: the real implementation runs exactly as it always has.
//
// Two intake points, both proven on a real iPhone running iOS 16.5.1:
//   * SMS and MMS: -[SMSServiceSession _receivedSMSDictionary:requiresUpload:isBeingReplayed:] -- the readable form of the message just before
//     BlastDoor and the database. Sender under "h", parts under "k" (each with NSData "data").
//   * iMessage: -[IMDiMessageIncomingMessageHandler handleMessageWithPipeline:input:completionBlock:], with the same input object every
//     pipeline stage shares (fromIdentifier, plainTextBody, isFromMe).
// Reads only what a block decision needs and keeps nothing except the on-device Blocked Texts log (Shared/MYBBlockLog.h), which never leaves
// the phone and can be switched to omit message text.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <unistd.h>
#import <roothide.h>
#import "../../Shared/MYBFeedLive.h"
#import "../../Shared/MYBMessageFirewallList.h"
#import "../../Shared/MYBProtectionStats.h"
#import "../../Shared/MYBBlockLog.h"

static NSArray *CompiledPatterns;   // the scam detector shipped in the package, compiled once at install time -- never reparsed per message
// The rules and known phishing links the update job installed. When present they replace the packaged rules as one unit (the published rules already
// contain every packaged one). A new version is picked up on the next message by watching the files' inode and time; a file that fails to load leaves
// the previous one in place.
static NSArray *LiveRules; static NSString *LiveRulesStamp = @""; static NSData *LiveLinks; static NSString *LiveLinksStamp = @"";
static NSObject *LiveLock;
// ---- Diagnostics (build 147): counters and one-word reasons only. Never the text of a message, never a full number. Written through the same preference
// service the block list arrives by, into one.myxxdev.mybloxx.msgfirewall.diag, so it can be read from a terminal. Changes no decision.
#define MYB_MFD_DOMAIN CFSTR("one.myxxdev.mybloxx.msgfirewall.diag")
static NSObject *DiagLock; static NSMutableDictionary *DiagCounts; static __thread const char *Via = "?";
static void DiagPut(NSString *key, id value) {
    @try {
        CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, MYB_MFD_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesSynchronize(MYB_MFD_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    } @catch (NSException *e) { (void)e; }
}
static NSString *DiagNow(void) { return [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle]; }
static void DiagCount(NSString *key) {
    @synchronized (DiagLock) { NSInteger n = [DiagCounts[key] integerValue] + 1; DiagCounts[key] = @(n); DiagPut(key, @(n)); }
}
static void DiagLast(NSString *line) { DiagPut(@"last", [NSString stringWithFormat:@"%@ %@", DiagNow(), line]); }
static NSString *LiveFile(NSString *name) { return jbroot([@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR stringByAppendingPathComponent:name]]); }
static void RefreshLive(void) {
    @synchronized (LiveLock) {
        NSString *path = LiveFile(MYB_FEED_RULES_FILE), *stamp = MYBFeedStamp(path);
        if (![stamp isEqual:LiveRulesStamp]) {
            if (!stamp.length) { LiveRules = nil; LiveRulesStamp = stamp; }
            else { NSArray *compiled = MYBFeedCompileRules([NSData dataWithContentsOfFile:path], NULL); if (compiled.count) { LiveRules = compiled; LiveRulesStamp = stamp; } }
        }
        path = LiveFile(MYB_FEED_URLS_FILE); stamp = MYBFeedStamp(path);
        if (![stamp isEqual:LiveLinksStamp]) {
            if (!stamp.length) { LiveLinks = nil; LiveLinksStamp = stamp; }
            else { NSData *hashes = MYBFeedParseURLList([NSData dataWithContentsOfFile:path], NULL, NULL); if (hashes) { LiveLinks = hashes; LiveLinksStamp = stamp; } }
        }
    }
}
static id Get(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:sel]) return nil;
    @try { return [object valueForKey:name]; } @catch (NSException *e) { (void)e; return nil; }
}
// Reads the live block list fresh for every message, so a change in Settings applies to the very next text.
static BOOL ShouldBlockValues(NSString *plainText, NSArray *rawSenders, BOOL fromMe) {
    @try {
        NSString *published = MYBMFLReadPublished();
        if (!published.length) { DiagCount(@"no_list_text"); DiagLast([NSString stringWithFormat:@"%s: no list reached Messages", Via]); return NO; }
        NSMutableArray *senders = nil, *keywords = nil, *categories = nil;
        BOOL on = MYBMFParsePublished(published, &senders, &keywords, &categories);
        if (!on) { DiagCount(@"switch_off"); DiagLast([NSString stringWithFormat:@"%s: Message Filter reads as off", Via]); return NO; }
        if (fromMe) return NO;   // never touch the user's own outgoing texts
        NSString *region = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
        NSMutableArray *senderKeys = [NSMutableArray array];
        for (id raw in rawSenders) {
            if (![raw isKindOfClass:NSString.class]) continue;
            NSString *key = MYBMFSenderKey(raw, region);
            if (key.length) [senderKeys addObject:key];
        }
        // A sender the person has allowed is never blocked by any rule below -- checked first, so an Allow from the Blocked Texts log wins at once.
        NSArray *allowedKeys = MYBMFParseAllowed(published);
        for (NSString *key in senderKeys) if ([allowedKeys containsObject:key]) return NO;
        BOOL senderMatch = NO;
        for (NSString *key in senderKeys) if ([senders containsObject:key]) { senderMatch = YES; break; }
        BOOL keywordMatch = !senderMatch && MYBMFTextMatches(plainText, keywords);
        // Mikey's own bundled scam-pattern set (Shared/MYBMessageFirewallPatterns.h) -- checked last, only against whichever categories are
        // enabled, using the patterns compiled once at install time rather than reparsed here.
        RefreshLive();
        NSArray *rules; NSData *links; @synchronized (LiveLock) { rules = LiveRules ?: CompiledPatterns; links = LiveLinks; }
        BOOL patternMatch = !senderMatch && !keywordMatch && categories.count && MYBMFCompiledPatternsMatch(plainText, rules, categories);
        // A message carrying a link on the known phishing list is junk whatever it says; same switch as the scam-pattern categories.
        BOOL linkMatch = !senderMatch && !keywordMatch && !patternMatch && categories.count && MYBFeedTextHasListedURL(plainText, links);
        BOOL blocked = senderMatch || keywordMatch || patternMatch || linkMatch;
        {   // what was decided, and how big the list was; the first characters of each sender key show only its kind and region
            NSMutableString *kinds = [NSMutableString string];
            for (NSString *k in senderKeys) [kinds appendFormat:@"[%@ len%lu]", [k substringToIndex:MIN((NSUInteger)5, k.length)], (unsigned long)k.length];
            DiagCount(blocked ? @"blocked" : @"let_through");
            DiagLast([NSString stringWithFormat:@"%s: %@ (senders %lu, keywords %lu, categories %lu, allowed %lu) sender keys %@ region %@", Via,
                blocked ? (senderMatch ? @"BLOCKED sender" : (keywordMatch ? @"BLOCKED keyword" : (patternMatch ? @"BLOCKED pattern" : @"BLOCKED link"))) : @"not matched",
                (unsigned long)senders.count, (unsigned long)keywords.count, (unsigned long)categories.count, (unsigned long)allowedKeys.count, kinds, region ?: @"none"]);
        }
        if (blocked) {
            MYBPSBumpMessages();   // Protection Center's all-time counter: one bump per message actually blocked
            // The on-device Blocked Texts log: who, what it said (unless the person turned text saving off), when and why. Never leaves the phone.
            NSString *why = senderMatch ? @"sender" : (keywordMatch ? @"keyword" : (linkMatch ? @"link" : @"pattern"));
            NSString *which = nil;
            if (keywordMatch) for (NSString *kw in keywords) if (MYBMFTextMatches(plainText, @[kw])) { which = kw; break; }
            NSString *who = nil;
            for (id raw in rawSenders) if ([raw isKindOfClass:NSString.class] && [raw length]) { who = raw; break; }
            MYBBLAppend(NO, who, MYBMFParseLogBodies(published) ? plainText : nil, why, which, nil);
        }
        return blocked;
    } @catch (NSException *e) { (void)e; return NO; }
}
// Object-shaped intake (iMessage's IMTextMessagePipelineParameter): sender, text and direction all live on the input object.
static BOOL ShouldBlock(id input) {
    id fromMe = Get(input, @"isFromMe");
    BOOL mine = [fromMe isKindOfClass:NSNumber.class] && [fromMe boolValue];
    id text = Get(input, @"plainTextBody");
    NSMutableArray *senders = [NSMutableArray array];
    for (NSString *field in @[@"fromIdentifier", @"fromDisplayID"]) { id v = Get(input, field); if (v) [senders addObject:v]; }
    return ShouldBlockValues([text isKindOfClass:NSString.class] ? text : nil, senders, mine);
}
static NSString *StringFromPart(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSData.class]) return [[NSString alloc] initWithData:v encoding:NSUTF8StringEncoding];
    return nil;
}
// A hook is installed only when the live method has exactly the shape this code was written against (return type and argument count).
static Method CheckedMethod(Class cls, SEL sel, char returnType, int arguments) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NULL;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || enc[0] != returnType || (int)method_getNumberOfArguments(m) != arguments) return NULL;
    return m;
}
static BOOL HookHandleMessage(Class cls, SEL sel) {
    Method m = CheckedMethod(cls, sel, 'v', 5);
    if (!m) return NO;
    IMP orig = method_getImplementation(m);
    // The completion block is handed back untouched to imagent's own implementation; a dropped message never calls through or invokes it.
    IMP replacement = imp_implementationWithBlock(^void(id self_, id pipeline, id input, id completionBlock) {
        DiagCount(@"imessage_calls"); Via = "iMessage";
        @try { if (ShouldBlock(input)) return; } @catch (NSException *e) { (void)e; }
        ((void (*)(id, SEL, id, id, id))orig)(self_, sel, pipeline, input, completionBlock);
    });
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    return YES;
}
static BOOL HookSMSDictionary(Class cls, SEL sel) {
    Method m = CheckedMethod(cls, sel, 'v', 5);
    if (!m) return NO;
    IMP orig = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(^void(id self_, id dict, BOOL requiresUpload, BOOL replayed) {
        DiagCount(@"sms_calls"); Via = "SMS";
        @try {
            if ([dict isKindOfClass:NSDictionary.class]) {
                NSMutableArray *senders = [NSMutableArray array];
                id h = dict[@"h"];
                if ([h isKindOfClass:NSString.class]) [senders addObject:h];
                else if ([h isKindOfClass:NSNumber.class]) [senders addObject:[h stringValue]];
                NSMutableArray *pieces = [NSMutableArray array];
                id parts = dict[@"k"];
                if ([parts isKindOfClass:NSArray.class]) {
                    for (id part in (NSArray *)parts) {
                        if (![part isKindOfClass:NSDictionary.class]) continue;
                        NSString *piece = StringFromPart(part[@"data"]);
                        if (piece.length) [pieces addObject:piece];
                    }
                }
                if (ShouldBlockValues([pieces componentsJoinedByString:@"\n"], senders, NO)) return;
            }
        } @catch (NSException *e) { (void)e; }
        ((void (*)(id, SEL, id, BOOL, BOOL))orig)(self_, sel, dict, requiresUpload, replayed);
    });
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    return YES;
}
// Observe-only: counts texts reaching storage per service name, so the diagnostics show which door a message used. Passes everything straight through.
static BOOL HookStoreObserver(Class cls, SEL sel) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || (enc[0] != 'B' && enc[0] != 'c') || method_getNumberOfArguments(m) != 4) return NO;
    IMP orig = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(^BOOL(id self_, id message, id service) {
        @try {
            NSString *name = [service isKindOfClass:NSString.class] ? service : (service ? NSStringFromClass([service class]) : @"nil");
            { id n = Get(service, @"name"); if ([n isKindOfClass:NSString.class]) name = n; }
            DiagCount([@"stored_" stringByAppendingString:[name substringToIndex:MIN((NSUInteger)24, name.length)]]);
        } @catch (NSException *e) { (void)e; }
        return ((BOOL (*)(id, SEL, id, id))orig)(self_, sel, message, service);
    });
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    return YES;
}
// imagent loads some of these classes lazily, so installation retries a few times.
static void InstallHook(int attempt) {
    static BOOL imessageDone = NO, smsDone = NO, storeDone = NO;
    Class im = NSClassFromString(@"IMDiMessageIncomingMessageHandler");
    Class sms = NSClassFromString(@"SMSServiceSession");
    if (!imessageDone && im) imessageDone = HookHandleMessage(im, NSSelectorFromString(@"handleMessageWithPipeline:input:completionBlock:"));
    if (!smsDone && sms) smsDone = HookSMSDictionary(sms, NSSelectorFromString(@"_receivedSMSDictionary:requiresUpload:isBeingReplayed:"));
    Class store = NSClassFromString(@"IMDMessageStore");
    if (!storeDone && store) storeDone = HookStoreObserver(store, NSSelectorFromString(@"canStoreMessage:onService:"));
    DiagPut(@"hooks", [NSString stringWithFormat:@"attempt %d: imessage class %@ hooked %@, sms class %@ hooked %@, store class %@ observed %@", attempt,
        im ? @"found" : @"missing", imessageDone ? @"yes" : @"no", sms ? @"found" : @"missing", smsDone ? @"yes" : @"no", store ? @"found" : @"missing", storeDone ? @"yes" : @"no"]);
    if ((!imessageDone || !smsDone) && attempt < 6) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ InstallHook(attempt + 1); });
}
__attribute__((constructor)) static void Start(void) {
    if (![NSProcessInfo.processInfo.processName isEqualToString:@"imagent"]) return;
    LiveLock = [NSObject new]; DiagLock = [NSObject new]; DiagCounts = [NSMutableDictionary dictionary];
    DiagPut(@"started", [NSString stringWithFormat:@"%@ pid %d in %@", DiagNow(), getpid(), NSProcessInfo.processInfo.processName]);
    @try { CompiledPatterns = MYBMFCompileBundledPatterns(); } @catch (NSException *e) { (void)e; CompiledPatterns = [NSArray array]; }
    InstallHook(0);
}
