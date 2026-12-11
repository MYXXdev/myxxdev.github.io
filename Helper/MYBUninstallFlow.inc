// Removal, step one: ask what to do, then put every private item back where it came from. prerm runs these as root BEFORE anything is
// deleted. Nothing here removes a file. Photos and Messages are the only apps that can give private items back, so this opens each one
// for a moment (through the SpringBoard part of MYbloXX® One.) and waits until it reports that it is finished.
#include <notify.h>
// The question is shown by the SpringBoard part of MYbloXX® One. (it can put a proper alert on screen, a root tool cannot). Everything is
// passed by Darwin notifications: ask.<step> goes to SpringBoard, shown is its "I am showing it", answer.<n> says which button was tapped.
// 0, 1, 2 = the first, second or third button. -1 = nobody answered (SpringBoard did not show it, no answer in time).
static int MYBAlert(const char *step,double timeout){
 enum{kAnswers=4,kTokens=5};   // answers 0-3, then "shown"
 int tokens[kTokens];char name[128];
 for(int i=0;i<kTokens;i++){
  if(i<kAnswers)snprintf(name,sizeof name,"one.myxxdev.mybloxx.uninstall.answer.%d",i);else snprintf(name,sizeof name,"one.myxxdev.mybloxx.uninstall.shown");
  if(notify_register_check(name,&tokens[i])!=NOTIFY_STATUS_OK){for(int j=0;j<i;j++)notify_cancel(tokens[j]);return -1;}
  int first=0;notify_check(tokens[i],&first);   // the first check after registering always reports a change: discard it
 }
 snprintf(name,sizeof name,"one.myxxdev.mybloxx.uninstall.ask.%s",step);notify_post(name);
 NSDate *start=NSDate.date;int answer=-1;BOOL shown=NO;
 while(answer<0){
  for(int i=0;i<kTokens;i++){int changed=0;if(notify_check(tokens[i],&changed)==NOTIFY_STATUS_OK&&changed){if(i<kAnswers){answer=i;break;}shown=YES;}}
  if(answer>=0)break;
  double waited=-[start timeIntervalSinceNow];
  if((!shown&&waited>6)||waited>timeout)break;   // not showing after 6 s: nobody is there to ask
  [NSThread sleepForTimeInterval:.2];
 }
 for(int i=0;i<kTokens;i++)notify_cancel(tokens[i]);
 return answer;
}
// Prints one word for prerm: cancel | keep | wipe-keep | wipe-all | auto (nobody to ask: put items back, keep everything else), with ":export"
// added when the person chose to save the private photos to Files as a ZIP instead of putting them back in Photos.
static int MYBUninstallAskMain(BOOL incomplete){
 if(incomplete){
  int answer=MYBAlert("incomplete",300);
  puts(answer==0?"cancel":"keep");fflush(stdout);return 0;   // Cancel removal stops here; Remove anyway (or nobody answered) carries on and wipes nothing
 }
 for(;;){
  int first=MYBAlert("start",600);
  if(first<0){puts("auto");fflush(stdout);return 0;}
  if(first==2||first==3){puts("cancel");fflush(stdout);return 0;}
  const char *suffix=first==1?":export":"";
  for(;;){
   int wipe=MYBAlert("wipe",600);
   if(wipe<0){printf("keep%s\n",suffix);fflush(stdout);return 0;}
   if(wipe==3)break;                                   // Back: ask the first question again
   if(wipe==0){printf("keep%s\n",suffix);fflush(stdout);return 0;}
   if(wipe==1){printf("wipe-keep%s\n",suffix);fflush(stdout);return 0;}
   int sure=MYBAlert("sure",600);                      // 0 delete everything, 1 keep my backups, 2/3 back
   if(sure<0||sure==1){printf("wipe-keep%s\n",suffix);fflush(stdout);return 0;}
   if(sure==0){printf("wipe-all%s\n",suffix);fflush(stdout);return 0;}
  }
 }
}
// Photos, Messages and their preferences are ordinary iPhone files, not MYbloXX storage: look at the real path (or its /rootfs alias).
static NSString *MYBRealPath(NSString *path){
 for(NSString *candidate in @[path,[@"/rootfs" stringByAppendingString:path]])if([NSFileManager.defaultManager fileExistsAtPath:candidate])return candidate;
 return path;
}
// The cover screen in SpringBoard: step * 1000 + percent (step 0 = cancelled, 9 = done).
static void MYBCover(int step,int percent){
 static int token=-1;static dispatch_once_t once;
 dispatch_once(&once,^{notify_register_check("one.myxxdev.mybloxx.uninstall.cover",&token);});
 if(token<0)return;
 notify_set_state(token,(uint64_t)(step*1000+percent));
 notify_post("one.myxxdev.mybloxx.uninstall.cover");
}
static NSString *MYBUninstallRequestFile(void){return MYBDataPath(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.uninstall-request.plist");}
static void MYBUninstallWriteRequest(long long ident,NSString *app,BOOL photos){
 NSString *file=MYBUninstallRequestFile();
 [@{@"id":@(ident),@"app":app,@"photos":@(photos)} writeToFile:file atomically:YES];
 chown(file.fileSystemRepresentation,501,501);chmod(file.fileSystemRepresentation,0644);
 notify_post("one.myxxdev.mybloxx.uninstall.launch");
}
// Waits while the number keeps changing; gives up after idleLimit seconds without progress or hardLimit seconds in all.
static BOOL MYBUninstallWait(BOOL(^finished)(long *progress),double idleLimit,double hardLimit){
 NSDate *start=NSDate.date;NSDate *moved=start;long last=-2;
 for(;;){
  long now=-1;if(finished(&now))return YES;
  if(now!=last){last=now;moved=NSDate.date;}
  if([NSDate.date timeIntervalSinceDate:moved]>idleLimit||[NSDate.date timeIntervalSinceDate:start]>hardLimit)return NO;
  [NSThread sleepForTimeInterval:1];
 }
}
// ---- Saving the private photos to Files ---------------------------------------------------------------------------------------------------
// A plain (stored, not compressed) ZIP: photos and videos are already compressed, so storing them is as small and much faster. A part is
// closed at about 3.5 GB or 60,000 files (the limits of the classic ZIP format); more parts are made when needed. Nothing is deleted from
// the private storage until every part is written and checked.
static uint32_t MYBCRCTable[256];
static void MYBCRCInit(void){static dispatch_once_t once;dispatch_once(&once,^{for(uint32_t i=0;i<256;i++){uint32_t c=i;for(int k=0;k<8;k++)c=(c&1)?(0xEDB88320u^(c>>1)):(c>>1);MYBCRCTable[i]=c;}});}
static uint32_t MYBCRCUpdate(uint32_t crc,const unsigned char *b,size_t n){crc=~crc;for(size_t i=0;i<n;i++)crc=MYBCRCTable[(crc^b[i])&0xFF]^(crc>>8);return ~crc;}
static void MYBLE16(NSMutableData *d,uint16_t v){unsigned char b[2]={(unsigned char)v,(unsigned char)(v>>8)};[d appendBytes:b length:2];}
static void MYBLE32(NSMutableData *d,uint32_t v){unsigned char b[4]={(unsigned char)v,(unsigned char)(v>>8),(unsigned char)(v>>16),(unsigned char)(v>>24)};[d appendBytes:b length:4];}
static void MYBDosTime(NSDate *date,uint16_t *dosTime,uint16_t *dosDate){
 time_t t=(time_t)date.timeIntervalSince1970;struct tm tmv;localtime_r(&t,&tmv);
 int year=tmv.tm_year+1900;if(year<1980)year=1980;if(year>2107)year=2107;
 *dosTime=(uint16_t)((tmv.tm_hour<<11)|(tmv.tm_min<<5)|(tmv.tm_sec/2));*dosDate=(uint16_t)(((year-1980)<<9)|((tmv.tm_mon+1)<<5)|tmv.tm_mday);
}
@interface MYBZipPart:NSObject
@property(nonatomic,assign) FILE *file;
@property(nonatomic,strong) NSMutableData *central;
@property(nonatomic,copy) NSString *path;
@property(nonatomic,assign) uint64_t offset;
@property(nonatomic,assign) uint32_t count;
@end
@implementation MYBZipPart
@end
static BOOL MYBZipWrite(MYBZipPart *part,const void *bytes,size_t n){if(!n)return YES;if(fwrite(bytes,1,n,part.file)!=n)return NO;part.offset+=n;return YES;}
// Adds one file. Returns NO on any read or write problem.
static BOOL MYBZipAdd(MYBZipPart *part,NSString *source,NSString *name,NSDate *date,uint64_t *copied){
 struct stat st;if(stat(source.fileSystemRepresentation,&st)!=0||!S_ISREG(st.st_mode)||(uint64_t)st.st_size>=0xFFFFFFFFull-1024)return NO;
 FILE *in=fopen(source.fileSystemRepresentation,"rb");if(!in)return NO;
 static unsigned char buffer[1<<20];
 uint32_t crc=0;size_t n;uint64_t total=0;
 while((n=fread(buffer,1,sizeof buffer,in))>0){crc=MYBCRCUpdate(crc,buffer,n);total+=n;}
 if(ferror(in)||total!=(uint64_t)st.st_size){fclose(in);return NO;}
 rewind(in);
 NSData *nameData=[name dataUsingEncoding:NSUTF8StringEncoding];uint16_t dt,dd;MYBDosTime(date,&dt,&dd);uint64_t localOffset=part.offset;
 NSMutableData *header=[NSMutableData data];
 MYBLE32(header,0x04034b50);MYBLE16(header,20);MYBLE16(header,0x0800);MYBLE16(header,0);MYBLE16(header,dt);MYBLE16(header,dd);MYBLE32(header,crc);MYBLE32(header,(uint32_t)total);MYBLE32(header,(uint32_t)total);MYBLE16(header,(uint16_t)nameData.length);MYBLE16(header,0);
 BOOL ok=MYBZipWrite(part,header.bytes,header.length)&&MYBZipWrite(part,nameData.bytes,nameData.length);
 uint64_t left=total;
 while(ok&&left>0){n=fread(buffer,1,(size_t)MIN((uint64_t)sizeof buffer,left),in);if(n==0){ok=NO;break;}ok=MYBZipWrite(part,buffer,n);left-=n;if(copied)*copied+=n;}
 fclose(in);if(!ok)return NO;
 NSMutableData *c=part.central;
 MYBLE32(c,0x02014b50);MYBLE16(c,20);MYBLE16(c,20);MYBLE16(c,0x0800);MYBLE16(c,0);MYBLE16(c,dt);MYBLE16(c,dd);MYBLE32(c,crc);MYBLE32(c,(uint32_t)total);MYBLE32(c,(uint32_t)total);MYBLE16(c,(uint16_t)nameData.length);MYBLE16(c,0);MYBLE16(c,0);MYBLE16(c,0);MYBLE16(c,0);MYBLE32(c,0);MYBLE32(c,(uint32_t)localOffset);[c appendData:nameData];
 part.count++;return YES;
}
static BOOL MYBZipFinish(MYBZipPart *part){
 uint64_t centralOffset=part.offset;
 if(!MYBZipWrite(part,part.central.bytes,part.central.length))return NO;
 NSMutableData *end=[NSMutableData data];
 MYBLE32(end,0x06054b50);MYBLE16(end,0);MYBLE16(end,0);MYBLE16(end,(uint16_t)part.count);MYBLE16(end,(uint16_t)part.count);MYBLE32(end,(uint32_t)part.central.length);MYBLE32(end,(uint32_t)centralOffset);MYBLE16(end,0);
 if(!MYBZipWrite(part,end.bytes,end.length))return NO;
 BOOL ok=fflush(part.file)==0&&fsync(fileno(part.file))==0;
 ok=(fclose(part.file)==0)&&ok;part.file=NULL;
 struct stat st;if(!ok||stat(part.path.fileSystemRepresentation,&st)!=0||(uint64_t)st.st_size!=part.offset)return NO;
 chown(part.path.fileSystemRepresentation,501,501);chmod(part.path.fileSystemRepresentation,0644);
 return YES;
}
// Saves every private photo and video to ZIP files in Files > On My iPhone > Private Photos from MYbloXX, then removes the saved ones from the
// private storage. YES only when everything was saved and checked. The folder is deliberately NOT named like MYbloXX, so a wipe leaves it.
static BOOL MYBExportPrivatePhotos(NSUInteger expected){
 MYBCRCInit();
 NSFileManager *fm=NSFileManager.defaultManager;
 NSString *filesFolder=MYBFilesFolder();if(!MYBFilesFolderIsSafe(filesFolder))return NO;
 NSString *out=[[filesFolder stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Private Photos from MYbloXX"];
 if(![fm createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:NULL])return NO;
 chown(out.fileSystemRepresentation,501,501);chmod(out.fileSystemRepresentation,0755);
 // The items, newest first is not needed: the order of the folders is kept.
 NSMutableArray *jobs=[NSMutableArray array];NSMutableArray *directories=[NSMutableArray array];uint64_t totalBytes=0;BOOL allReadable=YES;NSUInteger index=0;
 for(NSString *root in @[MYBRealPath(@"/var/mobile/Library/Application Support/MYXXPrivatePhotos"),MYBRealPath(@"/var/mobile/Media/PhotoData/.MYXXPrivatePhotos")]){
  for(NSString *entry in [[fm contentsOfDirectoryAtPath:root error:NULL] sortedArrayUsingSelector:@selector(compare:)]){
   if([entry hasPrefix:@"."])continue;
   NSString *dir=[root stringByAppendingPathComponent:entry];BOOL isDir=NO;if(![fm fileExistsAtPath:dir isDirectory:&isDir]||!isDir)continue;
   NSDictionary *meta=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"item.plist"]];
   NSString *filename=meta[@"filename"];NSDate *date=meta[@"date"];
   if(![filename isKindOfClass:NSString.class]||!filename.length||![filename isEqualToString:filename.lastPathComponent]||![date isKindOfClass:NSDate.class]){allReadable=NO;continue;}
   index++;NSString *file=[dir stringByAppendingPathComponent:filename];struct stat st;
   if(stat(file.fileSystemRepresentation,&st)!=0){allReadable=NO;continue;}
   totalBytes+=(uint64_t)st.st_size;
   [jobs addObject:@{@"path":file,@"name":[NSString stringWithFormat:@"Private Photos/%04lu - %@",(unsigned long)index,filename],@"date":date,@"size":@(st.st_size),@"dir":dir}];
   if([meta[@"live"] isEqual:@YES]){
    NSString *motion=[dir stringByAppendingPathComponent:@"paired-motion.mov"];
    if(stat(motion.fileSystemRepresentation,&st)==0){totalBytes+=(uint64_t)st.st_size;[jobs addObject:@{@"path":motion,@"name":[NSString stringWithFormat:@"Private Photos/%04lu - %@ (motion).mov",(unsigned long)index,[filename stringByDeletingPathExtension]],@"date":date,@"size":@(st.st_size),@"dir":dir}];}
    else allReadable=NO;
   }
   [directories addObject:dir];
  }
 }
 if(!allReadable||!jobs.count)return !allReadable?NO:YES;
 NSDateFormatter *fmt=[NSDateFormatter new];fmt.dateFormat=@"yyyy-MM-dd HH.mm";
 NSString *base=[@"Private Photos " stringByAppendingString:[fmt stringFromDate:NSDate.date]];
 NSMutableArray *partsWritten=[NSMutableArray array];MYBZipPart *part=nil;uint64_t copied=0;int partNumber=0;BOOL ok=YES;
 for(NSDictionary *job in jobs){
  uint64_t size=[job[@"size"] unsignedLongLongValue];
  if(part&&(part.offset+size+part.central.length>3500ull*1000*1000||part.count>=60000)){ok=MYBZipFinish(part);part=nil;if(!ok)break;}
  if(!part){
   partNumber++;
   NSString *name=partNumber==1?[base stringByAppendingString:@".zip"]:[NSString stringWithFormat:@"%@ part %d.zip",base,partNumber];
   part=[MYBZipPart new];part.path=[out stringByAppendingPathComponent:name];part.central=[NSMutableData data];
   part.file=fopen(part.path.fileSystemRepresentation,"wb");if(!part.file){ok=NO;part=nil;break;}
   [partsWritten addObject:part.path];
  }
  if(!MYBZipAdd(part,job[@"path"],job[@"name"],job[@"date"],&copied)){ok=NO;break;}
  MYBCover(6,15+(int)(70.0*(double)copied/(double)MAX(totalBytes,(uint64_t)1)));
 }
 if(ok&&part)ok=MYBZipFinish(part);
 else if(part&&part.file){fclose(part.file);part.file=NULL;}
 if(!ok){for(NSString *path in partsWritten)unlink(path.fileSystemRepresentation);return NO;}   // a half-written ZIP is never left behind
 // Everything is saved and measured: now (and only now) the private copies are removed.
 for(NSString *dir in directories)[fm removeItemAtPath:dir error:NULL];
 (void)expected;
 return YES;
}
// Prints: none | done | incomplete. The one argument is the bundle id of the package manager to return to afterwards (or "-").
static int MYBUninstallReturnMain(const char *manager,BOOL exportPhotos){
 NSFileManager *fm=NSFileManager.defaultManager;
 MYBCover(1,3);
 NSUInteger photoItems=0;
 for(NSString *root in @[MYBRealPath(@"/var/mobile/Library/Application Support/MYXXPrivatePhotos"),MYBRealPath(@"/var/mobile/Media/PhotoData/.MYXXPrivatePhotos")])
  for(NSString *entry in [fm contentsOfDirectoryAtPath:root error:NULL])if(![entry hasPrefix:@"."])photoItems++;
 NSString *smsFile=MYBRealPath(@"/var/mobile/Library/Preferences/com.apple.MobileSMS.plist");
 NSDictionary *(^smsEntries)(void)=^NSDictionary *{id e=[NSDictionary dictionaryWithContentsOfFile:smsFile][@"MYBPMEntries"];return [e isKindOfClass:NSDictionary.class]?e:@{};};
 BOOL messagesWaiting=smsEntries().count>0;
 if(!photoItems&&!messagesWaiting){MYBCover(4,60);puts("none");fflush(stdout);return 0;}
 NSUInteger messageTotal=smsEntries().count;MYBCover(messagesWaiting?2:3,messagesWaiting?8:42);
 long long ident=(long long)time(NULL);BOOL ok=YES;
 if(messagesWaiting){
  // Messages already knows how to give every private conversation back: a changed request number tells it to, the next time it opens.
  NSString *privacy=MYBDataPath(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.privacy.plist");
  NSMutableDictionary *prefs=[[NSDictionary dictionaryWithContentsOfFile:privacy] mutableCopy]?:[NSMutableDictionary dictionary];
  prefs[MYB_PRIV_KEY_MESSAGES_RESTORE]=@(ident);
  if([prefs writeToFile:privacy atomically:YES]){chown(privacy.fileSystemRepresentation,501,501);chmod(privacy.fileSystemRepresentation,0644);notify_post(MYB_PRIV_NOTIFY);
   MYBUninstallWriteRequest(ident,@"com.apple.MobileSMS",NO);
   ok=MYBUninstallWait(^BOOL(long *progress){
    NSDictionary *entries=smsEntries();*progress=(long)entries.count;
    MYBCover(2,8+(int)(32.0*(double)(messageTotal-MIN(messageTotal,entries.count))/(double)MAX(messageTotal,(NSUInteger)1)));
    return entries.count==0;   // Messages removes each private conversation from its list as it gives it back
   },60,240);
  }else ok=NO;
 }
 if(photoItems&&ok&&exportPhotos){
  MYBCover(6,15);
  ok=MYBExportPrivatePhotos(photoItems);
 }else if(photoItems&&ok){
  NSString *photosFile=MYBRealPath(@"/var/mobile/Library/Preferences/com.apple.mobileslideshow.plist");
  MYBCover(3,42);
  MYBUninstallWriteRequest(ident,@"com.apple.mobileslideshow",YES);
  ok=MYBUninstallWait(^BOOL(long *progress){
   notify_post("one.myxxdev.mybloxx.uninstall.photos");   // nudges Photos each round until it answers
   NSDictionary *status=[NSDictionary dictionaryWithContentsOfFile:photosFile][@"MYBPrivateReturn"];
   {   // The live answer from Photos (a signal) comes first; the preferences file can be late.
    static int sig=-1;if(sig<0)notify_register_check("one.myxxdev.mybloxx.uninstall.photosstatus",&sig);
    uint64_t v=0;if(sig>=0&&notify_get_state(sig,&v)==0&&v/100000000ULL==(uint64_t)(ident%100000)&&(v%10)>=1){
     status=@{@"id":@(ident),@"state":(v%10)==2?@"done":(v%10)==3?@"failed":@"working",@"remaining":@((long)((v/10)%10000000ULL))};}}
   if(![status isKindOfClass:NSDictionary.class]||[status[@"id"] longLongValue]!=ident)return NO;
   *progress=[status[@"remaining"] longValue];
   {static long lastRemaining=-9;static NSDate *since;static BOOL uncovered;
    if(*progress!=lastRemaining||!since){lastRemaining=*progress;since=NSDate.date;uncovered=NO;}
    // If Photos makes no progress for 10 s it was probably frozen in the background: bring it to the front for a moment (the screen covers again once it moves).
    else if(!uncovered&&[NSDate.date timeIntervalSinceDate:since]>10&&![status[@"state"] isEqual:@"done"]){uncovered=YES;MYBCover(5,0);MYBUninstallWriteRequest(ident,@"com.apple.mobileslideshow",YES);}}
   MYBCover(3,42+(int)(33.0*(double)(photoItems-MIN(photoItems,(NSUInteger)MAX(*progress,0L)))/(double)MAX(photoItems,(NSUInteger)1)));
   return [status[@"state"] isEqual:@"done"]&&[status[@"remaining"] longValue]==0;
  },420,3600);   // a large video can take minutes to save: only give up if nothing moves for 7 minutes
 }
 MYBCover(4,78);
 if(manager&&strcmp(manager,"-")!=0)MYBUninstallWriteRequest(ident,[NSString stringWithUTF8String:manager],NO);
 puts(ok?"done":"incomplete");fflush(stdout);return 0;
}
