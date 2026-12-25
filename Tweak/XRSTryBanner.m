#import "XRSTryBanner.h"
#import "XRSBanner.h"
#import "XRSDebug.h"
#import "XRSDragCard.h"
#import "XRSPrefs.h"
#import "XRSPrelaunch.h"
#import "XRSPressRecognizer.h"
#import "XRSPrivate.h"
#import "XRSWindowController.h"

@interface SBApplication (XRSTry)
- (NSString *)displayName;
@end

static const NSTimeInterval kStay = 8;          // 比系统横幅久一点，留出看说明的时间
static const CGFloat kTop = 60, kHeight = 76, kSide = 8;

// 横幅以外的触摸放行
@interface XRSTryWindow : UIWindow
@end
@implementation XRSTryWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return v == self || v == self.rootViewController.view ? nil : v;
}
@end

@interface XRSTryBanner : NSObject
@end
@implementation XRSTryBanner {
    XRSTryWindow *_window;
    UIView *_banner;
    XRSDragCard *_card, *_returning;
    NSString *_bundleID;
    NSUInteger _count;      // 每次显示或拖动加一，让之前排好的收起作废
}

static XRSTryBanner *sCurrent;

static SBApplication *XRSApp(NSString *bundleID) {
    return [[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID];
}

// 用「时钟」：几乎每台手机都有，不涉及聊天内容，还能顺便看时间。被删掉时用名单里的第一个，再没有就用「信息」
static NSString *XRSTryBundleID(void) {
    for (NSString *b in [@[@"com.apple.mobiletimer"] arrayByAddingObjectsFromArray:XRSPrefs.shared.apps]) if (XRSApp(b)) return b;
    return @"com.apple.MobileSMS";
}

+ (void)show {
    NSString *bundleID = XRSTryBundleID();
    XRSWindowController *window = XRSWindowController.shared;
    NSString *reason = [window blockReasonFor:bundleID];
    if (reason) {
        XRSDebugLog(@"[banner] try %@ refused: %@", bundleID, reason);
        return;
    }
    if (window.bundleID) [window close];
    [sCurrent finish];
    sCurrent = [self new];
    [sCurrent showBundleID:bundleID];
}

- (void)showBundleID:(NSString *)bundleID {
    XRSDebugLog(@"[banner] try %@", bundleID);
    _bundleID = bundleID;
    UIWindowScene *scene = XRSWindowController.shared.windowScene;
    BOOL dark = scene.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL chinese = XRSPrefs.shared.language == 1 || (XRSPrefs.shared.language == 0 && [NSLocale.preferredLanguages.firstObject hasPrefix:@"zh"]);
    _window = [[XRSTryWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = 1099;
    _window.rootViewController = [UIViewController new];
    _window.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIView *root = _window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;

    CGFloat width = UIScreen.mainScreen.bounds.size.width - kSide * 2;
    _banner = [[UIView alloc] initWithFrame:CGRectMake(kSide, kTop, width, kHeight)];
    // 底色和拖起来的卡片相同，换过去看不出来
    _banner.backgroundColor = dark ? [UIColor colorWithRed:0.2 green:0.23 blue:0.27 alpha:0.97] : [UIColor colorWithWhite:0.985 alpha:0.97];
    _banner.layer.cornerRadius = 24;
    _banner.layer.cornerCurve = kCACornerCurveContinuous;
    _banner.layer.shadowOpacity = dark ? 0.4 : 0.15;
    _banner.layer.shadowRadius = 12;
    _banner.layer.shadowOffset = CGSizeMake(0, 4);
    UIImageView *icon = [[UIImageView alloc] initWithImage:XRSAppIcon(bundleID)];
    icon.frame = CGRectMake(14, (kHeight - 38) / 2, 38, 38);
    [_banner addSubview:icon];
    SBApplication *app = XRSApp(bundleID);
    NSString *name = [app respondsToSelector:@selector(displayName)] ? app.displayName : nil;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(64, 16, width - 80, 20)];
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    NSString *time = [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
    title.text = [NSString stringWithFormat:@"%@ · %@", name ?: @"xrsylph", time];
    UILabel *text = [[UILabel alloc] initWithFrame:CGRectMake(64, 37, width - 80, 20)];
    text.font = [UIFont systemFontOfSize:15];
    text.text = chinese ? @"按住这里，拖到屏幕左侧或右侧松手" : @"Hold here, drag to either side, release";
    text.adjustsFontSizeToFitWidth = YES;
    text.minimumScaleFactor = 0.7;
    [_banner addSubview:title];
    [_banner addSubview:text];
    [root addSubview:_banner];

    XRSPressRecognizer *press = [XRSPressRecognizer new];
    __weak XRSTryBanner *weakSelf = self;
    press.shouldBegin = ^BOOL { return [weakSelf canDrag]; };
    press.touching = ^(BOOL down) { [weakSelf touching:down]; };
    press.handler = ^(XRSPressPhase phase, CGPoint point) { [weakSelf press:phase at:point]; };
    [_banner addGestureRecognizer:press];
    UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(hide)];
    up.direction = UISwipeGestureRecognizerDirectionUp;
    [_banner addGestureRecognizer:up];

    if (XRSPrefs.shared.prelaunch) [XRSPrelaunch startBundleID:bundleID];
    _window.hidden = NO;
    _banner.transform = CGAffineTransformMakeTranslation(0, -kTop - kHeight);
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_banner.transform = CGAffineTransformIdentity;
    } completion:nil];
    [self hideAfter:kStay];
}

