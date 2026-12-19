#pragma once
// Shared time source for expiring permissions (Shield grants and temporary website exceptions).
// A timed record stores the boot session plus BOTH a wall-clock and a monotonic deadline. It is live only
// in the boot session that created it and only while both clocks agree it is unexpired, so changing the
// system clock can shorten a record but never extend it, and nothing timed survives a reboot.
#import <Foundation/Foundation.h>
#import <sys/sysctl.h>
#import <time.h>
#ifdef MBX_SHIELD_TESTING
extern double gMBXShieldWall,gMBXShieldMono;extern NSString *gMBXShieldBoot;
#endif
static inline double MBXShieldWall(void){
#ifdef MBX_SHIELD_TESTING
 if(gMBXShieldWall>0)return gMBXShieldWall;
#endif
 return NSDate.date.timeIntervalSince1970;
}
static inline double MBXShieldMono(void){
#ifdef MBX_SHIELD_TESTING
 if(gMBXShieldMono>0)return gMBXShieldMono;
#endif
 struct timespec ts;clock_gettime(CLOCK_MONOTONIC_RAW,&ts);return (double)ts.tv_sec+(double)ts.tv_nsec/1e9;
}
static inline NSString *MBXShieldBoot(void){
#ifdef MBX_SHIELD_TESTING
 if(gMBXShieldBoot)return gMBXShieldBoot;
#endif
 char buffer[64]={0};size_t size=sizeof(buffer);if(sysctlbyname("kern.bootsessionuuid",buffer,&size,NULL,0)==0&&buffer[0])return [NSString stringWithUTF8String:buffer];
 struct timeval boot;size=sizeof(boot);int mib[2]={CTL_KERN,KERN_BOOTTIME};if(sysctl(mib,2,&boot,&size,NULL,0)==0)return [NSString stringWithFormat:@"boot-%ld",(long)boot.tv_sec];
 return @"unknown";
}
static inline void MBXClockStamp(NSMutableDictionary *record,double seconds){record[@"boot"]=MBXShieldBoot();record[@"wallExpiry"]=@(MBXShieldWall()+seconds);record[@"monoExpiry"]=@(MBXShieldMono()+seconds);}
static inline BOOL MBXClockLive(NSDictionary *record){
 if(![record[@"boot"] isEqual:MBXShieldBoot()])return NO;double wall=[record[@"wallExpiry"] doubleValue],mono=[record[@"monoExpiry"] doubleValue];
 if(wall<=0||mono<=0)return NO;return MBXShieldWall()<wall&&MBXShieldMono()<mono;
}
