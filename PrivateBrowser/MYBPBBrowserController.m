#import "MYBPBBrowserController.h"
#import "MYBPBPrivacy.h"
#import "MYBPBProbe.h"
#import <WebKit/WebKit.h>

// One. Browser uses its mint shield over dark plum.
static UIColor *Ink(void){return [UIColor colorWithRed:.043 green:.035 blue:.071 alpha:1];}
static UIColor *Panel(void){return [UIColor colorWithRed:.098 green:.082 blue:.145 alpha:1];}
static UIColor *Mint(void){return [UIColor colorWithRed:.40 green:.85 blue:.71 alpha:1];}
static UIColor *Gold(void){return [UIColor colorWithRed:.89 green:.72 blue:.36 alpha:1];}
static BOOL Animates(void){return !UIAccessibilityIsReduceMotionEnabled();}

// ---- a single tab --------------------------------------------------------------------------------------------------------------------------
@interface MYBPBTab : NSObject
@property(nonatomic,strong) WKWebView *webView;
@end
@implementation MYBPBTab
- (NSString *)title{NSString *t=self.webView.title;if(t.length)return t;NSString *h=self.webView.URL.host;return h.length?h:@"New Tab";}
- (NSString *)host{NSString *h=self.webView.URL.host;if([h hasPrefix:@"www."])h=[h substringFromIndex:4];return h.length?h:@"Start page";}
@end

// ---- tab overview: a grid of cards, tap to switch, close button on every card, Wipe Everything always in reach -----------------------
@protocol MYBPBTabListDelegate <NSObject>
- (NSArray<MYBPBTab *> *)tabListTabs;
- (NSInteger)tabListCurrentIndex;
- (void)tabListDidSelectIndex:(NSInteger)index;
- (void)tabListDidCloseIndex:(NSInteger)index;
- (void)tabListDidRequestNewTab;
- (void)tabListDidRequestWipe;
@end
@interface MYBPBTabCell : UICollectionViewCell
@property(nonatomic,strong) UILabel *titleLabel,*hostLabel;
@property(nonatomic,strong) UIButton *closeButton;
@end
@implementation MYBPBTabCell
- (instancetype)initWithFrame:(CGRect)frame{
 if((self=[super initWithFrame:frame])){
  self.contentView.backgroundColor=Panel();self.contentView.layer.cornerRadius=14;self.contentView.layer.borderWidth=1;self.contentView.layer.borderColor=UIColor.clearColor.CGColor;
  self.titleLabel=[UILabel new];self.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];self.titleLabel.adjustsFontForContentSizeCategory=YES;self.titleLabel.textColor=UIColor.whiteColor;self.titleLabel.numberOfLines=3;
  self.hostLabel=[UILabel new];self.hostLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];self.hostLabel.adjustsFontForContentSizeCategory=YES;self.hostLabel.textColor=[UIColor colorWithWhite:1 alpha:.55];
  self.closeButton=[UIButton buttonWithType:UIButtonTypeSystem];[self.closeButton setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];self.closeButton.tintColor=[UIColor colorWithWhite:1 alpha:.6];self.closeButton.accessibilityLabel=@"Close tab";
  UIStackView *text=[[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel,self.hostLabel]];text.axis=UILayoutConstraintAxisVertical;text.spacing=4;
  for(UIView *v in @[text,self.closeButton]){v.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:v];}
  [NSLayoutConstraint activateConstraints:@[
   [text.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14],[text.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-14],[text.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14],
   [self.closeButton.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],[self.closeButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-6],[self.closeButton.widthAnchor constraintEqualToConstant:44],[self.closeButton.heightAnchor constraintEqualToConstant:44]]];
 }
 return self;
}
@end
@interface MYBPBTabListController : UIViewController <UICollectionViewDataSource,UICollectionViewDelegate>
@property(nonatomic,weak) id<MYBPBTabListDelegate> listDelegate;
@property(nonatomic,strong) UICollectionView *grid;
@end
@implementation MYBPBTabListController
- (void)viewDidLoad{
 [super viewDidLoad];self.view.backgroundColor=Ink();
 UICollectionViewCompositionalLayout *layout=[[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger s,id<NSCollectionLayoutEnvironment> env){
  (void)s;NSInteger columns=env.container.effectiveContentSize.width>600?3:2;
  NSCollectionLayoutItem *item=[NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0/columns] heightDimension:[NSCollectionLayoutDimension estimatedDimension:130]]];
  item.contentInsets=NSDirectionalEdgeInsetsMake(6,6,6,6);
  NSCollectionLayoutGroup *group=[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:[NSCollectionLayoutDimension estimatedDimension:130]] subitem:item count:columns];
  NSCollectionLayoutSection *section=[NSCollectionLayoutSection sectionWithGroup:group];section.contentInsets=NSDirectionalEdgeInsetsMake(8,10,8,10);return section;}];
 self.grid=[[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];self.grid.backgroundColor=UIColor.clearColor;self.grid.dataSource=self;self.grid.delegate=self;
 [self.grid registerClass:MYBPBTabCell.class forCellWithReuseIdentifier:@"tab"];self.grid.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:self.grid];
 UIButton *wipe=[UIButton buttonWithType:UIButtonTypeSystem];wipe.translatesAutoresizingMaskIntoConstraints=NO;
 UIButtonConfiguration *cfg=[UIButtonConfiguration filledButtonConfiguration];cfg.title=@"Wipe Everything";cfg.image=[UIImage systemImageNamed:@"flame.fill"];cfg.imagePadding=8;cfg.baseBackgroundColor=Gold();cfg.baseForegroundColor=Ink();cfg.cornerStyle=UIButtonConfigurationCornerStyleCapsule;wipe.configuration=cfg;
 [wipe addTarget:self action:@selector(wipeTapped) forControlEvents:UIControlEventTouchUpInside];wipe.accessibilityHint=@"Closes every tab and deletes everything this browser holds";[self.view addSubview:wipe];
 UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[[self.grid.topAnchor constraintEqualToAnchor:safe.topAnchor],[self.grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.grid.bottomAnchor constraintEqualToAnchor:wipe.topAnchor constant:-8],
  [wipe.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[wipe.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],[wipe.heightAnchor constraintGreaterThanOrEqualToConstant:48],[wipe.widthAnchor constraintGreaterThanOrEqualToConstant:220]]];
 self.title=@"Tabs";
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addTapped)];
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
 self.navigationItem.rightBarButtonItem.accessibilityLabel=@"New tab";
}
- (void)addTapped{[self.listDelegate tabListDidRequestNewTab];[self dismissViewControllerAnimated:YES completion:nil];}
- (void)doneTapped{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)wipeTapped{[self dismissViewControllerAnimated:YES completion:^{[self.listDelegate tabListDidRequestWipe];}];}
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s{(void)cv;(void)s;return (NSInteger)[self.listDelegate tabListTabs].count;}
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip{
 MYBPBTabCell *cell=[cv dequeueReusableCellWithReuseIdentifier:@"tab" forIndexPath:ip];MYBPBTab *tab=[self.listDelegate tabListTabs][(NSUInteger)ip.item];
 cell.titleLabel.text=tab.title;cell.hostLabel.text=tab.host;
 BOOL current=ip.item==[self.listDelegate tabListCurrentIndex];cell.contentView.layer.borderColor=current?Mint().CGColor:UIColor.clearColor.CGColor;
 cell.isAccessibilityElement=NO;cell.accessibilityElements=@[cell.titleLabel,cell.hostLabel,cell.closeButton];
 [cell.closeButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];cell.closeButton.tag=ip.item;[cell.closeButton addTarget:self action:@selector(closeTapped:) forControlEvents:UIControlEventTouchUpInside];
 return cell;
}
- (void)closeTapped:(UIButton *)b{[self.listDelegate tabListDidCloseIndex:b.tag];[self.grid reloadData];}
- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip{(void)cv;[self.listDelegate tabListDidSelectIndex:ip.item];[self dismissViewControllerAnimated:YES completion:nil];}
@end

