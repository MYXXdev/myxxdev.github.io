#import "MBXDesign.h"
#import <QuartzCore/QuartzCore.h>

// Icon tile: a quiet glass square with a tone-coloured wash. The wash is the
// view’s own backing layer (layerClass), so there is no sublayer to size,
// clip or animate. The border is an ordinary layer border on a rounded view.
@interface MBXTileView : UIView
- (void)applyTone:(MBXTone)tone;
@end
@implementation MBXTileView
+ (Class)layerClass{return CAGradientLayer.class;}
- (instancetype)initWithFrame:(CGRect)frame{
 if((self=[super initWithFrame:frame])){
  CAGradientLayer *g=(CAGradientLayer *)self.layer;g.startPoint=CGPointMake(0,0);g.endPoint=CGPointMake(1,1);
  self.layer.cornerRadius=16;self.layer.cornerCurve=kCACornerCurveContinuous;self.layer.borderWidth=0; // a soft round purple orb behind the symbol, no border
 }return self;
}
- (void)applyTone:(MBXTone)tone{
 UIColor *top=MBXToneColor(tone),*deep=MBXToneDeepColor(tone);
 ((CAGradientLayer *)self.layer).colors=@[(id)[top colorWithAlphaComponent:.26].CGColor,(id)[deep colorWithAlphaComponent:.10].CGColor];
}
@end

// SF Symbols carry optical alignment insets. Zero them so every symbol shares
// identical geometry inside its fixed tile.
@interface MBXCenteredIconView : UIImageView @end
@implementation MBXCenteredIconView
- (UIEdgeInsets)alignmentRectInsets{return UIEdgeInsetsZero;}
@end

@interface MBXPrismCell ()
@property(nonatomic,strong,readwrite) UILabel *mybTitleLabel;
@property(nonatomic,strong,readwrite) UILabel *mybDetailLabel;
@property(nonatomic,strong,readwrite) UIImageView *mybIconView;
@property(nonatomic,strong) UIImageView *appIconView;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) MBXTileView *iconBox;
@property(nonatomic,strong) UIView *separator;
@property(nonatomic,strong) UIView *topLight;
@property(nonatomic,strong) UIStackView *words;
@property(nonatomic,strong) UIStackView *row;
@property(nonatomic,strong) UIStackView *trailing;
@property(nonatomic,strong) UIImageView *chevron;
@end

