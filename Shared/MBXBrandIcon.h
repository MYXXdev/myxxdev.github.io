#pragma once
// The MYbloXX One mark (the shield with the 1) wherever a plain shield symbol used to stand for it.
// MBXBrandSymbolImage(name): the mark for the plain shield symbols, the ordinary system symbol for everything else.
// MBXBrandIconInstall(): inside MYbloXX One's own Settings pages and its own apps only, makes every [UIImage systemImageNamed:] for those same names return the mark, so
// no screen is left showing the old shield. It is never installed in SpringBoard or any other app (their own use of these symbols is not ours to change).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "MBXCCGlyph.h"
#import "MBXLogoGlyph.h"
// Any shield symbol (plain, checkmark, lock, exclamation, xmark, half-filled) stands for the MYbloXX One mark. The plain system shield is never shown.
static inline BOOL MBXBrandSymbolIsShield(NSString *name){return [name isKindOfClass:NSString.class]&&[name rangeOfString:@"shield"].location!=NSNotFound;}
// The mark (the shield with the 1), cached per size.
static inline UIImage *MBXBrandShieldImage(CGFloat height){
 static NSMutableDictionary *cache;static dispatch_once_t once;dispatch_once(&once,^{cache=[NSMutableDictionary dictionary];});
 NSNumber *key=@(height);UIImage *hit;@synchronized(cache){hit=cache[key];}if(hit)return hit;
 UIImage *made=MBXCCGlyphImage(height);if(made)@synchronized(cache){cache[key]=made;}return made;
}
static inline UIImage *MBXBrandSymbolImage(NSString *name){
 if(MBXBrandSymbolIsShield(name)){UIImage *mark=MBXBrandShieldImage(30);if(mark)return mark;}
 return [UIImage systemImageNamed:name];
}
// A symbol this iOS does not have draws as nothing (a blank gap where a logo should be). The few the app relies on get a close stand-in.
static inline NSString *MBXBrandStandIn(NSString *name){
 if([name isEqual:@"phone.down.fill"])return @"phone.fill";
 if([name isEqual:@"phone.down"])return @"phone";
 if([name isEqual:@"message.badge.filled.fill"])return @"message.fill";
 return nil;
}
static IMP MBXBrandOrigPlain,MBXBrandOrigConfig;
static inline UIImage *MBXBrandPlain(id self_,SEL cmd,NSString *name){
 if(MBXBrandSymbolIsShield(name)){UIImage *mark=MBXBrandShieldImage(30);if(mark)return mark;}
 UIImage *got=((UIImage *(*)(id,SEL,NSString *))MBXBrandOrigPlain)(self_,cmd,name);
 if(!got&&MBXBrandStandIn(name))got=((UIImage *(*)(id,SEL,NSString *))MBXBrandOrigPlain)(self_,cmd,MBXBrandStandIn(name));
 return got;
}
static inline UIImage *MBXBrandConfig(id self_,SEL cmd,NSString *name,UIImageConfiguration *config){
 if(MBXBrandSymbolIsShield(name)){UIImage *mark=MBXBrandShieldImage(30);if(mark)return mark;}
 UIImage *got=((UIImage *(*)(id,SEL,NSString *,UIImageConfiguration *))MBXBrandOrigConfig)(self_,cmd,name,config);
 if(!got&&MBXBrandStandIn(name))got=((UIImage *(*)(id,SEL,NSString *,UIImageConfiguration *))MBXBrandOrigConfig)(self_,cmd,MBXBrandStandIn(name),config);
 return got;
}
static inline void MBXBrandIconInstall(void){
 static dispatch_once_t once;dispatch_once(&once,^{
  NSString *host=NSBundle.mainBundle.bundleIdentifier;if(![host isEqual:@"com.apple.Preferences"]&&![host hasPrefix:@"one.myxxdev.mybloxx"])return;
  Class meta=object_getClass(UIImage.class);
  Method a=class_getClassMethod(UIImage.class,@selector(systemImageNamed:)),b=class_getClassMethod(UIImage.class,@selector(systemImageNamed:withConfiguration:));
  if(a){MBXBrandOrigPlain=method_getImplementation(a);if(!class_addMethod(meta,@selector(systemImageNamed:),(IMP)MBXBrandPlain,method_getTypeEncoding(a)))MBXBrandOrigPlain=method_setImplementation(a,(IMP)MBXBrandPlain);}
  if(b){MBXBrandOrigConfig=method_getImplementation(b);if(!class_addMethod(meta,@selector(systemImageNamed:withConfiguration:),(IMP)MBXBrandConfig,method_getTypeEncoding(b)))MBXBrandOrigConfig=method_setImplementation(b,(IMP)MBXBrandConfig);}
 });
}