// ---- Privacy Check screen ----------------------------------------------------------------------------------------------------------------
@interface MYBPBCheckController : UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *results;
@property(nonatomic,assign) BOOL running;
@end
@implementation MYBPBCheckController
- (instancetype)init{return [super initWithStyle:UITableViewStyleInsetGrouped];}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"Privacy Check";self.tableView.backgroundColor=Ink();self.results=@[];
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Run" style:UIBarButtonItemStyleDone target:self action:@selector(run)];
}
- (void)done{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)run{
 if(self.running)return;self.running=YES;self.results=@[];self.navigationItem.rightBarButtonItem.enabled=NO;[self.tableView reloadData];
 __weak typeof(self) weak=self;
 [MYBPBProbe runWithProgress:^(NSArray<NSDictionary *> *results,BOOL finished){typeof(self) me=weak;if(!me)return;me.results=results;if(finished){me.running=NO;me.navigationItem.rightBarButtonItem.enabled=YES;}[me.tableView reloadData];}];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv{(void)tv;return 2;}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s{(void)tv;return s==0?1:(NSInteger)self.results.count;}
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s{(void)tv;return s==1&&self.results.count?(self.running?@"CHECKING...":@"RESULTS"):nil;}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s{
 (void)tv;if(s!=1||self.running||!self.results.count)return nil;
 NSUInteger failed=0;for(NSDictionary *r in self.results)if([r[@"status"] isEqual:@"fail"])failed++;
 return failed?[NSString stringWithFormat:@"%lu check%@ failed. Do not rely on this browser for private browsing until that is fixed.",(unsigned long)failed,failed==1?@"":@"s"]:@"Every check passed on this iPhone just now. The items marked as information are things iOS controls and this app cannot change.";
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip{
 UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];cell.backgroundColor=Panel();
 cell.textLabel.textColor=UIColor.whiteColor;cell.detailTextLabel.textColor=[UIColor colorWithWhite:1 alpha:.6];cell.textLabel.numberOfLines=0;cell.detailTextLabel.numberOfLines=0;
 cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
 if(ip.section==0){
  cell.textLabel.text=self.running?@"Checking...":(self.results.count?@"Run Again":@"Run Privacy Check");
  cell.detailTextLabel.text=@"Loads test pages from inside this app and checks what the test server really received: cookies, site storage, a second tab, a third-party request, and Wipe Everything. Nothing leaves this iPhone.";
  cell.textLabel.textColor=Mint();cell.imageView.image=[UIImage systemImageNamed:@"checkmark.shield"];cell.imageView.tintColor=Mint();return cell;
 }
 NSDictionary *r=self.results[(NSUInteger)ip.row];NSString *status=r[@"status"];
 cell.textLabel.text=r[@"title"];cell.detailTextLabel.text=r[@"detail"];
 cell.imageView.image=[UIImage systemImageNamed:[status isEqual:@"pass"]?@"checkmark.circle.fill":[status isEqual:@"fail"]?@"xmark.octagon.fill":@"info.circle"];
 cell.imageView.tintColor=[status isEqual:@"pass"]?[UIColor colorWithRed:.4 green:.8 blue:.55 alpha:1]:[status isEqual:@"fail"]?[UIColor colorWithRed:.95 green:.4 blue:.4 alpha:1]:[UIColor colorWithWhite:1 alpha:.6];
 cell.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",r[@"title"],[status isEqual:@"pass"]?@"passed":[status isEqual:@"fail"]?@"failed":@"information"];
 return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip{[tv deselectRowAtIndexPath:ip animated:YES];if(ip.section==0)[self run];}
@end

// ---- the browser -------------------------------------------------------------------------------------------------------------------------------
static NSString *const kObserved[]={@"estimatedProgress",@"title",@"URL",@"canGoBack",@"canGoForward",@"loading"};
@interface MYBPBBrowserController () <UITextFieldDelegate,WKNavigationDelegate,WKUIDelegate,MYBPBTabListDelegate>
@property(nonatomic,strong) NSMutableArray<MYBPBTab *> *tabs;
@property(nonatomic) NSInteger currentIndex;
@property(nonatomic,strong) UIView *webContainer,*emptyView,*failureView;
@property(nonatomic,strong) UILabel *failureTitle,*failureDetail,*countLabel,*emptyTitle;
@property(nonatomic,strong) UITextField *addressField;
@property(nonatomic,strong) UIImageView *fieldIcon;
@property(nonatomic,strong) UIButton *backButton,*forwardButton,*tabsButton,*loadButton;
@property(nonatomic,strong) UIProgressView *progressView;
@property(nonatomic,assign) BOOL prepared;
@end

@implementation MYBPBBrowserController

+ (void)purgeEphemeralData{[MYBPBPrivacy wipe:nil];}

- (UIStatusBarStyle)preferredStatusBarStyle{return UIStatusBarStyleLightContent;}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.view.backgroundColor=Ink();self.view.tintColor=Mint();self.tabs=[NSMutableArray array];self.currentIndex=-1;
 [self buildChrome];
 [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appWillResign) name:UIApplicationWillResignActiveNotification object:nil];
 [self prepareAndOpen];
}
// Cookies off is not optional: the first page is not opened until the rule that blocks them exists, and if it cannot be built nothing loads.
- (void)prepareAndOpen{
 self.failureView.hidden=YES;
 __weak typeof(self) weak=self;
 [MYBPBPrivacy prepare:^(NSError *error){
  typeof(self) me=weak;if(!me)return;
  if(error){[me showFailureTitle:@"Private browsing is not available" detail:@"The cookie-blocking rule could not be built, so this browser will not load pages. Nothing was loaded." retry:YES];return;}
  me.prepared=YES;[me openNewTabWithConfiguration:nil request:nil makeCurrent:YES];
 }];
}
- (void)appWillResign{for(MYBPBTab *tab in self.tabs)[tab.webView setAllMediaPlaybackSuspended:YES completionHandler:nil];}

