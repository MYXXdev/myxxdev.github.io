#pragma once
// The glass behind every MYbloXX® One. surface.
//
// Method (learned from how Control Center style glass is built, then written from scratch for this tweak):
//  * The picture behind a window is sampled by a backdrop layer, the same layer iOS itself uses for its blurs.
//  * That layer gets only the filters we choose: a light gaussian blur so the screen behind stays recognisable, and a colour lift so it stays
//    alive. None of the grey material layers of the stock blur are used, which is what makes the stock blur look milky and smoky.
//  * A thin violet-black tint and a hairline of light on the top edge finish the glass. The tint is added by each surface.
// If the backdrop layer is ever missing on a future iOS, the stock blur is used instead, so a surface never loses its blur altogether.
// Each tweak dylib builds its own small view class here under a name that is unique to that dylib, so several tweaks can share this file safely.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
typedef NS_ENUM(NSInteger,MBXBlurKind){MBXBlurPanel,MBXBlurBackdrop,MBXBlurCover};
static inline UIColor *MBXGlassInk(CGFloat alpha){return [UIColor colorWithRed:.035 green:.015 blue:.085 alpha:alpha];}
static inline UIBlurEffect *MBXClearBlur(MBXBlurKind kind){(void)kind;return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];}

static char MBXGlassHostToken;
static inline Class MBXGlassHostClass(void){
 static Class host;static dispatch_once_t once;
 dispatch_once(&once,^{
  NSString *name=[NSString stringWithFormat:@"MBXGlassHost%p",(void *)&MBXGlassHostToken];
  Class made=objc_allocateClassPair(UIVisualEffectView.class,name.UTF8String,0);
  if(!made){host=nil;return;}
  SEL layout=@selector(layoutSubviews);
  Method base=class_getInstanceMethod(UIVisualEffectView.class,layout);
  IMP baseImp=method_getImplementation(base);
  IMP mine=imp_implementationWithBlock(^(UIVisualEffectView *me){
   ((void(*)(id,SEL))baseImp)(me,layout);
   [CATransaction begin];[CATransaction setDisableActions:YES];
   for(CALayer *layer in me.layer.sublayers)if([layer.name isEqualToString:@"mbx.backdrop"])layer.frame=me.bounds;
   [CATransaction commit];
  });
  class_addMethod(made,layout,mine,method_getTypeEncoding(base));
  objc_registerClassPair(made);host=made;
 });
 return host;
}
static inline CALayer *MBXMakeBackdropLayer(CGFloat radius,CGFloat saturation){
 Class layerClass=NSClassFromString(@"CABackdropLayer"),filterClass=NSClassFromString(@"CAFilter");
 SEL make=NSSelectorFromString(@"filterWithType:");
 if(!layerClass||!filterClass||![filterClass respondsToSelector:make])return nil;
 @try{
  CALayer *layer=[layerClass new];if(!layer)return nil;
  id blur=((id(*)(id,SEL,NSString *))objc_msgSend)(filterClass,make,@"gaussianBlur");
  id lift=((id(*)(id,SEL,NSString *))objc_msgSend)(filterClass,make,@"colorSaturate");
  if(!blur||!lift)return nil;
  [blur setValue:@(radius) forKey:@"inputRadius"];[blur setValue:@YES forKey:@"inputNormalizeEdges"];[blur setValue:@"default" forKey:@"inputQuality"];
  [lift setValue:@(saturation) forKey:@"inputAmount"];
  layer.name=@"mbx.backdrop";layer.filters=@[blur,lift];
  [layer setValue:@YES forKey:@"windowServerAware"];[layer setValue:@1.0 forKey:@"scale"];
  [layer setValue:[NSString stringWithFormat:@"mbx.%p",layer] forKey:@"groupName"];
  return layer;
 }@catch(NSException *e){(void)e;return nil;}
}
// A glass view. Put tints and glows in its contentView, exactly like a UIVisualEffectView.
static inline UIVisualEffectView *MBXGlassBlurView(MBXBlurKind kind){
 CGFloat radius=kind==MBXBlurPanel?11:kind==MBXBlurCover?22:9,saturation=kind==MBXBlurCover?1.35:1.85;
 Class host=MBXGlassHostClass();CALayer *backdrop=host?MBXMakeBackdropLayer(radius,saturation):nil;
 if(!backdrop)return [[UIVisualEffectView alloc] initWithEffect:MBXClearBlur(kind)];
 UIVisualEffectView *view=[[host alloc] initWithEffect:nil];
 [view.layer insertSublayer:backdrop atIndex:0];
 return view;
}

