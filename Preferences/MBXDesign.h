#import <UIKit/UIKit.h>

// ---------------------------------------------------------------------------
// MYbloXX design system
//
// One set of tokens, one cell, one switch, one header/footer pair, one sheet.
// Every screen is built from these so spacing, type and motion stay consistent.
// Cards are plain UIViews whose corners are chosen with maskedCorners, never
// hand-drawn shape layers, so nothing depends on bounds timing or cell reuse.
// ---------------------------------------------------------------------------

#define MBXMargin        20.0   // distance from screen edge to card edge
#define MBXCardRadius    26.0   // card corner radius (continuous curve)
#define MBXRowPadH       16.0   // card edge to row content
#define MBXRowPadV       12.0   // row content to card row edge
#define MBXTileSize      32.0   // icon tile (square)
#define MBXTileGap       14.0   // icon tile to text
#define MBXTextInset     (MBXMargin + MBXRowPadH) // section header/footer text inset

// Semantic tones for icon tiles. Quiet glass tile, tone-coloured glyph.
typedef NS_ENUM(NSInteger, MBXTone) {
 MBXToneViolet=0, MBXToneIndigo, MBXToneBlue, MBXToneTeal, MBXToneGreen, MBXToneAmber, MBXToneRose, MBXToneSlate
};
UIColor *MBXToneColor(MBXTone tone);        // glyph / emphasis colour
UIColor *MBXToneDeepColor(MBXTone tone);    // darker partner for gradients

UIColor *MBXAccent(void);
UIColor *MBXBackground(void);
UIColor *MBXPanel(void);
UIColor *MBXPanelHighlight(void);
UIColor *MBXMuted(void);
UIColor *MBXHairline(void);
UIColor *MBXPositive(void);
UIColor *MBXWarning(void);
UIColor *MBXDanger(void);
UIFont *MBXFont(CGFloat size,UIFontWeight weight);
UIFont *MBXRoundedFont(CGFloat size,UIFontWeight weight);
UIImage *MBXMark(void);
NSString *MBXMobileFile(NSString *path);
NSString *MBXPath(NSString *relativePath);

// Self-sizing screen header (kicker, title, optional detail).
UIView *MBXHero(NSString *eyebrow, NSString *title, NSString *detail, BOOL compact);
// Secondary screens: a compact header with a gradient symbol badge, the screen name and one summary line. The badge settles in once, with a short spring.
UIView *MBXHeroBadge(NSString *symbol, MBXTone tone, NSString *title, NSString *detail);
// A summary tile (gradient wash, symbol, big number, caption). Returns the view and the number label for updates.
UIView *MBXSummaryTile(NSString *symbol, MBXTone tone, NSString *caption, UILabel *__autoreleasing *valueOut);
// Counts a number label up to `target` once (about half a second); a label already showing it, or Reduce Motion, just shows it.
void MBXCountUp(UILabel *label, NSInteger target);
// The one tile pattern: tappable count tiles where the selected tile is bright and the others dim, announced to VoiceOver as selected.
// selected < 0 means none is selected (the tiles are plain buttons that navigate). Use it anywhere a screen switches between views of one list.
UIView *MBXTileStrip(NSArray<NSDictionary *> *tileSpecs,NSInteger selected,id target,SEL tileAction,NSArray<UILabel *> **valuesOut);
void MBXTileApplySelection(UIView *container,NSInteger selected);
UIView *MBXStatHero(NSString *symbol,MBXTone tone,NSString *title,NSString *detail,NSArray<NSDictionary *> *tileSpecs,NSArray<NSString *> *segmentTitles,NSInteger selected,id target,SEL tileAction,SEL segmentAction,NSArray<UILabel *> **valuesOut,UISegmentedControl **segmentOut);
// A quick press-and-release spring on a view, for taps on custom controls.
void MBXPressPulse(UIView *view);
// Dashboard identity header. `status` is the protection text; it is interpreted
// (active / paused / checking / needs attention) rather than shown verbatim.
// State comes from the structured model (Shared/MBXStatusModel.h): tone is positive | warning | neutral.
UIView *MBXDashboardHero(NSString *title,NSString *detail,NSString *tone,NSString *mode);

void MBXStyleCell(UITableViewCell *cell);
void MBXStyleTable(UITableView *table);
// Applies one navigation-bar treatment to `owner`'s navigation item only.
void MBXStyleNavigation(UIViewController *owner);
// Only the navigation item's appearance; safe to call before the view exists.
void MBXStyleNavigationItem(UIViewController *owner);

// Sheets: progress / result / message / confirm / input / choose.
void MBXProgress(UIViewController *owner, NSString *title);
void MBXComplete(UIViewController *owner, BOOL success, NSString *title, NSString *detail);
void MBXMessage(UIViewController *owner, NSString *title, NSString *detail);
void MBXDismissStatus(UIViewController *owner);
void MBXInputCancellable(UIViewController *owner,NSString *title,NSString *detail,NSArray *fields,NSString *titleButton,void(^action)(NSArray *),void(^cancelled)(void));
void MBXConfirm(UIViewController *owner,NSString *title,NSString *detail,void(^action)(void));
void MBXConfirmWithButton(UIViewController *owner,NSString *title,NSString *detail,NSString *button,void(^action)(void));
void MBXConfirmDestructive(UIViewController *owner,NSString *title,NSString *detail,NSString *button,void(^action)(void));
void MBXInput(UIViewController *owner,NSString *title,NSString *detail,NSArray<NSDictionary *> *fields,NSString *button,void(^action)(NSArray<NSString *> *));
void MBXChoose(UIViewController *owner,NSString *title,NSArray<NSString *> *choices,void(^action)(NSUInteger));
void MBXDecision(UIViewController *owner,BOOL allowed,NSString *domain,NSString *reason);