// ---- chrome ----------------------------------------------------------------------------------------------------------------------------------------
- (void)buildChrome{
 UIView *top=[UIView new];top.backgroundColor=Ink();top.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:top];
 UIView *capsule=[UIView new];capsule.backgroundColor=Panel();capsule.layer.cornerRadius=12;capsule.translatesAutoresizingMaskIntoConstraints=NO;[top addSubview:capsule];
 self.fieldIcon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];self.fieldIcon.tintColor=[UIColor colorWithWhite:1 alpha:.5];self.fieldIcon.contentMode=UIViewContentModeScaleAspectFit;self.fieldIcon.translatesAutoresizingMaskIntoConstraints=NO;self.fieldIcon.isAccessibilityElement=NO;
 self.addressField=[UITextField new];self.addressField.translatesAutoresizingMaskIntoConstraints=NO;
 self.addressField.textColor=UIColor.whiteColor;self.addressField.tintColor=Mint();self.addressField.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];self.addressField.adjustsFontForContentSizeCategory=YES;
 self.addressField.attributedPlaceholder=[[NSAttributedString alloc] initWithString:@"Search or enter address" attributes:@{NSForegroundColorAttributeName:[UIColor colorWithWhite:1 alpha:.4]}];
 self.addressField.keyboardType=UIKeyboardTypeWebSearch;self.addressField.autocapitalizationType=UITextAutocapitalizationTypeNone;self.addressField.autocorrectionType=UITextAutocorrectionTypeNo;self.addressField.spellCheckingType=UITextSpellCheckingTypeNo;
 self.addressField.smartQuotesType=UITextSmartQuotesTypeNo;self.addressField.smartDashesType=UITextSmartDashesTypeNo;self.addressField.returnKeyType=UIReturnKeyGo;self.addressField.clearButtonMode=UITextFieldViewModeWhileEditing;self.addressField.delegate=self;
 self.addressField.accessibilityLabel=@"Address or search";self.addressField.keyboardAppearance=UIKeyboardAppearanceDark;
 self.loadButton=[UIButton buttonWithType:UIButtonTypeSystem];self.loadButton.tintColor=Mint();self.loadButton.translatesAutoresizingMaskIntoConstraints=NO;[self.loadButton addTarget:self action:@selector(reloadOrStop) forControlEvents:UIControlEventTouchUpInside];
 [self setLoading:NO];
 for(UIView *v in @[self.fieldIcon,self.addressField,self.loadButton])[capsule addSubview:v];
 self.progressView=[UIProgressView new];self.progressView.progressTintColor=Mint();self.progressView.trackTintColor=UIColor.clearColor;self.progressView.translatesAutoresizingMaskIntoConstraints=NO;self.progressView.alpha=0;[top addSubview:self.progressView];
 self.webContainer=[UIView new];self.webContainer.backgroundColor=Ink();self.webContainer.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:self.webContainer];
 [self buildEmptyAndFailure];
 UIView *bottom=[UIView new];bottom.backgroundColor=Ink();bottom.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:bottom];
 UIView *dock=[UIView new];dock.backgroundColor=Panel();dock.layer.cornerRadius=21;dock.layer.cornerCurve=kCACornerCurveContinuous;dock.layer.borderWidth=1;dock.layer.borderColor=[Mint() colorWithAlphaComponent:.15].CGColor;dock.translatesAutoresizingMaskIntoConstraints=NO;[bottom addSubview:dock];
 self.backButton=[self toolbarButton:@"chevron.left" label:@"Back" action:@selector(goBack)];
 self.forwardButton=[self toolbarButton:@"chevron.right" label:@"Forward" action:@selector(goForward)];
 UIButton *plus=[self toolbarButton:@"plus" label:@"New tab" action:@selector(newTabTapped)];
 self.tabsButton=[self toolbarButton:nil label:@"Tabs" action:@selector(showTabs)];
 self.countLabel=[UILabel new];self.countLabel.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];self.countLabel.textColor=Mint();self.countLabel.textAlignment=NSTextAlignmentCenter;self.countLabel.backgroundColor=[Mint() colorWithAlphaComponent:.10];self.countLabel.layer.borderWidth=1;self.countLabel.layer.borderColor=[Mint() colorWithAlphaComponent:.55].CGColor;self.countLabel.layer.cornerRadius=7;self.countLabel.clipsToBounds=YES;self.countLabel.translatesAutoresizingMaskIntoConstraints=NO;[self.tabsButton addSubview:self.countLabel];
 [NSLayoutConstraint activateConstraints:@[[self.countLabel.centerXAnchor constraintEqualToAnchor:self.tabsButton.centerXAnchor],[self.countLabel.centerYAnchor constraintEqualToAnchor:self.tabsButton.centerYAnchor],[self.countLabel.widthAnchor constraintEqualToConstant:27],[self.countLabel.heightAnchor constraintEqualToConstant:24]]];
 UIButton *wipe=[self toolbarButton:@"flame" label:@"Wipe Everything" action:@selector(wipeEverything)];
 UIButton *menu=[self toolbarButton:@"ellipsis" label:@"More" action:nil];
 menu.menu=[UIMenu menuWithChildren:@[
  [UIAction actionWithTitle:@"Privacy Check" image:[UIImage systemImageNamed:@"checkmark.shield"] identifier:nil handler:^(UIAction *a){(void)a;[self showCheck];}],
  [UIAction actionWithTitle:@"New Tab" image:[UIImage systemImageNamed:@"plus"] identifier:nil handler:^(UIAction *a){(void)a;[self newTabTapped];}]]];
 menu.showsMenuAsPrimaryAction=YES;
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[self.backButton,self.forwardButton,plus,self.tabsButton,wipe,menu]];stack.distribution=UIStackViewDistributionFillEqually;stack.translatesAutoresizingMaskIntoConstraints=NO;[dock addSubview:stack];
 UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[
  [top.topAnchor constraintEqualToAnchor:safe.topAnchor],[top.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[top.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[top.heightAnchor constraintEqualToConstant:56],
  [capsule.leadingAnchor constraintEqualToAnchor:top.leadingAnchor constant:12],[capsule.trailingAnchor constraintEqualToAnchor:top.trailingAnchor constant:-12],[capsule.centerYAnchor constraintEqualToAnchor:top.centerYAnchor],[capsule.heightAnchor constraintEqualToConstant:42],
  [self.fieldIcon.leadingAnchor constraintEqualToAnchor:capsule.leadingAnchor constant:12],[self.fieldIcon.centerYAnchor constraintEqualToAnchor:capsule.centerYAnchor],[self.fieldIcon.widthAnchor constraintEqualToConstant:16],
  [self.addressField.leadingAnchor constraintEqualToAnchor:self.fieldIcon.trailingAnchor constant:8],[self.addressField.topAnchor constraintEqualToAnchor:capsule.topAnchor],[self.addressField.bottomAnchor constraintEqualToAnchor:capsule.bottomAnchor],[self.addressField.trailingAnchor constraintEqualToAnchor:self.loadButton.leadingAnchor],
  [self.loadButton.trailingAnchor constraintEqualToAnchor:capsule.trailingAnchor],[self.loadButton.topAnchor constraintEqualToAnchor:capsule.topAnchor],[self.loadButton.bottomAnchor constraintEqualToAnchor:capsule.bottomAnchor],[self.loadButton.widthAnchor constraintEqualToConstant:44],
  [self.progressView.leadingAnchor constraintEqualToAnchor:top.leadingAnchor],[self.progressView.trailingAnchor constraintEqualToAnchor:top.trailingAnchor],[self.progressView.bottomAnchor constraintEqualToAnchor:top.bottomAnchor],[self.progressView.heightAnchor constraintEqualToConstant:2],
  [self.webContainer.topAnchor constraintEqualToAnchor:top.bottomAnchor],[self.webContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.webContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.webContainer.bottomAnchor constraintEqualToAnchor:bottom.topAnchor],
  [bottom.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[bottom.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[bottom.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],[bottom.topAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-62],
  [dock.topAnchor constraintEqualToAnchor:bottom.topAnchor constant:5],[dock.leadingAnchor constraintEqualToAnchor:bottom.leadingAnchor constant:12],[dock.trailingAnchor constraintEqualToAnchor:bottom.trailingAnchor constant:-12],[dock.heightAnchor constraintEqualToConstant:50],
  [stack.topAnchor constraintEqualToAnchor:dock.topAnchor],[stack.leadingAnchor constraintEqualToAnchor:dock.leadingAnchor constant:3],[stack.trailingAnchor constraintEqualToAnchor:dock.trailingAnchor constant:-3],[stack.bottomAnchor constraintEqualToAnchor:dock.bottomAnchor]]];
}
- (void)buildEmptyAndFailure{
 self.emptyView=[UIView new];self.emptyView.translatesAutoresizingMaskIntoConstraints=NO;[self.webContainer addSubview:self.emptyView];
 UIImageView *icon=[[UIImageView alloc] initWithImage:[[UIImage imageNamed:@"BrowserShield"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]];icon.tintColor=Mint();icon.contentMode=UIViewContentModeScaleAspectFit;icon.isAccessibilityElement=NO;
 self.emptyTitle=[UILabel new];self.emptyTitle.text=@"One. Browser";self.emptyTitle.font=[UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:34 weight:UIFontWeightBold]];self.emptyTitle.adjustsFontForContentSizeCategory=YES;self.emptyTitle.numberOfLines=0;self.emptyTitle.textAlignment=NSTextAlignmentCenter;self.emptyTitle.textColor=UIColor.whiteColor;
 UILabel *body=[UILabel new];body.text=@"Private by default. Your tabs and browsing history aren’t saved. Tap the flame to clear this session.";body.numberOfLines=0;body.textAlignment=NSTextAlignmentCenter;body.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];body.adjustsFontForContentSizeCategory=YES;body.textColor=[UIColor colorWithWhite:1 alpha:.6];
 UIButton *search=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *searchStyle=[UIButtonConfiguration tintedButtonConfiguration];searchStyle.title=@"Search the web";searchStyle.image=[UIImage systemImageNamed:@"magnifyingglass"];searchStyle.imagePadding=9;searchStyle.baseForegroundColor=Mint();searchStyle.cornerStyle=UIButtonConfigurationCornerStyleCapsule;search.configuration=searchStyle;
 [search addTarget:self action:@selector(focusAddress) forControlEvents:UIControlEventTouchUpInside];
 UIStackView *col=[[UIStackView alloc] initWithArrangedSubviews:@[icon,self.emptyTitle,body,search]];col.axis=UILayoutConstraintAxisVertical;col.alignment=UIStackViewAlignmentCenter;col.spacing=12;col.translatesAutoresizingMaskIntoConstraints=NO;[self.emptyView addSubview:col];
 self.failureView=[UIView new];self.failureView.translatesAutoresizingMaskIntoConstraints=NO;self.failureView.backgroundColor=Ink();self.failureView.hidden=YES;[self.webContainer addSubview:self.failureView];
 UIImageView *warn=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"exclamationmark.triangle"]];warn.tintColor=Gold();warn.isAccessibilityElement=NO;
 self.failureTitle=[UILabel new];self.failureTitle.font=[UIFont preferredFontForTextStyle:UIFontTextStyleTitle3];self.failureTitle.adjustsFontForContentSizeCategory=YES;self.failureTitle.textColor=UIColor.whiteColor;self.failureTitle.numberOfLines=0;self.failureTitle.textAlignment=NSTextAlignmentCenter;
 self.failureDetail=[UILabel new];self.failureDetail.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];self.failureDetail.adjustsFontForContentSizeCategory=YES;self.failureDetail.textColor=[UIColor colorWithWhite:1 alpha:.6];self.failureDetail.numberOfLines=0;self.failureDetail.textAlignment=NSTextAlignmentCenter;
 UIButton *retry=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *cfg=[UIButtonConfiguration tintedButtonConfiguration];cfg.title=@"Try Again";cfg.baseForegroundColor=Mint();retry.configuration=cfg;[retry addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];
 UIStackView *fcol=[[UIStackView alloc] initWithArrangedSubviews:@[warn,self.failureTitle,self.failureDetail,retry]];fcol.axis=UILayoutConstraintAxisVertical;fcol.alignment=UIStackViewAlignmentCenter;fcol.spacing=12;fcol.translatesAutoresizingMaskIntoConstraints=NO;[self.failureView addSubview:fcol];
 [NSLayoutConstraint activateConstraints:@[
  [self.emptyView.topAnchor constraintEqualToAnchor:self.webContainer.topAnchor],[self.emptyView.bottomAnchor constraintEqualToAnchor:self.webContainer.bottomAnchor],[self.emptyView.leadingAnchor constraintEqualToAnchor:self.webContainer.leadingAnchor],[self.emptyView.trailingAnchor constraintEqualToAnchor:self.webContainer.trailingAnchor],
  [col.centerXAnchor constraintEqualToAnchor:self.emptyView.centerXAnchor],[col.centerYAnchor constraintEqualToAnchor:self.emptyView.centerYAnchor constant:-30],[col.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.emptyView.leadingAnchor constant:32],[col.trailingAnchor constraintLessThanOrEqualToAnchor:self.emptyView.trailingAnchor constant:-32],[icon.heightAnchor constraintEqualToConstant:66],[icon.widthAnchor constraintEqualToConstant:66],
  [self.failureView.topAnchor constraintEqualToAnchor:self.webContainer.topAnchor],[self.failureView.bottomAnchor constraintEqualToAnchor:self.webContainer.bottomAnchor],[self.failureView.leadingAnchor constraintEqualToAnchor:self.webContainer.leadingAnchor],[self.failureView.trailingAnchor constraintEqualToAnchor:self.webContainer.trailingAnchor],
  [fcol.centerXAnchor constraintEqualToAnchor:self.failureView.centerXAnchor],[fcol.centerYAnchor constraintEqualToAnchor:self.failureView.centerYAnchor constant:-30],[fcol.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.failureView.leadingAnchor constant:32],[fcol.trailingAnchor constraintLessThanOrEqualToAnchor:self.failureView.trailingAnchor constant:-32],[warn.heightAnchor constraintEqualToConstant:40],[warn.widthAnchor constraintEqualToConstant:40]]];
}
- (UIButton *)toolbarButton:(NSString *)image label:(NSString *)label action:(SEL)action{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];if(image)[b setImage:[UIImage systemImageNamed:image] forState:UIControlStateNormal];b.tintColor=Mint();b.accessibilityLabel=label;
 if(action)[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (void)focusAddress{[self.addressField becomeFirstResponder];}
- (void)setLoading:(BOOL)loading{
 [self.loadButton setImage:[UIImage systemImageNamed:loading?@"xmark":@"arrow.clockwise"] forState:UIControlStateNormal];self.loadButton.accessibilityLabel=loading?@"Stop loading":@"Reload";
}
- (void)showFailureTitle:(NSString *)title detail:(NSString *)detail retry:(BOOL)retry{
 (void)retry;self.failureTitle.text=title;self.failureDetail.text=detail;self.failureView.hidden=NO;[self.webContainer bringSubviewToFront:self.failureView];
}
- (void)retryTapped{
 self.failureView.hidden=YES;
 if(!self.prepared){[self prepareAndOpen];return;}
 [self.currentTab.webView reload];
}

// ---- tabs ------------------------------------------------------------------------------------------------------------------------------------------
- (MYBPBTab *)currentTab{return (self.currentIndex>=0&&self.currentIndex<(NSInteger)self.tabs.count)?self.tabs[(NSUInteger)self.currentIndex]:nil;}
- (void)observe:(WKWebView *)webView{for(size_t i=0;i<sizeof kObserved/sizeof kObserved[0];i++)[webView addObserver:self forKeyPath:kObserved[i] options:NSKeyValueObservingOptionNew context:NULL];}
- (void)unobserve:(WKWebView *)webView{for(size_t i=0;i<sizeof kObserved/sizeof kObserved[0];i++)[webView removeObserver:self forKeyPath:kObserved[i]];}
- (WKWebView *)makeWebView:(WKWebViewConfiguration *)supplied{
 // A page that opens a window gets the configuration WebKit hands us, so it stays in the same group; the privacy settings are re-applied to it regardless.
 WKWebViewConfiguration *config=supplied?:[MYBPBPrivacy configuration];
 if(supplied){config.websiteDataStore=MYBPBPrivacy.dataStore;if(![MYBPBPrivacy ready]){return nil;}}
 WKWebView *webView=[[WKWebView alloc] initWithFrame:self.webContainer.bounds configuration:config];
 webView.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 webView.navigationDelegate=self;   // wrapped transparently by MYbloXX's Shield hook once injected into this app
 webView.UIDelegate=self;
 webView.allowsBackForwardNavigationGestures=YES;webView.allowsLinkPreview=NO;   // no link previews: they would load a page nobody chose to open
 webView.opaque=NO;webView.backgroundColor=Ink();webView.scrollView.backgroundColor=Ink();webView.accessibilityLabel=@"Web page";
 [self observe:webView];return webView;
}
- (void)openNewTabWithConfiguration:(WKWebViewConfiguration *)supplied request:(NSURLRequest *)request makeCurrent:(BOOL)makeCurrent{
 if(!self.prepared)return;
 WKWebView *webView=[self makeWebView:supplied];if(!webView)return;
 MYBPBTab *tab=[MYBPBTab new];tab.webView=webView;[self.tabs addObject:tab];
 if(request)[webView loadRequest:request];
 if(makeCurrent)[self switchToIndex:(NSInteger)self.tabs.count-1];else [self refreshChrome];
}
- (void)switchToIndex:(NSInteger)index{
 if(index<0||index>=(NSInteger)self.tabs.count)return;
 [self.currentTab.webView removeFromSuperview];
 self.currentIndex=index;self.failureView.hidden=YES;
 WKWebView *webView=self.currentTab.webView;webView.frame=self.webContainer.bounds;
 [self.webContainer insertSubview:webView belowSubview:self.emptyView];
 [self refreshChrome];
}
- (void)closeIndex:(NSInteger)index{
 if(index<0||index>=(NSInteger)self.tabs.count)return;
 MYBPBTab *tab=self.tabs[(NSUInteger)index];[self unobserve:tab.webView];[tab.webView stopLoading];[tab.webView removeFromSuperview];[self.tabs removeObjectAtIndex:(NSUInteger)index];
 if(!self.tabs.count){self.currentIndex=-1;[self openNewTabWithConfiguration:nil request:nil makeCurrent:YES];return;}
 NSInteger next=MIN(index,(NSInteger)self.tabs.count-1);
 if(index<self.currentIndex)self.currentIndex-=1;
 if(index==self.currentIndex||self.currentIndex<0||self.currentIndex>=(NSInteger)self.tabs.count){self.currentIndex=-1;[self switchToIndex:next];}else [self refreshChrome];
}
- (void)newTabTapped{[self openNewTabWithConfiguration:nil request:nil makeCurrent:YES];[self.addressField becomeFirstResponder];}
- (void)showTabs{
 MYBPBTabListController *list=[MYBPBTabListController new];list.listDelegate=self;
 UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:list];nav.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;nav.modalPresentationStyle=UIModalPresentationPageSheet;
 [self presentViewController:nav animated:Animates() completion:nil];
}
- (void)showCheck{
 UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:[MYBPBCheckController new]];nav.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 [self presentViewController:nav animated:Animates() completion:nil];
}
- (NSArray<MYBPBTab *> *)tabListTabs{return self.tabs;}
- (NSInteger)tabListCurrentIndex{return self.currentIndex;}
- (void)tabListDidSelectIndex:(NSInteger)index{[self switchToIndex:index];}
- (void)tabListDidCloseIndex:(NSInteger)index{[self closeIndex:index];}
- (void)tabListDidRequestNewTab{[self newTabTapped];}
- (void)tabListDidRequestWipe{[self wipeEverything];}