// ---- small shared helpers for the glass look ------------------------------------------------------------------------------------------------
// A soft gradient picture that fades to nothing, so it has no hard edge anywhere (a fixed-size gradient layer would show its edge).
static inline UIImage *MBXFadeImage(UIColor *colour,CGFloat alpha,BOOL vertical){
 CGSize size=vertical?CGSizeMake(2,160):CGSizeMake(160,2);
 UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size];
 return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
  NSArray *colours=vertical?@[(id)[colour colorWithAlphaComponent:alpha].CGColor,(id)[colour colorWithAlphaComponent:0].CGColor]
   :@[(id)[colour colorWithAlphaComponent:0].CGColor,(id)[colour colorWithAlphaComponent:alpha].CGColor,(id)[colour colorWithAlphaComponent:0].CGColor];
  CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colours,NULL);
  CGContextDrawLinearGradient(ctx.CGContext,gradient,CGPointZero,vertical?CGPointMake(0,size.height):CGPointMake(size.width,0),0);
  CGGradientRelease(gradient);CGColorSpaceRelease(space);
 }];
}
// Dark glass finish for a card: a near-black violet tint, a faint violet wash from the top and a hairline of light on the top edge.
static inline void MBXGlassFinish(UIVisualEffectView *glass,CGFloat inkAlpha){
 UIView *ink=[UIView new];ink.translatesAutoresizingMaskIntoConstraints=NO;ink.userInteractionEnabled=NO;ink.backgroundColor=MBXGlassInk(inkAlpha);[glass.contentView addSubview:ink];
 UIColor *violet=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];
 UIImageView *wash=[[UIImageView alloc] initWithImage:MBXFadeImage(violet,.16,YES)];wash.translatesAutoresizingMaskIntoConstraints=NO;wash.contentMode=UIViewContentModeScaleToFill;wash.userInteractionEnabled=NO;[glass.contentView addSubview:wash];
 UIImageView *edge=[[UIImageView alloc] initWithImage:MBXFadeImage([UIColor colorWithRed:.86 green:.78 blue:1 alpha:1],.75,NO)];edge.translatesAutoresizingMaskIntoConstraints=NO;edge.contentMode=UIViewContentModeScaleToFill;edge.userInteractionEnabled=NO;[glass.contentView addSubview:edge];
 UILayoutGuide *g=(UILayoutGuide *)nil;(void)g;
 [NSLayoutConstraint activateConstraints:@[
  [ink.topAnchor constraintEqualToAnchor:glass.contentView.topAnchor],[ink.bottomAnchor constraintEqualToAnchor:glass.contentView.bottomAnchor],[ink.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor],[ink.trailingAnchor constraintEqualToAnchor:glass.contentView.trailingAnchor],
  [wash.topAnchor constraintEqualToAnchor:glass.contentView.topAnchor],[wash.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor],[wash.trailingAnchor constraintEqualToAnchor:glass.contentView.trailingAnchor],[wash.heightAnchor constraintEqualToConstant:150],
  [edge.topAnchor constraintEqualToAnchor:glass.contentView.topAnchor],[edge.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor constant:18],[edge.trailingAnchor constraintEqualToAnchor:glass.contentView.trailingAnchor constant:-18],[edge.heightAnchor constraintEqualToConstant:1]]];
}
// Press feedback: a control sinks a little under the finger and springs back.
static inline void MBXPressable(UIControl *control){
 __weak UIControl *weak=control;
 [control addAction:[UIAction actionWithHandler:^(__unused UIAction *a){UIControl *c=weak;if(!c||UIAccessibilityIsReduceMotionEnabled())return;[UIView animateWithDuration:.16 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionBeginFromCurrentState animations:^{c.transform=CGAffineTransformMakeScale(.965,.965);} completion:nil];}] forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
 [control addAction:[UIAction actionWithHandler:^(__unused UIAction *a){UIControl *c=weak;if(!c)return;[UIView animateWithDuration:.28 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionBeginFromCurrentState animations:^{c.transform=CGAffineTransformIdentity;} completion:nil];}] forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
}
// Content fades and lifts in one after another.
static inline void MBXStagger(NSArray<UIView *> *views,NSTimeInterval start){
 if(UIAccessibilityIsReduceMotionEnabled())return;
 NSTimeInterval delay=start;
 for(UIView *v in views){v.alpha=0;v.transform=CGAffineTransformMakeTranslation(0,12);
  [UIView animateWithDuration:.45 delay:delay usingSpringWithDamping:.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{v.alpha=1;v.transform=CGAffineTransformIdentity;} completion:nil];delay+=.045;}
}
static inline CGFloat MBXScreenBottomInset(void){
 CGFloat inset=0;
 for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){if(![scene isKindOfClass:UIWindowScene.class])continue;for(UIWindow *window in ((UIWindowScene *)scene).windows)inset=MAX(inset,window.safeAreaInsets.bottom);}
 return inset;
}
