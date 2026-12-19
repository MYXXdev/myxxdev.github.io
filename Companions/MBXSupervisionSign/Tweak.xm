#import <UIKit/UIKit.h>
#import <roothide.h>
#import <notify.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <spawn.h>
#import <signal.h>
#import <sys/wait.h>
extern char **environ;
#import <objc/runtime.h>
#import <objc/message.h>
#import "../../Shared/MBXSupervisionLayout.h"
#import "../../Shared/MBXSupervisionMessage.h"
#import "../../Shared/MBXMYbloXXProfile.h"
static char previousVisibility,originalText;
@interface PSUIFooterHyperlinkView : UIView @end
// Settings-only presentation hook. This never edits supervision or MDM state.
static BOOL hideSign;
static void reloadSign(void){hideSign=[[[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.appearance.plist")] objectForKey:@"HideSupervisionSign"] boolValue];}
// ---- Branded message ----------------------------------------------------------------------------------------------------
// The message is rewritten only when MYbloXX's own spoofed supervision is on and nothing else describes this device as managed
// (Shared/MBXSupervisionMessage.h). Everything is read fresh from disk, cached for two seconds, so the text follows the real protection
// state. Not branded: the view is left exactly as iOS made it, and anything this tweak changed earlier is put back.
static NSString *brandCached;static NSDate *brandAt;
static NSString *brandedText(void){
 NSString *cached;
 if(brandAt&&[brandAt timeIntervalSinceNow]>-2.0)return brandCached;
 NSString *details=@"/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/CloudConfigurationDetails.plist";
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:details]?:[NSDictionary dictionaryWithContentsOfFile:[@"/rootfs" stringByAppendingString:details]];
 NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/MYbloXXOne/Supervision.plist")];
 // Settings may not be allowed to read iOS's own file or MYbloXX's record on every device. The helper reads both as root and publishes the answer
 // in the status file the Settings pages already use, so the message falls back to that instead of silently leaving iOS's text.
 NSDictionary *status=[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")];
 if(![status isKindOfClass:NSDictionary.class])status=@{};
 if(![d isKindOfClass:NSDictionary.class]&&[status[@"supervised"] boolValue])d=[status[@"managed"] boolValue]?@{@"IsSupervised":@YES,@"MDMManaged":@YES}:@{@"IsSupervised":@YES};
 if(![record[@"owner"] isEqual:@"net.myxxdev.mybloxx"]&&[status[@"owned"] boolValue])record=@{@"owner":@"net.myxxdev.mybloxx",@"takeover":@([status[@"takeover"] boolValue])};
 cached=MBXSupervisionMessage(d,record,
  [NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/MYbloXXOne/State.plist")],
  // iOS itself says whether a MYbloXX® One. profile is installed (Settings may ask; it covers profiles installed by hand, too).
  [MBXInstalledMYbloXXProfile()[@"installed"] boolValue]?@{@"checks":@{@"net.myxxdev.mybloxx":@{@"state":@"installed"}}}:[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.profileinstall.plist")]);
 brandCached=cached;brandAt=[NSDate date];return cached;
}
static NSString *displayText(NSString *message){return message;}
// The first text-bearing subview of the message view (a label or a text view). Only these two kinds are touched.
static UIView *textHolder(UIView *root,int depth){
 if([root isKindOfClass:UILabel.class]||[root isKindOfClass:UITextView.class])return root;
 if(depth>4)return nil;
 for(UIView *sub in root.subviews){UIView *found=textHolder(sub,depth+1);if(found)return found;}
 return nil;
}
static NSString *holderText(UIView *v){return [v isKindOfClass:UILabel.class]?((UILabel *)v).text:((UITextView *)v).text;}
// ---- The MYbloXX word: blue, and a tap opens MYbloXX's own settings ------------------------------------------------------------------
static char tapInstalled;
static NSAttributedString *brandedAttributed(NSString *text,UIFont *font,UIColor *gray,NSTextAlignment alignment,NSLineBreakMode breakMode){
 NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.alignment=alignment;style.lineBreakMode=breakMode; // the same alignment the view draws with, so the hit area matches the drawn word
 NSMutableAttributedString *a=[[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:gray,NSParagraphStyleAttributeName:style}];
 NSRange word=[text rangeOfString:@"MYbloXX® One."];
 if(word.location!=NSNotFound)[a addAttribute:NSForegroundColorAttributeName value:UIColor.systemBlueColor range:word];
 return a;
}
static BOOL isMYbloXXName(NSString *name){return [name isKindOfClass:NSString.class]&&[name hasPrefix:@"MYbloXX"];}
// Opens the MYbloXX page. Route 1: select its own row in the list that shows the message. Route 2: push its settings controller through the
// list. Route 3: Settings' own address for it. Each route is logged.
static void openMYbloXXSettings(UIView *from){
 UITableView *table=MBXSupOwningTable(from);id list=table.delegate;
 SEL specSel=NSSelectorFromString(@"specifiers"),indexSel=NSSelectorFromString(@"indexPathForSpecifier:"),nameSel=NSSelectorFromString(@"name");
 NSMutableArray *names=[NSMutableArray array];
 if(table&&[list respondsToSelector:specSel]){
  NSArray *specs=((NSArray *(*)(id,SEL))objc_msgSend)(list,specSel);
  for(id spec in specs){
   NSString *name=[spec respondsToSelector:nameSel]?((NSString *(*)(id,SEL))objc_msgSend)(spec,nameSel):nil;
   if(isMYbloXXName(name))[names addObject:name];
   if(!isMYbloXXName(name)||![list respondsToSelector:indexSel])continue;
   NSIndexPath *ip=((NSIndexPath *(*)(id,SEL,id))objc_msgSend)(list,indexSel,spec);
   if(ip&&[table.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]){[table.delegate tableView:table didSelectRowAtIndexPath:ip];return;}
  }
 }
 // The settings page is in the MYbloXXOneSettings bundle; load it if Settings has not yet.
 Class page=NSClassFromString(@"MBXModernController");
 if(!page){NSBundle *bundle=[NSBundle bundleWithPath:jbroot(@"/Library/PreferenceBundles/MYbloXXOneSettings.bundle")];[bundle load];page=NSClassFromString(@"MBXModernController");}
 SEL show=NSSelectorFromString(@"showController:");
 if(page&&[list respondsToSelector:show]){((void(*)(id,SEL,id))objc_msgSend)(list,show,[[page alloc] init]);return;}
 
 [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"prefs:root=MYbloXX%C2%AE%20One."] options:@{} completionHandler:nil];
}
@interface MBXSupTapTarget : NSObject
@property(nonatomic,weak) UIView *holder;@property(nonatomic,weak) UIView *link;
- (void)tapped:(UITapGestureRecognizer *)g;
@end
@implementation MBXSupTapTarget
- (void)tapped:(UITapGestureRecognizer *)g{
 UIView *holder=self.holder;if(!holder||g.state!=UIGestureRecognizerStateEnded)return;
 NSAttributedString *text=[holder isKindOfClass:UILabel.class]?((UILabel *)holder).attributedText:((UITextView *)holder).attributedText;
 NSRange word=[text.string rangeOfString:@"MYbloXX® One."];
 if(word.location==NSNotFound){return;}
 // Where each link is drawn, from the same text, alignment and width the view uses.
 UIEdgeInsets inset=UIEdgeInsetsZero;CGFloat padding=0;BOOL label=[holder isKindOfClass:UILabel.class];
 if(!label){UITextView *tv=(UITextView *)holder;inset=tv.textContainerInset;padding=tv.textContainer.lineFragmentPadding;}
 NSTextStorage *storage=[[NSTextStorage alloc] initWithAttributedString:text];NSLayoutManager *manager=[NSLayoutManager new];
 NSTextContainer *container=[[NSTextContainer alloc] initWithSize:CGSizeMake(MAX(1,holder.bounds.size.width-inset.left-inset.right),CGFLOAT_MAX)];container.lineFragmentPadding=padding;
 [manager addTextContainer:container];[storage addLayoutManager:manager];
 CGPoint at=[g locationInView:holder];
 {
  NSRange range=word;
  NSRange glyphs=[manager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
  CGRect box=[manager boundingRectForGlyphRange:glyphs inTextContainer:container];box.origin.x+=inset.left;box.origin.y+=inset.top;
  if(label){CGRect used=[manager usedRectForTextContainer:container];box.origin.y+=MAX(0,(holder.bounds.size.height-used.size.height)/2);} // a label centres its text vertically
  BOOL hit=CGRectContainsPoint(CGRectInset(box,-16,-16),at);
  
  if(!hit)return;
  openMYbloXXSettings(self.link?:holder);
  return;
 }
}
@end
static void installTap(UIView *link,UIView *holder){
 if(objc_getAssociatedObject(holder,&tapInstalled))return;
 MBXSupTapTarget *target=[MBXSupTapTarget new];target.holder=holder;target.link=link;
 UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(tapped:)];tap.cancelsTouchesInView=NO;
 for(UIView *v=holder;v&&![v isKindOfClass:UITableView.class];v=v.superview)v.userInteractionEnabled=YES; // every view between the text and the table must accept touches
 if([holder isKindOfClass:UITextView.class]){((UITextView *)holder).editable=NO;((UITextView *)holder).selectable=NO;}
 [holder addGestureRecognizer:tap];objc_setAssociatedObject(holder,&tapInstalled,target,OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the recognizer does not retain its target
}
static UIFont *holderFont(UIView *v){return [v isKindOfClass:UILabel.class]?((UILabel *)v).font:((UITextView *)v).font;}
static CGFloat holderWidth(UIView *v){
 if([v isKindOfClass:UITextView.class]){UITextView *tv=(UITextView *)v;return tv.bounds.size.width-tv.textContainerInset.left-tv.textContainerInset.right-2*tv.textContainer.lineFragmentPadding;}
 return v.bounds.size.width;
}
static void applyBrand(UIView *link){
 UIView *holder=textHolder(link,0);if(!holder)return;
 NSString *want=displayText(brandedText());
 NSString *saved=objc_getAssociatedObject(holder,&originalText);
 UIColor *gray=UIColor.secondaryLabelColor; // the standard grey of a Settings footer, not the blue of a link
 if(want){
  if(!saved)objc_setAssociatedObject(holder,&originalText,holderText(holder)?:@"",OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if(![holderText(holder) isEqualToString:want]){
   UIFont *font=holderFont(holder)?:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
   if([holder isKindOfClass:UILabel.class]){((UILabel *)holder).attributedText=brandedAttributed(want,font,gray,((UILabel *)holder).textAlignment,((UILabel *)holder).lineBreakMode);}
   else{UITextView *tv=(UITextView *)holder;tv.linkTextAttributes=@{NSForegroundColorAttributeName:gray};tv.attributedText=brandedAttributed(want,font,gray,tv.textAlignment,NSLineBreakByWordWrapping);} // iOS's own link is not kept; the MYbloXX word is ours
   installTap(link,holder);
  }
  // Measured on the device screenshot: the line sat about 12 pt closer to the box bottom than the top, so it is lifted 6 pt to sit evenly.
  holder.transform=CGAffineTransformMakeTranslation(0,-6);
  // Shrink the box iOS sized for its longer text to what the branded text needs (same padding as iOS leaves).
  NSString *original=objc_getAssociatedObject(holder,&originalText);CGFloat width=holderWidth(holder);UIFont *font=holderFont(holder);
  if(width>0&&font)MBXSupFit(link,MBXSupTextHeight(original,font,width)-MBXSupTextHeight(want,font,width));
 }else if(saved){
  if([holder isKindOfClass:UILabel.class])((UILabel *)holder).text=saved;else((UITextView *)holder).text=saved;
  objc_setAssociatedObject(holder,&originalText,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  holder.transform=CGAffineTransformIdentity;
  MBXSupFit(link,0);
 }
}
// Every message view that exists, so the text can follow the protection state without Settings being closed and reopened.
static NSHashTable<UIView *> *signViews;
static void refreshSigns(void){
 brandAt=nil; // the next read is of the real state
 for(UIView *v in signViews.allObjects){[v setNeedsLayout];[v layoutIfNeeded];UITableView *table=MBXSupOwningTable(v);if(table){[table beginUpdates];[table endUpdates];}}
}
%hook PSUIFooterHyperlinkView
- (void)didMoveToWindow{%orig;if(self.window){brandAt=nil;[self setNeedsLayout];}} // coming back to the list shows the current state at once
- (void)layoutSubviews {
 %orig;
 if(!signViews)signViews=[NSHashTable weakObjectsHashTable];[signViews addObject:self];
 if(!hideSign)applyBrand(self); // Hide Supervision Message keeps its own layout handling below and wins when on
 // This is the dedicated hyperlink footer used for Settings' supervision sign.
 NSDictionary *previous=objc_getAssociatedObject(self,&previousVisibility);
 if(hideSign){
  if(!previous)objc_setAssociatedObject(self,&previousVisibility,@{@"hidden":@(self.hidden),@"accessibility":@(self.accessibilityElementsHidden)},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  self.hidden=YES;self.accessibilityElementsHidden=YES;
  MBXSupApply(self,YES); // reclaim the space the message reserved (table header or section header/footer)
 }else if(previous){
  self.hidden=[previous[@"hidden"] boolValue];self.accessibilityElementsHidden=[previous[@"accessibility"] boolValue];objc_setAssociatedObject(self,&previousVisibility,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
}
- (CGSize)sizeThatFits:(CGSize)size {return hideSign?CGSizeZero:%orig;}
%end
// Section heights come from the list controller. Hooked only where the class itself declares the method, and only
// ever changes the answer for a section this tweak has collapsed; everything else calls the original.
static void hookHeights(Class cls){
 if(!cls)return;
 for(int f=0;f<2;f++){
  SEL sel=f?@selector(tableView:heightForFooterInSection:):@selector(tableView:heightForHeaderInSection:);
  unsigned count=0;Method *list=class_copyMethodList(cls,&count);Method method=NULL;for(unsigned i=0;i<count;i++)if(method_getName(list[i])==sel)method=list[i];free(list);
  if(!method)continue;
  IMP original=method_getImplementation(method);BOOL isFooter=f==1;
  method_setImplementation(method,imp_implementationWithBlock(^CGFloat(id receiver,UITableView *table,NSInteger section){
   CGFloat height=0;if(hideSign&&MBXSupHeightOverride(table,section,isFooter,&height))return height;
   CGFloat natural=((CGFloat(*)(id,SEL,UITableView *,NSInteger))original)(receiver,sel,table,section);
   CGFloat fit=hideSign?0:MBXSupFitDelta(table,section,isFooter);
   return fit>0?MAX(1,natural-fit):natural;
  }));
 }
}

// ---- Reopen MYbloXX® One. after Settings restarts ----------------------------------------------------------------------
// If Settings was closed by iOS while MYbloXX® One. was on screen, the pane left a note. The first time the main Settings list appears, open the pane again;
// the pane itself puts the person back on the page they were on.
@interface PSUIPrefsListController : UIViewController @end
static UIViewController *MBXFindMainList(UIViewController *vc,int depth){
 if(!vc||depth>8)return nil;
 if([NSStringFromClass(vc.class) isEqual:@"PSUIPrefsListController"])return vc;
 NSMutableArray *next=[NSMutableArray arrayWithArray:vc.childViewControllers];
 if([vc isKindOfClass:UINavigationController.class])[next addObjectsFromArray:[(UINavigationController *)vc viewControllers]];
 if(vc.presentedViewController)[next addObject:vc.presentedViewController];
 for(UIViewController *child in next){UIViewController *hit=MBXFindMainList(child,depth+1);if(hit)return hit;}
 return nil;
}
static UIViewController *MBXMainListNow(void){
 for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
  if(![scene isKindOfClass:UIWindowScene.class])continue;
  for(UIWindow *window in ((UIWindowScene *)scene).windows){UIViewController *hit=MBXFindMainList(window.rootViewController,0);if(hit)return hit;}
 }
 return nil;
}
static BOOL MBXPaneOpen(UIViewController *root){
 for(UIViewController *vc in root.navigationController.viewControllers)if([NSStringFromClass(vc.class) isEqual:@"MBXModernController"])return YES;
 return NO;
}
// Settings was closed by iOS while MYbloXX® One. was on screen, so the pane left a note. After launch, keep trying (the main list may still be restoring itself)
// until the pane is open again; the pane then puts the person back on the page they were on.
static BOOL MBXResumeRunning;
static BOOL MBXReopenEnabled=NO;
static NSString *MBXPaneNoteFile(void){return jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.pane.plist");}
static BOOL MBXPaneNoteFresh(void){
 NSDictionary *note=[NSDictionary dictionaryWithContentsOfFile:MBXPaneNoteFile()];
 if(![note isKindOfClass:NSDictionary.class])return NO;
 double age=NSDate.date.timeIntervalSince1970-[note[@"time"] doubleValue];
 return age>=0&&age<3*3600;
}
// A note on disk means the person was inside MYbloXX® One. when Settings last went away. Whenever Settings comes up (fresh launch or back from the
// background) and that page is not open, open it again with the same row tap the supervision link uses; it then puts them back on their page.
static void MBXResumeAttempt(int attempt){
 if(!MBXPaneNoteFresh()||attempt>20){MBXResumeRunning=NO;return;}
 UIViewController *root=MBXMainListNow();
 if(root&&root.isViewLoaded&&root.view.window){
  if(MBXPaneOpen(root)){MBXResumeRunning=NO;return;}
  if(attempt>=3&&attempt%2==1){
   
   UIView *table=[root respondsToSelector:NSSelectorFromString(@"table")]?[root valueForKey:@"table"]:root.view;
   openMYbloXXSettings(table?:root.view);
  }
 }
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXResumeAttempt(attempt+1);});
}
static void MBXStartResume(void){
 if(!MBXReopenEnabled||MBXResumeRunning)return;
 if(!MBXPaneNoteFresh()){return;}
 MBXResumeRunning=YES;MBXResumeAttempt(0);
}

static BOOL MBXHasPane(NSArray<UIViewController *> *stack){
 Class pane=NSClassFromString(@"MBXModernController");if(!pane)return NO;
 for(UIViewController *item in stack)if([item isKindOfClass:pane])return YES;
 return NO;
}
%group MBXPaneKeeper // keeps Settings from dropping MYbloXX pages when it goes to the background
%hook UINavigationController
- (NSArray<UIViewController *> *)popToRootViewControllerAnimated:(BOOL)animated{
 if(MBXHasPane(self.viewControllers)){
  // Settings runs this itself the moment it goes to the background, and only when the page on top is not one of its own kind of page.
  // That is what sent people back to the main Settings list. While Settings is leaving the screen, the MYbloXX pages stay where they are.
  if(UIApplication.sharedApplication.applicationState==UIApplicationStateBackground)return @[];
 }
 return %orig;
}
%end
%end
%ctor{@autoreleasepool{
 %init;%init(MBXPaneKeeper);
 [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){MBXStartResume();}];
 [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXStartResume();});}];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXStartResume();});
 reloadSign();hookHeights(NSClassFromString(@"PSListController"));hookHeights(NSClassFromString(@"PSUIPrefsListController"));
 int stateToken=0;notify_register_dispatch("one.myxxdev.mybloxx.statuschanged",&stateToken,dispatch_get_main_queue(),^(__unused int t){refreshSigns();});
 int token=0;notify_register_dispatch("one.myxxdev.mybloxx.appearance.changed",&token,dispatch_get_main_queue(),^(__unused int t){
  reloadSign();if(!hideSign)MBXSupRestoreAll();
  for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){if([scene isKindOfClass:UIWindowScene.class])for(UIWindow *window in ((UIWindowScene *)scene).windows){[window setNeedsLayout];[window layoutIfNeeded];}}
 });
}}