@implementation MBXPrismCell
+ (instancetype)cellForTable:(UITableView *)table{
 MBXPrismCell *cell=[table dequeueReusableCellWithIdentifier:@"MBXPrismCell"];
 if(!cell)cell=[[MBXPrismCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"MBXPrismCell"];
 return cell;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{
 if((self=[super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])){
  (void)style;
  self.backgroundColor=UIColor.clearColor;self.contentView.backgroundColor=UIColor.clearColor;
  self.selectionStyle=UITableViewCellSelectionStyleDefault;
  // The card paints its own pressed state; suppress the system full-width selection fill.
  UIView *clear=[UIView new];clear.backgroundColor=UIColor.clearColor;self.selectedBackgroundView=clear;

  self.panel=[UIView new];self.panel.translatesAutoresizingMaskIntoConstraints=NO;self.panel.backgroundColor=MBXGroupFill(); // one translucent surface per group; no border, no blur, no per-row effects
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateHighlight) name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
  self.panel.layer.cornerRadius=MBXCardRadius;self.panel.layer.cornerCurve=kCACornerCurveContinuous;
  [self.contentView addSubview:self.panel];

  self.topLight=[UIView new];self.topLight.translatesAutoresizingMaskIntoConstraints=NO;self.topLight.backgroundColor=[UIColor colorWithWhite:1 alpha:.09];self.topLight.userInteractionEnabled=NO;
  [self.panel addSubview:self.topLight];

  self.iconBox=[MBXTileView new];self.iconBox.translatesAutoresizingMaskIntoConstraints=NO;[self.iconBox applyTone:MBXToneViolet];
  self.mybIconView=[MBXCenteredIconView new];self.mybIconView.translatesAutoresizingMaskIntoConstraints=NO;self.mybIconView.contentMode=UIViewContentModeScaleAspectFit;self.mybIconView.tintColor=MBXToneColor(MBXToneViolet);
  self.mybIconView.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
  [self.iconBox addSubview:self.mybIconView];
  // Real app icon: fills the tile, clipped to a continuous rounded square; hidden unless an app icon is set.
  self.appIconView=[UIImageView new];self.appIconView.translatesAutoresizingMaskIntoConstraints=NO;self.appIconView.contentMode=UIViewContentModeScaleAspectFill;self.appIconView.clipsToBounds=YES;self.appIconView.layer.cornerRadius=9;self.appIconView.layer.cornerCurve=kCACornerCurveContinuous;self.appIconView.hidden=YES;self.appIconView.isAccessibilityElement=NO;
  [self.iconBox addSubview:self.appIconView];
  [NSLayoutConstraint activateConstraints:@[[self.appIconView.leadingAnchor constraintEqualToAnchor:self.iconBox.leadingAnchor],[self.appIconView.trailingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor],[self.appIconView.topAnchor constraintEqualToAnchor:self.iconBox.topAnchor],[self.appIconView.bottomAnchor constraintEqualToAnchor:self.iconBox.bottomAnchor]]];

  self.mybTitleLabel=[UILabel new];self.mybTitleLabel.font=MBXFont(16,UIFontWeightSemibold);self.mybTitleLabel.textColor=[UIColor colorWithWhite:.95 alpha:1];self.mybTitleLabel.numberOfLines=0;self.mybTitleLabel.adjustsFontForContentSizeCategory=YES;
  self.mybDetailLabel=[UILabel new];self.mybDetailLabel.font=MBXFont(12.5,UIFontWeightRegular);self.mybDetailLabel.textColor=MBXMuted();self.mybDetailLabel.numberOfLines=0;self.mybDetailLabel.adjustsFontForContentSizeCategory=YES;
  self.words=[[UIStackView alloc] initWithArrangedSubviews:@[self.mybTitleLabel,self.mybDetailLabel]];self.words.axis=UILayoutConstraintAxisVertical;self.words.spacing=3;
  [self.words setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

  self.trailing=[UIStackView new];self.trailing.axis=UILayoutConstraintAxisHorizontal;self.trailing.alignment=UIStackViewAlignmentCenter;
  [self.trailing setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  [self.trailing setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

  self.chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];self.chevron.contentMode=UIViewContentModeScaleAspectFit;
  self.chevron.tintColor=[MBXMuted() colorWithAlphaComponent:.7];
  self.chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
  self.chevron.translatesAutoresizingMaskIntoConstraints=NO;
  [self.chevron.widthAnchor constraintEqualToConstant:18].active=YES;[self.chevron.heightAnchor constraintEqualToConstant:20].active=YES;

  self.row=[[UIStackView alloc] initWithArrangedSubviews:@[self.iconBox,self.words,self.trailing]];self.row.translatesAutoresizingMaskIntoConstraints=NO;
  self.row.axis=UILayoutConstraintAxisHorizontal;self.row.alignment=UIStackViewAlignmentCenter;self.row.spacing=MBXTileGap;
  [self.panel addSubview:self.row];

  // Separator starts exactly where the text starts, with or without an icon.
  self.separator=[UIView new];self.separator.translatesAutoresizingMaskIntoConstraints=NO;self.separator.backgroundColor=MBXHairline();self.separator.userInteractionEnabled=NO;
  [self.panel addSubview:self.separator];

  NSLayoutConstraint *tileW=[self.iconBox.widthAnchor constraintEqualToConstant:MBXTileSize],*tileH=[self.iconBox.heightAnchor constraintEqualToConstant:MBXTileSize];
  tileW.priority=tileH.priority=999;
  NSLayoutConstraint *minHeight=[self.row.heightAnchor constraintGreaterThanOrEqualToConstant:MBXTileSize];
  [NSLayoutConstraint activateConstraints:@[
   [self.panel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:MBXMargin],
   [self.panel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-MBXMargin],
   [self.panel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
   [self.panel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4], // every row floats as its own pill
   [self.row.leadingAnchor constraintEqualToAnchor:self.panel.leadingAnchor constant:MBXRowPadH],
   [self.row.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor constant:-MBXRowPadH],
   [self.row.topAnchor constraintEqualToAnchor:self.panel.topAnchor constant:MBXRowPadV],
   [self.row.bottomAnchor constraintEqualToAnchor:self.panel.bottomAnchor constant:-MBXRowPadV],
   minHeight,tileW,tileH,
   [self.mybIconView.centerXAnchor constraintEqualToAnchor:self.iconBox.centerXAnchor],
   [self.mybIconView.centerYAnchor constraintEqualToAnchor:self.iconBox.centerYAnchor],
   [self.mybIconView.widthAnchor constraintEqualToConstant:20],
   [self.mybIconView.heightAnchor constraintEqualToConstant:20],
   [self.separator.leadingAnchor constraintEqualToAnchor:self.words.leadingAnchor],
   [self.separator.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor constant:-MBXRowPadH],
   [self.separator.bottomAnchor constraintEqualToAnchor:self.panel.bottomAnchor],
   [self.separator.heightAnchor constraintEqualToConstant:1.0/UIScreen.mainScreen.scale],
   [self.topLight.leadingAnchor constraintEqualToAnchor:self.panel.leadingAnchor constant:MBXCardRadius],
   [self.topLight.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor constant:-MBXCardRadius],
   [self.topLight.topAnchor constraintEqualToAnchor:self.panel.topAnchor],
   [self.topLight.heightAnchor constraintEqualToConstant:1.0/UIScreen.mainScreen.scale]]];
  _tone=MBXToneViolet;_firstInGroup=YES;_lastInGroup=YES;
  [self applyPosition];[self refreshContent];
 }return self;
}

// Reuse reset: every property a controller may set is returned to its default
// so a recycled card can never leak a switch, tone, colour or position.
- (void)prepareForReuse{
 [super prepareForReuse];self.alpha=1;self.transform=CGAffineTransformIdentity;
 self.mybTitleLabel.text=nil;self.mybTitleLabel.textColor=[UIColor colorWithWhite:.95 alpha:1];self.mybTitleLabel.numberOfLines=0;self.mybTitleLabel.lineBreakMode=NSLineBreakByWordWrapping;
 self.mybDetailLabel.text=nil;self.mybDetailLabel.textColor=MBXMuted();self.mybDetailLabel.numberOfLines=0;
 self.mybIconView.image=nil;self.mybAppIcon=nil;self.tone=MBXToneViolet;
 self.mybAccessoryView=nil;self.mybAccessoryType=UITableViewCellAccessoryNone;
 self.selectionStyle=UITableViewCellSelectionStyleDefault;
 self.firstInGroup=YES;self.lastInGroup=YES;self.accessibilityTraits=UIAccessibilityTraitNone;
 [self updateHighlight];[self refreshContent];
}

- (void)setTone:(MBXTone)tone{_tone=tone;[self.iconBox applyTone:tone];self.mybIconView.tintColor=MBXToneColor(tone);}
- (void)setMybAccessoryView:(UIView *)view{
 if(_mybAccessoryView==view)return;
 for(UIView *v in self.trailing.arrangedSubviews){[self.trailing removeArrangedSubview:v];[v removeFromSuperview];}
 _mybAccessoryView=view;
 if(view){
  view.translatesAutoresizingMaskIntoConstraints=NO;[self.trailing addArrangedSubview:view];
  if([view isKindOfClass:MBXPrismSwitch.class]){[view.widthAnchor constraintEqualToConstant:56].active=YES;[view.heightAnchor constraintEqualToConstant:44].active=YES;
   __weak MBXPrismCell *weakSelf=self; // flipping a switch makes its icon tile pop, so the change is felt as well as seen
   [(UIControl *)view addAction:[UIAction actionWithHandler:^(__unused UIAction *flip){MBXPrismCell *cell=weakSelf;if(!cell||MBXReduceMotion())return;UIView *tile=cell.iconBox;tile.transform=CGAffineTransformMakeScale(.82,.82);[UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.45 initialSpringVelocity:.8 options:UIViewAnimationOptionAllowUserInteraction animations:^{tile.transform=CGAffineTransformIdentity;} completion:nil];}] forControlEvents:UIControlEventValueChanged];}
  else if([view isKindOfClass:UILabel.class]){UILabel *value=(UILabel *)view;value.font=MBXFont(13,UIFontWeightMedium);value.textColor=MBXToneColor(MBXToneViolet);value.numberOfLines=0;value.textAlignment=NSTextAlignmentRight;value.adjustsFontForContentSizeCategory=YES;[view.widthAnchor constraintLessThanOrEqualToConstant:120].active=YES;}
 }
 [self refreshContent];
}
- (void)setMybAccessoryType:(UITableViewCellAccessoryType)type{
 _mybAccessoryType=type;
 BOOL check=type==UITableViewCellAccessoryCheckmark;
 self.chevron.image=[UIImage systemImageNamed:check?@"checkmark.circle.fill":@"chevron.right"];
 self.chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:check?18:12 weight:check?UIImageSymbolWeightRegular:UIImageSymbolWeightSemibold];
 self.chevron.tintColor=check?MBXAccent():[MBXMuted() colorWithAlphaComponent:.7];
 [self refreshContent];
}
- (UIImage *)mybAppIcon{return self.appIconView.image;}
- (void)setMybAppIcon:(UIImage *)image{
 self.appIconView.image=image;self.appIconView.hidden=image==nil;self.mybIconView.hidden=image!=nil;
 // The icon is its own artwork: drop the tone wash behind it.
 if(image)((CAGradientLayer *)self.iconBox.layer).colors=nil;else [self.iconBox applyTone:self.tone];
}
- (void)refreshContent{
 BOOL hideDetail=!self.mybDetailLabel.text.length;if(self.mybDetailLabel.hidden!=hideDetail)self.mybDetailLabel.hidden=hideDetail;
 BOOL hideIcon=self.mybIconView.image==nil&&self.appIconView.image==nil;if(self.iconBox.hidden!=hideIcon)self.iconBox.hidden=hideIcon;
 if(!self.mybAccessoryView){
  BOOL show=self.mybAccessoryType!=UITableViewCellAccessoryNone;
  if(show&&self.chevron.superview!=self.trailing)[self.trailing addArrangedSubview:self.chevron];
  if(!show&&self.chevron.superview){[self.trailing removeArrangedSubview:self.chevron];[self.chevron removeFromSuperview];}
 }
 BOOL hideTrailing=!self.trailing.arrangedSubviews.count;if(self.trailing.hidden!=hideTrailing)self.trailing.hidden=hideTrailing;
 self.accessibilityLabel=[@[self.mybTitleLabel.text?:@"",self.mybDetailLabel.text?:@""] componentsJoinedByString:@". "];
 if([self.mybAccessoryView isKindOfClass:UIControl.class]){self.isAccessibilityElement=NO;self.mybAccessoryView.accessibilityLabel=self.accessibilityLabel;}
 else self.isAccessibilityElement=YES;
}

// Position inside a card. Only corner masking and the hairlines depend on it,
// so it is plain property state, applied immediately, independent of layout.
- (void)applyPosition{
 self.panel.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner;
 self.separator.hidden=YES;
 self.topLight.hidden=YES; // a single soft top edge per group gives depth; there are no other lines
}
- (void)setFirstInGroup:(BOOL)value{_firstInGroup=value;[self applyPosition];}
- (void)setLastInGroup:(BOOL)value{_lastInGroup=value;[self applyPosition];}
- (void)updateHighlight{self.panel.backgroundColor=(self.highlighted||self.selected)&&self.selectionStyle!=UITableViewCellSelectionStyleNone?MBXPanelHighlight():MBXGroupFill();}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (UIView *)mybPanelView{return self.panel;}
- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated{[super setHighlighted:highlighted animated:animated];[UIView animateWithDuration:animated?.16:0 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionBeginFromCurrentState animations:^{[self updateHighlight];if(!MBXReduceMotion()){self.contentView.transform=highlighted?CGAffineTransformMakeScale(.975,.975):CGAffineTransformIdentity;self.chevron.transform=highlighted?CGAffineTransformMakeTranslation(4,0):CGAffineTransformIdentity;self.iconBox.transform=highlighted?CGAffineTransformMakeScale(1.08,1.08):CGAffineTransformIdentity;}} completion:nil];}
- (void)setSelected:(BOOL)selected animated:(BOOL)animated{[super setSelected:selected animated:animated];[UIView animateWithDuration:animated?.25:0 animations:^{[self updateHighlight];}];}
@end
