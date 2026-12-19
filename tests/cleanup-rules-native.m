// Focused check of Shared/MBXCleanupRules.h: narrow selectors, validated updates with a last-working fallback, per-site exceptions, pause (GNU runtime friendly).
#import "../Shared/MBXCleanupRules.h"
static int fails=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL %s\n",m);fails++;}}while(0)
static NSDictionary *Cfg(BOOL cookies,BOOL app,BOOL chat,BOOL news){return [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:cookies],@"CleanupCookies",[NSNumber numberWithBool:app],@"CleanupOpenInApp",[NSNumber numberWithBool:chat],@"CleanupChat",[NSNumber numberWithBool:news],@"CleanupNewsletter",nil];}
int main(void){@autoreleasepool{
 NSDictionary *rules=MBXCleanupDefaultRules();
 for(NSString *cat in MBXCleanupCategories())for(NSString *s in [rules objectForKey:cat])CHECK(MBXCleanupSelectorOK(s),"every built-in selector passes the validator");
 CHECK(!MBXCleanupSelectorOK(@"body")==NO&&MBXCleanupSelectorOK(@"div.banner"),"plain element selectors are accepted");
 CHECK(!MBXCleanupSelectorOK(@"a{color:red}")&&!MBXCleanupSelectorOK(@".x;.y")&&!MBXCleanupSelectorOK(@"\\3a")&&!MBXCleanupSelectorOK(@"@import")&&!MBXCleanupSelectorOK(@"."),"selectors that could break out of a rule are refused");
 CHECK(MBXCleanupRuleJSON(rules,Cfg(NO,NO,NO,NO),1)==nil,"nothing is applied until a category is switched on");
 NSString *json=MBXCleanupRuleJSON(rules,Cfg(YES,NO,NO,NO),1);
 CHECK(json&&[json containsString:@"css-display-none"]&&[json containsString:@"onetrust"]&&![json containsString:@"smartbanner"],"only the switched-on category is in the rule");
 CHECK(![json containsString:@"click"]&&![json containsString:@"accept"],"nothing clicks or accepts anything");
 id parsed=[NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];CHECK([parsed isKindOfClass:NSArray.class]&&[parsed count]==1,"the rule list is valid JSON with one rule");
 NSMutableDictionary *withEx=[Cfg(YES,YES,NO,NO) mutableCopy];[withEx setObject:[NSArray arrayWithObjects:@"https://www.Bank.example/login?x=1",@"shop.example.org",@"nonsense",nil] forKey:@"CleanupExceptions"];
 NSString *ex=MBXCleanupRuleJSON(rules,withEx,1);CHECK([ex containsString:@"unless-domain"]&&[ex containsString:@"*bank.example"]&&[ex containsString:@"*shop.example.org"]&&![ex containsString:@"nonsense"],"exceptions skip the site and its subdomains; junk is dropped");
 NSMutableDictionary *paused=[Cfg(YES,YES,YES,YES) mutableCopy];[paused setObject:[NSNumber numberWithDouble:500] forKey:@"CleanupPausedUntil"];
 CHECK(MBXCleanupRuleJSON(rules,paused,100)==nil&&MBXCleanupRuleJSON(rules,paused,600)!=nil,"pause turns cleanup off until its time ends");
 CHECK([MBXCleanupHost(@"https://WWW.Example.com/a?b=1#c")isEqual:@"example.com"]&&MBXCleanupHost(@"not a host")==nil&&MBXCleanupHost(@"localhost")==nil,"hosts are normalized and junk is refused");
 // validated updates
 NSString *dir=@"/tmp/mybloxx-cleanup-test";[NSFileManager.defaultManager removeItemAtPath:dir error:NULL];[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
 NSString *update=[dir stringByAppendingPathComponent:@"rules.json"],*good=[dir stringByAppendingPathComponent:@"good.json"];NSString *src=nil;
 CHECK([MBXCleanupLoad(update,good,&src) isEqual:rules]&&[src isEqualToString:@"built-in"],"no update: built-in rules");
 [@"{\"categories\":{\"cookies\":[\"#only-this\"]}}" writeToFile:update atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 NSDictionary *got=MBXCleanupLoad(update,good,&src);CHECK([[got objectForKey:@"cookies"] isEqual:[NSArray arrayWithObject:@"#only-this"]]&&[src isEqualToString:@"update"],"a valid update is used");
 [@"{\"categories\":{\"cookies\":[\"a{x:y}\"]}}" writeToFile:update atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 got=MBXCleanupLoad(update,good,&src);CHECK([[got objectForKey:@"cookies"] isEqual:[NSArray arrayWithObject:@"#only-this"]]&&[src isEqualToString:@"last-working"],"a bad update keeps the last working set");
 [@"not json at all" writeToFile:update atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 got=MBXCleanupLoad(update,good,&src);CHECK([src isEqualToString:@"last-working"],"unreadable update keeps the last working set");
 [NSFileManager.defaultManager removeItemAtPath:good error:NULL];got=MBXCleanupLoad(update,good,&src);CHECK([got isEqual:rules]&&[src isEqualToString:@"built-in"],"bad update with nothing remembered falls back to built-in");
 [@"{\"categories\":{\"evil\":[\"#x\"]}}" writeToFile:update atomically:YES encoding:NSUTF8StringEncoding error:NULL];CHECK(MBXCleanupValidate([NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:update] options:0 error:NULL])==nil,"unknown categories are refused");
 if(fails){fprintf(stderr,"%d failed\n",fails);return 1;}puts("cleanup-rules-native ok");return 0;}}
