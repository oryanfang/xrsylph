#import "XRSHoldOpen.h"
#import "XRSAppPicker.h"
#import "XRSDebug.h"
#import "XRSDragCard.h"
#import "XRSGeometry.h"
#import "XRSPrefs.h"
#import "XRSPrivate.h"
#import "XRSWindowController.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

@interface _UISystemGestureManager : NSObject
+ (instancetype)sharedInstance;
- (void)addGestureRecognizer:(UIGestureRecognizer *)recognizer toDisplayWithIdentity:(id)identity;
@end
@interface UIScreen (XRSPrivate)
- (id)displayIdentity;
@end
// 有的系统版本是类方法，有的是实例方法
@protocol XRSPill
- (CGFloat)suggestedEdgeSpacing;
- (CGSize)suggestedSizeForContentWidth:(CGFloat)width;
@end

static NSTimeInterval sHold = 0.3;
static const CGFloat kStill = 12;               // 按住时手指允许的抖动，超过就是在滑
static const int kAttachTries = 5;
static const NSUInteger kMaxRecent = 8;

// 系统横条在哪。直接问系统该画多大、离底边多远，不找屏幕上的那一条：它可能被隐藏了
static CGRect XRSHomeBar(void) {
    static CGRect bar;
    if (!CGRectIsEmpty(bar)) return bar;
    CGSize screen = UIScreen.mainScreen.bounds.size, size = {153, 5};
    CGFloat spacing = 8;
    Class cls = NSClassFromString(@"MTLumaDodgePillView");
    id<XRSPill> pill = (id)cls;
    if (![(id)pill respondsToSelector:@selector(suggestedSizeForContentWidth:)]) pill = [cls new];
    if ([(id)pill respondsToSelector:@selector(suggestedSizeForContentWidth:)] && [(id)pill respondsToSelector:@selector(suggestedEdgeSpacing)]) {
        CGSize s = [pill suggestedSizeForContentWidth:screen.width];
        CGFloat e = [pill suggestedEdgeSpacing];
        XRSDebugLog(@"[hold] home bar %.1fx%.1f edge=%.1f", s.width, s.height, e);
        if (s.width > 60 && s.width < screen.width && s.height > 1 && s.height < 20 && e >= 0 && e < 30) {
            size = s;
            spacing = e;
        }
    }
    return bar = CGRectMake((screen.width - size.width) / 2, screen.height - spacing - size.height, size.width, size.height);
}

#pragma mark - 手势

@interface XRSHoldRecognizer : UIGestureRecognizer
@property (nonatomic, copy) BOOL (^accepts)(CGPoint point);
@property (nonatomic, readonly) CGPoint point;
@end

@implementation XRSHoldRecognizer {
    UITouch *_touch;
    CGPoint _start;
    NSTimeInterval _downAt;
    NSUInteger _count;      // 每次触摸加一，让上一次的计时失效
}

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }

- (CGPoint)pointOf:(UITouch *)touch {
    UIWindow *window = touch.window ?: self.view.window;
    return [window convertPoint:[touch locationInView:window] toCoordinateSpace:UIScreen.mainScreen.coordinateSpace];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.state != UIGestureRecognizerStatePossible) {
        for (UITouch *t in touches) [self ignoreTouch:t forEvent:event];
        return;
    }
    CGPoint p = [self pointOf:touches.anyObject];
    if (_touch || touches.count > 1 || !self.accepts || !self.accepts(p)) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _touch = touches.anyObject;
    _start = _point = p;
    _downAt = event.timestamp;
    NSUInteger count = ++_count;
    __weak XRSHoldRecognizer *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sHold * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XRSHoldRecognizer *g = weakSelf;
        if (g && count == g->_count && g->_touch && g.state == UIGestureRecognizerStatePossible) g.state = UIGestureRecognizerStateBegan;
    });
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    CGPoint p = [self pointOf:_touch];
    if (self.state != UIGestureRecognizerStatePossible) {
        _point = p;
        self.state = UIGestureRecognizerStateChanged;
    } else if (hypot(p.x - _start.x, p.y - _start.y) > kStill) {
        XRSDebugLog(@"[hold] moved x=%.0f y=%.0f by %.0f,%.0f after %.2fs", _start.x, _start.y, p.x - _start.x, p.y - _start.y, event.timestamp - _downAt);
        self.state = UIGestureRecognizerStateFailed;
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    if (self.state == UIGestureRecognizerStatePossible) XRSDebugLog(@"[hold] short x=%.0f y=%.0f %.2fs", _start.x, _start.y, event.timestamp - _downAt);
    self.state = self.state == UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateEnded;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    if (self.state == UIGestureRecognizerStatePossible) XRSDebugLog(@"[hold] taken x=%.0f y=%.0f %.2fs", _start.x, _start.y, event.timestamp - _downAt);
    self.state = self.state == UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
}