@interface MBXSectionHeaderView : UITableViewHeaderFooterView
@property(nonatomic,strong,readonly) UILabel *label;
- (void)setTitle:(NSString *)title;
@end

@interface MBXSectionFooterView : UITableViewHeaderFooterView
@property(nonatomic,strong,readonly) UILabel *label;
- (void)setText:(NSString *)text;
@end

@interface MBXPrismSwitch : UIControl
@property(nonatomic,getter=isOn) BOOL on;
@property(nonatomic,strong) UIColor *onTintColor;
// Stable identity of what this switch controls (bundle id, preference key...).
// Handlers read this instead of a table row index, which goes stale on reuse/search.
@property(nonatomic,copy) NSString *key;
- (void)setOn:(BOOL)value animated:(BOOL)animated;
@end

@interface MBXPrismCell : UITableViewCell
@property(nonatomic,strong,readonly) UILabel *mybTitleLabel;
@property(nonatomic,strong,readonly) UILabel *mybDetailLabel;
@property(nonatomic,strong,readonly) UIImageView *mybIconView;
// An installed app's own icon (replaces the symbol tile; nil returns to the symbol). Cleared on reuse.
@property(nonatomic,strong) UIImage *mybAppIcon;
@property(nonatomic,strong) UIView *mybAccessoryView;
@property(nonatomic,assign) UITableViewCellAccessoryType mybAccessoryType;
@property(nonatomic,assign) MBXTone tone;
@property(nonatomic,assign) BOOL firstInGroup;
@property(nonatomic,assign) BOOL lastInGroup;
// Dequeues (or creates) a reusable cell, fully reset.
+ (instancetype)cellForTable:(UITableView *)table;
- (void)refreshContent;
- (UIView *)mybPanelView; // the card surface (read by the glass tests)
@end

// ---------------------------------------------------------------------------
// Liquid-glass layer (Preferences/MBXGlass.m)
// ---------------------------------------------------------------------------
extern NSString *const MBXMotionStateChanged;
BOOL MBXReduceTransparency(void);   // Reduce Transparency or Darker System Colors: surfaces become solid
BOOL MBXReduceMotion(void);
BOOL MBXMotionAllowed(void);        // foreground && !Reduce Motion
void MBXMotionScreenAppeared(void);
void MBXMotionScreenDisappeared(void);
#if MBX_PREVIEW_HARNESS
void MBXSetAccessibilityOverride(int transparency,int motion); // -1 = system value
@implementation MBXDashboardController
- (UITableView *)modernTable{return self.tableView;}
- (void)scrollViewDidScroll:(UIScrollView *)scroll{
 id<MBXDashboardScrollOwner> owner=(id<MBXDashboardScrollOwner>)self.chromeOwner;
 if([owner respondsToSelector:@selector(mybDashboardDidScroll:)])[owner mybDashboardDidScroll:scroll];
}

#endif
UIColor *MBXGroupFill(void);        // fill for grouped rows: translucent tint, or the opaque panel when transparency is reduced
UIColor *MBXGlassFill(void);        // translucent sheet fill, or the opaque panel when transparency is reduced

@interface MBXGlassView : UIView   // blur + tint + sheen + hairline; solid when transparency is reduced
@property(nonatomic) CGFloat radius;
@property(nonatomic,readonly) BOOL solid;
@end
@interface MBXBackdropView : UIView // fixed background glow; never animates, plain colour when transparency is reduced
- (BOOL)glowVisible;
@end
void MBXStatusPop(UIView *view);    // one-shot scale pop for a status change; never repeats
void MBXRevealRows(UITableView *table); // short entrance for the first visible rows, once per screen; interactive throughout
typedef NS_ENUM(NSInteger,MBXHapticKind){MBXHapticLight,MBXHapticSuccess,MBXHapticFailure};
void MBXHaptic(MBXHapticKind kind);

// After a bar opens, scroll only as far as needed to show the rows it revealed, and never so far that the bar itself leaves the top of the screen.
static inline void MBXScrollToReveal(UITableView *table,NSIndexPath *head,NSIndexPath *last){
 if(!head||!last)return;[table layoutIfNeeded];
 CGRect lastRect=[table rectForRowAtIndexPath:last],headRect=[table rectForRowAtIndexPath:head];
 CGFloat visible=table.bounds.size.height-table.adjustedContentInset.top-table.adjustedContentInset.bottom;
 CGFloat bottomNeeded=CGRectGetMaxY(lastRect)+20-visible-table.adjustedContentInset.top; // offset that puts the last new row in view
 CGFloat topLimit=CGRectGetMinY(headRect)-table.adjustedContentInset.top-12;                // offset that keeps the bar in view
 CGFloat target=MIN(bottomNeeded,topLimit);
 target=MAX(target,-table.adjustedContentInset.top);
 if(target>table.contentOffset.y+1)[UIView animateWithDuration:.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{table.contentOffset=CGPointMake(0,target);} completion:nil];
}
