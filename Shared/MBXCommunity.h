#pragma once
// Community spam reports. A number the person blocks is shared (only the number and a random install code), and numbers that enough different
// people reported come back as one plain list. One switch turns both directions off.
#import <Foundation/Foundation.h>
#import <roothide.h>
#define MBX_COMMUNITY_URL @"https://mybloxx.myxxdev.workers.dev"
static inline NSString *MBXCommunityPath(NSString *name){return jbroot([@"/var/mobile/Library/MYbloXXOne/" stringByAppendingString:name]);}
static inline BOOL MBXCommunityOn(void){return ![NSFileManager.defaultManager fileExistsAtPath:MBXCommunityPath(@"CommunityReportingOff")];}
static inline void MBXCommunitySetOn(BOOL on){
 NSString *flag=MBXCommunityPath(@"CommunityReportingOff");
 if(on)[NSFileManager.defaultManager removeItemAtPath:flag error:NULL];
 else [@"1" writeToFile:flag atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static inline BOOL MBXCommunityNumberOK(NSString *number){
 if(![number isKindOfClass:NSString.class]||number.length<8||number.length>16||![number hasPrefix:@"+"])return NO;
 for(NSUInteger i=1;i<number.length;i++){unichar c=[number characterAtIndex:i];if(c<'0'||c>'9')return NO;}
 return [number characterAtIndex:1]!='0';
}
// A random code made once on this phone. It is never tied to the person, the phone number or the device.
static inline NSString *MBXCommunityInstallID(void){
 NSString *file=MBXCommunityPath(@"CommunityID");
 NSString *code=[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL];
 if(code.length>=16&&code.length<=64)return code;
 code=NSUUID.UUID.UUIDString;[code writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 return code;
}
// path is @"/report" or @"/notspam". Quietly does nothing when sharing is off, the number is not valid or the phone is offline.
static inline void MBXCommunitySend(NSString *path,NSString *number){
 if(!MBXCommunityOn()||!MBXCommunityNumberOK(number))return;
 NSString *key=[NSString stringWithContentsOfFile:jbroot(@"/usr/share/mybloxx-one/private-seed/community.key") encoding:NSUTF8StringEncoding error:NULL];
 key=[key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!key.length)return;
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:[MBX_COMMUNITY_URL stringByAppendingString:path]] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 request.HTTPMethod=@"POST";[request setValue:@"application/json" forHTTPHeaderField:@"content-type"];[request setValue:key forHTTPHeaderField:@"x-key"];
 request.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"n":number,@"id":MBXCommunityInstallID()} options:0 error:NULL];
 [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){(void)data;(void)response;(void)error;}] resume];
}
// The numbers that enough different people reported, read from the list the update check downloads. Re-read only when the file changes.
static inline NSSet<NSString *> *MBXCommunityConfirmed(void){
 static NSSet *cached;static NSDate *stamp;static NSObject *lock;static dispatch_once_t once;
 dispatch_once(&once,^{lock=[NSObject new];});
 @synchronized(lock){
  NSString *file=MBXCommunityPath(@"CommunityConfirmed.txt");
  NSDate *now=[[NSFileManager.defaultManager attributesOfItemAtPath:file error:NULL] fileModificationDate];
  if(!now){cached=nil;stamp=nil;return [NSSet set];}
  if(!cached||![stamp isEqual:now]){
   NSString *text=[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL]?:@"";
   NSMutableSet *set=[NSMutableSet set];
   for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet])if(MBXCommunityNumberOK(line))[set addObject:line];
   cached=set;stamp=now;
  }
  return cached;
 }
}