- (BOOL)canDrag { return !_card && ![XRSWindowController.shared blockReasonFor:_bundleID]; }

- (void)hideAfter:(NSTimeInterval)seconds {
    NSUInteger count = ++_count;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (count == self->_count && self->_window) [self hide];
    });
}

- (void)hide {
    if (_card || !_window) return;
    _count++;
    [UIView animateWithDuration:0.3 animations:^{
        self->_banner.transform = CGAffineTransformMakeTranslation(0, -kTop - kHeight);
    } completion:^(BOOL finished) { [self finish]; }];
    [XRSPrelaunch finishBundleID:_bundleID];
}

- (void)finish {
    _count++;
    [_card fadeAway];
    [_returning fadeAway];
    _card = _returning = nil;
    _window.hidden = YES;
    _window.windowScene = nil;
    _window = nil;
    if (sCurrent == self) sCurrent = nil;
}

- (void)touching:(BOOL)down {
    [UIView animateWithDuration:0.2 delay:down ? 0.05 : 0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_banner.transform = down ? CGAffineTransformMakeScale(kXRSCardPressed, kXRSCardPressed) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)press:(XRSPressPhase)phase at:(CGPoint)point {
    if (phase == XRSPressBegan) {
        _count++;
        [_returning fadeAway];
        _returning = nil;
        _banner.alpha = 1;
        CGSize screen = UIScreen.mainScreen.bounds.size;
        _card = [[XRSDragCard alloc] initWithBundleID:_bundleID windowScene:_window.windowScene
                                               bounds:(XRSBounds){screen, kXRSWindowTop, kXRSWindowEdge} banner:_banner from:point];
        [_banner.layer removeAllAnimations];
        _banner.transform = CGAffineTransformIdentity;
        _banner.alpha = 0;      // 只变透明，手势还挂在它上面
        return;
    }
    if (!_card) return;
    if (phase != XRSPressCancelled) [_card moveTo:point];
    if (phase == XRSPressMoved) return;
    XRSDragCard *card = _card;
    _card = nil;
    if (phase == XRSPressEnded && [card sideOnRelease] != XRSDropNone) {
        [XRSPrelaunch keepBundleID:_bundleID];
        XRSOpenFromCard(card, _bundleID, nil);
        [self finish];
        return;
    }
    _returning = card;
    __weak XRSTryBanner *weakSelf = self;
    [card returnThen:^{ [weakSelf returned]; }];
    [self hideAfter:kStay];     // 没拖到边上，留着再试一次
}

- (void)returned {
    _banner.alpha = 1;
    _returning = nil;
}
@end

void XRSShowTryBanner(void) { [XRSTryBanner show]; }