- (void)reset {
    [super reset];
    _touch = nil;
    _count++;
}
@end

#pragma mark - 打开

@implementation XRSHoldOpen {
    XRSHoldRecognizer *_recognizer;
    XRSAppPicker *_picker;
    XRSHoldSpot _spot;          // 按下时在哪。按住期间手指会漂，不能到识别时再看
}

+ (void)noteBundleID:(NSString *)bundleID {
    NSArray<NSString *> *old = XRSPrefs.shared.recentApps;
    if (!bundleID || [old.firstObject isEqualToString:bundleID]) return;
    // 图标菜单能打开任意应用，不在允许里的不会出现在图标栏，记下来只会挤掉别的
    if (![XRSPrefs.shared.apps containsObject:bundleID]) return;
    NSMutableArray *recent = [old mutableCopy];
    [recent removeObject:bundleID];
    [recent insertObject:bundleID atIndex:0];
    if (recent.count > kMaxRecent) [recent removeLastObject];
    XRSWritePref(kXRSRecentApps, recent, NO);       // 存下来，注销后还知道是哪个
    [XRSPrefs.shared reload];
}

#if XRS_DEBUG
+ (void)debugHold:(NSTimeInterval)seconds { sHold = seconds; }
#endif

+ (void)start {
    static XRSHoldOpen *shared;
    if (shared) return;
    shared = [self new];
    [shared attachWithTriesLeft:kAttachTries];
}

// 插件载入时系统手势的窗口可能还没建好，隔一会儿再试
- (void)attachWithTriesLeft:(int)tries {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        Class manager = NSClassFromString(@"_UISystemGestureManager");
        if (![manager respondsToSelector:@selector(sharedInstance)] || ![UIScreen.mainScreen respondsToSelector:@selector(displayIdentity)]
            || ![manager instancesRespondToSelector:@selector(addGestureRecognizer:toDisplayWithIdentity:)]
            || ![UIApplication.sharedApplication respondsToSelector:@selector(activeInterfaceOrientation)]) {
            XRSDebugLog(@"[hold] missing interface");
            return;
        }
        if (!self->_recognizer) {
            self->_recognizer = [[XRSHoldRecognizer alloc] initWithTarget:self action:@selector(held:)];
            __weak XRSHoldOpen *weakSelf = self;
            self->_recognizer.accepts = ^BOOL(CGPoint p) { return [weakSelf acceptsPoint:p]; };
        }
        [[manager sharedInstance] addGestureRecognizer:self->_recognizer toDisplayWithIdentity:UIScreen.mainScreen.displayIdentity];
        BOOL ok = self->_recognizer.view != nil;
        XRSDebugLog(@"[hold] attached=%d", ok);
        XRSHomeBar();
        if (!ok && tries > 1) [self attachWithTriesLeft:tries - 1];
    });
}

// 每次触摸都会问，先比位置，绝大多数触摸到这里就结束。按屏幕位置认，横条被隐藏时也能用
- (BOOL)acceptsPoint:(CGPoint)p {
    XRSHoldSpot spot = XRSHoldSpotAt(p, UIScreen.mainScreen.bounds.size, XRSHomeBar());
#if XRS_DEBUG
    if (spot == XRSHoldNowhere && p.y > UIScreen.mainScreen.bounds.size.height - 60) XRSDebugLog(@"[hold] missed x=%.0f y=%.0f", p.x, p.y);
#endif
    if (spot == XRSHoldNowhere) return NO;
    XRSPrefs *prefs = XRSPrefs.shared;
    if (!(spot == XRSHoldBottom ? prefs.holdBottom : prefs.holdTime)) return NO;
    if (!UIInterfaceOrientationIsPortrait([(SpringBoard *)UIApplication.sharedApplication activeInterfaceOrientation])) return NO;
    XRSWindowController *window = XRSWindowController.shared;
    UIView *cover = [window viewCoveringPoint:p except:_recognizer.view.window];
    // 时间本身就在状态栏的窗口里，不算盖住
    if (cover && !(spot == XRSHoldTime && [cover.window isKindOfClass:NSClassFromString(@"SBStatusBarWindow")])) {
        XRSDebugLog(@"[hold] spot=%ld covered by %@ in %@", (long)spot, cover.class, cover.window.class);
        return NO;
    }
    _spot = spot;
    return [self usableApps].count > 0;
}