// ---- Wipe Everything -----------------------------------------------------------------------------------------------------------------------------
// Closes every tab, deletes everything the shared store and the URL cache hold, and opens one blank tab. It does not wait
// for the app to quit.
- (void)wipeEverything{
 UIAlertController *confirm=[UIAlertController alertControllerWithTitle:@"Wipe Everything?" message:@"Closes every tab and deletes everything this browser holds in memory. This can’t be undone." preferredStyle:UIAlertControllerStyleAlert];
 __weak typeof(self) weak=self;
 [confirm addAction:[UIAlertAction actionWithTitle:@"Wipe Everything" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){(void)a;[weak performWipe];}]];
 [confirm addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 [self presentViewController:confirm animated:Animates() completion:nil];
}
- (void)performWipe{
 for(MYBPBTab *tab in self.tabs){[self unobserve:tab.webView];[tab.webView stopLoading];[tab.webView removeFromSuperview];}
 [self.tabs removeAllObjects];self.currentIndex=-1;self.addressField.text=@"";self.failureView.hidden=YES;[self refreshChrome];
 __weak typeof(self) weak=self;
 [MYBPBPrivacy wipe:^{[weak openNewTabWithConfiguration:nil request:nil makeCurrent:YES];}];
}

// ---- navigation and address ------------------------------------------------------------------------------------------------------------------
- (void)goBack{[self.currentTab.webView goBack];}
- (void)goForward{[self.currentTab.webView goForward];}
- (void)reloadOrStop{
 WKWebView *web=self.currentTab.webView;if(!web)return;
 if(web.loading){[web stopLoading];return;}
 if(web.URL)[web reload];else if(self.addressField.text.length)[self textFieldShouldReturn:self.addressField];
}
- (void)refreshChrome{
 WKWebView *web=self.currentTab.webView;
 self.backButton.enabled=web.canGoBack;self.forwardButton.enabled=web.canGoForward;self.backButton.alpha=web.canGoBack?1:.3;self.forwardButton.alpha=web.canGoForward?1:.3;
 self.countLabel.text=self.tabs.count>99?@"99+":[NSString stringWithFormat:@"%lu",(unsigned long)self.tabs.count];self.tabsButton.accessibilityValue=[NSString stringWithFormat:@"%lu open",(unsigned long)self.tabs.count];
 if(!self.addressField.isFirstResponder){
  NSString *host=web.URL.host;if([host hasPrefix:@"www."])host=[host substringFromIndex:4];
  self.addressField.text=web.URL?(host.length?host:web.URL.absoluteString):@"";
  BOOL secure=[web.URL.scheme isEqual:@"https"];
  self.fieldIcon.image=[UIImage systemImageNamed:web.URL?(secure?@"lock.fill":@"exclamationmark.triangle"):@"magnifyingglass"];
  self.fieldIcon.tintColor=web.URL&&!secure?Gold():[UIColor colorWithWhite:1 alpha:.5];
 }
 BOOL browsing=web.loading||(web.URL!=nil&&![web.URL.absoluteString isEqualToString:@"about:blank"]);
 self.emptyView.hidden=browsing;
 web.accessibilityElementsHidden=!browsing;
 [self setLoading:web.loading];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context{
 (void)change;(void)context;
 if(object!=self.currentTab.webView)return;
 if([keyPath isEqualToString:@"estimatedProgress"]){
  float p=(float)self.currentTab.webView.estimatedProgress;
  void(^apply)(void)=^{self.progressView.alpha=p>=1?0:1;[self.progressView setProgress:p animated:Animates()];};
  if(Animates())[UIView animateWithDuration:.2 animations:apply];else apply();
  return;
 }
 [self refreshChrome];
}
- (BOOL)textFieldShouldBeginEditing:(UITextField *)textField{
 textField.text=self.currentTab.webView.URL.absoluteString?:@"";
 dispatch_async(dispatch_get_main_queue(),^{[textField selectAll:nil];});return YES;
}
- (void)textFieldDidEndEditing:(UITextField *)textField{(void)textField;[self refreshChrome];}
- (BOOL)textFieldShouldReturn:(UITextField *)textField{
 NSString *text=[textField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 [textField resignFirstResponder];if(!text.length)return YES;
 if(!self.currentTab)[self openNewTabWithConfiguration:nil request:nil makeCurrent:YES];
 self.failureView.hidden=YES;
 [self.currentTab.webView loadRequest:[NSURLRequest requestWithURL:[self urlForAddressBarText:text]]];
 return YES;
}
// A bare address goes straight through; anything else is a DuckDuckGo search. No MYbloXX search or telemetry is involved.
- (NSURL *)urlForAddressBarText:(NSString *)text{
 BOOL looksLikeURL=[text containsString:@"."]&&![text containsString:@" "];NSString *withScheme=text;
 if(looksLikeURL&&![text.lowercaseString hasPrefix:@"http://"]&&![text.lowercaseString hasPrefix:@"https://"])withScheme=[@"https://" stringByAppendingString:text];
 NSURL *candidate=looksLikeURL?[NSURL URLWithString:withScheme]:nil;if(candidate&&candidate.host.length)return candidate;
 NSString *encoded=[text stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]?:text;
 return [NSURL URLWithString:[NSString stringWithFormat:@"https://duckduckgo.com/html/?q=%@",encoded]];
}

// ---- WKNavigationDelegate: links, loading, failure ---------------------------------------------------------------------------------------
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void(^)(WKNavigationActionPolicy))decisionHandler{
 (void)webView;NSString *scheme=action.request.URL.scheme.lowercaseString;
 // Web pages and blank pages load here. A link to another app (tel:, mailto:, an App Store or custom scheme) is refused: opening one would leave the private session and hand the link to the system.
 if(!scheme.length||[@[@"http",@"https",@"about",@"blob",@"data"] containsObject:scheme]){decisionHandler(WKNavigationActionPolicyAllow);return;}
 decisionHandler(WKNavigationActionPolicyCancel);
 UIAlertController *note=[UIAlertController alertControllerWithTitle:@"Link not opened" message:@"This link opens another app. Private browsing does not hand links to other apps." preferredStyle:UIAlertControllerStyleAlert];
 [note addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
 if(!self.presentedViewController)[self presentViewController:note animated:Animates() completion:nil];
}
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation{(void)navigation;if(webView==self.currentTab.webView)self.failureView.hidden=YES;}
- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation{(void)navigation;if(webView==self.currentTab.webView)[self refreshChrome];}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation{(void)navigation;if(webView==self.currentTab.webView)[self refreshChrome];}
- (void)failed:(WKWebView *)webView error:(NSError *)error{
 if(webView!=self.currentTab.webView||error.code==NSURLErrorCancelled)return;
 NSString *why=error.code==NSURLErrorNotConnectedToInternet?@"You are offline.":error.code==NSURLErrorTimedOut?@"The page took too long to respond.":error.code==NSURLErrorCannotFindHost?@"That address could not be found.":@"The page could not be loaded.";
 [self showFailureTitle:@"Can’t open this page" detail:why retry:YES];[self refreshChrome];
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error{(void)navigation;[self failed:webView error:error];}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error{(void)navigation;[self failed:webView error:error];}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView{
 if(webView!=self.currentTab.webView)return;
 [self showFailureTitle:@"The page stopped" detail:@"It used too much memory or crashed. Try again." retry:YES];
}

// ---- WKUIDelegate: new windows become tabs; page dialogs work --------------------------------------------------------------------------
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures{
 (void)webView;(void)windowFeatures;
 [self openNewTabWithConfiguration:configuration request:nil makeCurrent:YES];
 WKWebView *created=self.currentTab.webView;
 if(created&&navigationAction.request.URL)[created loadRequest:navigationAction.request];
 return created;
}
- (void)webViewDidClose:(WKWebView *)webView{for(NSUInteger i=0;i<self.tabs.count;i++)if(self.tabs[i].webView==webView){[self closeIndex:(NSInteger)i];break;}}
- (void)present:(UIAlertController *)alert{if(self.presentedViewController)[self dismissViewControllerAnimated:NO completion:nil];[self presentViewController:alert animated:Animates() completion:nil];}
- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void(^)(void))completionHandler{
 (void)webView;(void)frame;UIAlertController *alert=[UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;completionHandler();}]];[self present:alert];
}
- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void(^)(BOOL))completionHandler{
 (void)webView;(void)frame;UIAlertController *alert=[UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){(void)a;completionHandler(NO);}]];
 [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;completionHandler(YES);}]];[self present:alert];
}
- (void)webView:(WKWebView *)webView runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt defaultText:(NSString *)defaultText initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void(^)(NSString *))completionHandler{
 (void)webView;(void)frame;UIAlertController *alert=[UIAlertController alertControllerWithTitle:nil message:prompt preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.text=defaultText;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){(void)a;completionHandler(nil);}]];
 [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;completionHandler(alert.textFields.firstObject.text);}]];[self present:alert];
}

- (void)dealloc{
 [[NSNotificationCenter defaultCenter] removeObserver:self];
 for(MYBPBTab *tab in self.tabs)[self unobserve:tab.webView];
}
@end