// 正在前台的和已经在小窗里的不列出来
- (NSArray<NSString *> *)usableApps {
    XRSWindowController *window = XRSWindowController.shared;
    NSMutableArray *usable = [NSMutableArray array];
    for (NSString *b in XRSPrefs.shared.apps) if (![b isEqualToString:window.bundleID] && ![window blockReasonFor:b]) [usable addObject:b];
    return XRSAppsRecentFirst(usable, XRSPrefs.shared.recentApps);
}

// 底部横着滑会切换应用、往上滑会回主屏幕，时间往下拉会出通知中心，这些系统手势都还跟着同一根手指。
// 关一下再打开，它们就放弃这次触摸，下一次照常。本来就关着的、没跟这根手指的都不碰
- (void)releaseOtherGestures {
    for (UIGestureRecognizer *other in [_recognizer.view.gestureRecognizers copy]) {
        if (other == _recognizer || !other.enabled || other.numberOfTouches == 0) continue;
        XRSDebugLog(@"[hold] release %@ state=%ld", other.class, (long)other.state);
        other.enabled = NO;
        other.enabled = YES;
    }
}

- (void)held:(XRSHoldRecognizer *)g {
    switch (g.state) {
        case UIGestureRecognizerStateBegan: {
            XRSHoldSpot spot = _spot;
            NSArray *apps = [self usableApps];
            UIWindowScene *scene = XRSWindowController.shared.windowScene;
            XRSDebugLog(@"[hold] began spot=%ld apps=%lu", (long)spot, (unsigned long)apps.count);
            if (!apps.count || !scene) return;
            [self releaseOtherGestures];
            [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
            _picker = [[XRSAppPicker alloc] initWithApps:apps from:g.point place:spot == XRSHoldBottom ? XRSPickBottom : XRSPrefs.shared.timeRow ? XRSPickTimeRow : XRSPickTimeColumn style:XRSPrefs.shared.pickStyle theme:(UIUserInterfaceStyle)XRSPrefs.shared.pickTheme windowScene:scene];
            break;
        }
        case UIGestureRecognizerStateChanged:
            [_picker moveTo:g.point];
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            BOOL ended = g.state == UIGestureRecognizerStateEnded;
            NSString *chosen = ended ? _picker.chosen : nil;
            CGRect from = _picker.chosenFrame;
            XRSDebugLog(@"[hold] %@ chosen=%d x=%.0f y=%.0f", ended ? @"ended" : @"cancelled", chosen != nil, g.point.x, g.point.y);
            [_picker finishOpening:chosen != nil];
            _picker = nil;
            if (chosen) [self open:chosen from:from];
            break;
        }
        default:
            break;
    }
}

// 选中的图标长成小窗。长好、并且小窗也搭好之后才换过去，两边谁先好都不会闪
- (void)open:(NSString *)bundleID from:(CGRect)from {
    XRSWindowController *controller = XRSWindowController.shared;
    UIWindowScene *scene = controller.windowScene;
    if (!scene) return;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGRect frame = XRSDropWindowFrame(XRSDropRight, screen.height * 0.42, [controller openSizeForBundleID:bundleID], (XRSBounds){screen, kXRSWindowTop, kXRSWindowEdge});
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = UIWindowLevelNormal + 61;      // 在正在收走的图标之上
    window.userInteractionEnabled = NO;
    window.rootViewController = [UIViewController new];
    UIView *root = window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;
    UIView *body = [[UIView alloc] initWithFrame:from];
    body.backgroundColor = UIColor.secondarySystemBackgroundColor;
    body.layer.cornerRadius = from.size.width * 0.225;
    body.layer.cornerCurve = kCACornerCurveContinuous;
    body.clipsToBounds = YES;
    UIImageView *icon = [[UIImageView alloc] initWithImage:XRSAppIcon(bundleID)];
    icon.frame = body.bounds;
    [body addSubview:icon];
    [root addSubview:body];
    window.hidden = NO;

    __block int waiting = 2;
    void (^arrived)(void) = ^{
        if (--waiting) return;
        [controller reveal];
        [UIView animateWithDuration:0.15 animations:^{ body.alpha = 0; } completion:^(BOOL finished) {
            window.hidden = YES;
            window.windowScene = nil;
        }];
    };
    [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.92 initialSpringVelocity:0 options:0 animations:^{
        body.frame = frame;
        body.layer.cornerRadius = 14;
        icon.bounds = CGRectMake(0, 0, kXRSCardIcon, kXRSCardIcon);
        icon.center = CGPointMake(frame.size.width / 2, frame.size.height / 2);
    } completion:^(BOOL finished) { arrived(); }];
    [controller openBundleID:bundleID frame:frame response:nil ready:arrived];
}
@end
