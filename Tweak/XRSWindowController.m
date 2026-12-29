#import "XRSWindowController.h"
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import "XRSPrivate.h"
#import "XRSBootGuard.h"
#import "XRSHoldOpen.h"
#import "XRSPrelaunch.h"
#import "XRSPush.h"
#import "XRSDebug.h"
#import "XRSDragCard.h"
#import "XRSFrameTicker.h"
#import "XRSGeometry.h"
#import "XRSGrabRecognizer.h"
#import "XRSPrefs.h"

// App 标题栏上方多露出来的一条。露的是 App 自己画在状态栏后面的底色，和标题栏是一体的，圆角也不会切到标题栏
static const CGFloat kXRSHead = 8;
// 拉边的范围：边线外侧和内侧各这么宽。手指盖住边线时，落点里外都有可能；只有真的往外拉才算
static const CGFloat kXRSPullOutside = 24, kXRSPullInside = 14, kXRSPullInsideBottom = 10;
static const CGFloat kXRSGrabAbove = 20;                            // 小窗上方也能按住拖，不用对得很准
static const CGFloat kXRSTitleBar = 44, kXRSTitleBarMin = 22;       // 一拖就走的部分；前一个是 App 里的尺寸，要乘缩放
static const CGFloat kXRSInputBar = 60, kXRSInputBarMin = 24;       // 底部输入栏留给 App：按住说话、移动光标都是按住再滑
static const CGFloat kXRSDoubleTapRatio = 0.6;                      // 双击只认标题栏中间，两侧是返回和右上角按钮
static const CGFloat kXRSPushedScale = 0.7;     // 推到底时缩成多大
static const CGFloat kXRSHandle = 26;
static const NSInteger kXRSKeyboardLayer = 3, kXRSKeyboardProxyLayer = 4;       // FBSceneLayer 的 type
static const CGFloat kXRSKeyboardHeight = 346;  // 还不知道键盘高度时先用这个，收到通知后更正
static const CGFloat kXRSKeyboardMinHeight = 200;      // 比这矮的只是输入法上方的工具栏，不能当成键盘高度
static const CGFloat kXRSKeyboardStrip = 18;            // 拼接时和小窗相接的一条，拖它整块移动，靠屏幕内侧的一端用来缩放
static const CGFloat kXRSKeyboardGrab = 22;             // 悬浮时顶部的把手，右端用来缩放
static const CGFloat kXRSKeyboardSnap = 16;             // 悬浮键盘松手时离正中不到这么远就居中
static const CGFloat kXRSKeyboardResize = 48;
static const CGFloat kXRSKeyboardBottom = 24;           // 键盘离屏幕底部至少这么远，让开主屏幕横条
static const CGFloat kXRSCorner = 14;
static const CGFloat kXRSScreenCorner = 55;             // 展开到整屏时的圆角，和屏幕一致
static const CGFloat kXRSFillet = 12;                   // 键盘比小窗宽出来的地方，用内凹的弧线接上
static const NSTimeInterval kXRSKeyboardFresh = 1.5;    // 刚弹出不久又收起，多半是切换 App 时系统在来回切换输入归属
static const NSTimeInterval kXRSKeyboardHold = 0.4;     // 这种收起先等一等，期间再弹出就当作没收起过
static const double kXRSPushWait = 0.6;                // 键盘弹出后等 App 动完再看内容还在不在
#if XRS_DEBUG
static CGFloat sDebugLift = NAN, sDebugShift = NAN;
#endif
static const CGFloat kXRSWindowLevel = 50;
static const CGFloat kXRSGrowWide = 0.05;              // 放大到这里才让 App 按整屏排版，只是按住再拖走时不白排一次
static const CGFloat kXRSTopInset = 59;                 // 取不到 App 的顶部安全区时用
static const CGFloat kXRSMinContentHeight = 300;       // 键盘再高，小窗里的 App 也至少有这么高
static const NSTimeInterval kXRSKeyboardSettle = 0.05;  // 收起和弹出的通知会在几毫秒内接连到，合并成一次处理
static const NSTimeInterval kXRSKeyboardSlide = 0.4;    // 键盘收起动画的时长，播完再撤走画面
static const NSInteger kXRSPriority = 100;      // 高于系统自己的显示者，画面才会给小窗
static const int kXRSMaxReapply = 5;            // 连续抢回这么多次还不行就关掉小窗，不和系统一直抢
static const NSInteger kXRSContentReady = 2;
static const double kXRSContentInterval = 0.05, kXRSContentTimeout = 6;     // 超时就不等了，免得图标一直盖着
static const int kXRSSceneTries = 30;           // 每次 0.1 秒，等 App 后台启动

// 小窗以外的触摸全部放行给下面的主 App
@interface XRSWindow : UIWindow
@end
@implementation XRSWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

// 外层只管影子，圆角和裁切放在里面的 body：同一层裁切了就画不出影子
@interface XRSCardView : UIView
@property (nonatomic, readonly) UIView *body;
@property (nonatomic) BOOL lifted;      // 拿起来时影子更深
@end
@implementation XRSCardView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _body = [[UIView alloc] initWithFrame:self.bounds];
        _body.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _body.backgroundColor = UIColor.secondarySystemBackgroundColor;
        _body.layer.cornerRadius = kXRSCorner;
        _body.layer.cornerCurve = kCACornerCurveContinuous;
        _body.layer.borderWidth = 0.5;
        _body.clipsToBounds = YES;
        [self addSubview:_body];
        [self updateStyle];
    }
    return self;
}
- (void)updateStyle {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    _body.layer.borderColor = [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.18 : 0.12].CGColor;
    self.layer.shadowOpacity = (dark ? 0.5 : 0.2) + (_lifted ? 0.1 : 0);
    self.layer.shadowRadius = _lifted ? 18 : 12;
    self.layer.shadowOffset = CGSizeMake(0, _lifted ? 10 : 5);
}
- (void)setLifted:(BOOL)lifted {
    if (_lifted == lifted) return;
    _lifted = lifted;
    // UIView 的动画不管影子，单独播放
    for (NSString *key in @[@"shadowOpacity", @"shadowRadius", @"shadowOffset"]) {
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
        a.fromValue = [self.layer valueForKey:key];
        a.duration = 0.2;
        [self.layer addAnimation:a forKey:key];
    }
    [self updateStyle];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:kXRSCorner].CGPath;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self updateStyle];
}
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    CGRect b = self.bounds;
    return CGRectContainsPoint(CGRectMake(0, -kXRSGrabAbove, b.size.width, b.size.height + kXRSGrabAbove), p);
}
@end

// 左侧接缝处的内凹弧线，右侧用镜像
@interface XRSFilletView : UIView
@end
@implementation XRSFilletView
+ (Class)layerClass { return CAShapeLayer.class; }
- (instancetype)init {
    CGFloat r = kXRSFillet;
    if ((self = [super initWithFrame:CGRectMake(0, 0, r, r)])) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(r, 0)];
        [p addLineToPoint:CGPointMake(r, r)];
        [p addLineToPoint:CGPointMake(0, r)];
        [p addArcWithCenter:CGPointZero radius:r startAngle:M_PI_2 endAngle:0 clockwise:NO];
        ((CAShapeLayer *)self.layer).path = p.CGPath;
        self.userInteractionEnabled = NO;
        [self updateColor];
    }
    return self;
}
- (void)updateColor { ((CAShapeLayer *)self.layer).fillColor = [UIColor.secondarySystemBackgroundColor resolvedColorWithTraitCollection:self.traitCollection].CGColor; }
- (void)didMoveToWindow { [self updateColor]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self updateColor];
}
@end

@interface XRSRootViewController : UIViewController
@end
@implementation XRSRootViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

#if XRS_DEBUG
@interface NSObject (XRSProbe)
+ (id)keyboardScene;
- (id)sceneLayer;
@end
#endif

static CGSize XRSWithHead(CGSize content) { return CGSizeMake(content.width, content.height + kXRSHead); }

@implementation XRSWindowController {
    XRSWindow *_window;
    UIView *_waiting;           // App 画出内容之前显示的图标，跟着小窗移动
    UIImageView *_waitingIcon;
    UIView *_leaving;           // 往屏幕外推时盖上来的图标，和打开时的卡片一样
    CGRect _dragFrame;          // 手指对应的位置，不限制在屏幕里，也不含缩放
    CGFloat _grow, _growTime;   // 放大的程度，按住不动已经多久
    XRSGrabKind _grabKind;
    BOOL _moved;                // 手指有新位置，下一帧再更新画面
    XRSFrameTicker *_ticker;
    BOOL _wide;                 // 正在拉大，先按整屏排版
    BOOL _goingFull;            // 用户放大成全屏，画面交还时用展开的动画
    UISelectionFeedbackGenerator *_feedback;
    UIView *_clip;              // 显示区域，裁掉 App 顶部给灵动岛留的空白
    UIView *_content;           // 缩放加在这一层：系统更新画面时会重置 presentationView 自己的 transform 和 frame
    XRSCardView *_card;
    XRSGrabRecognizer *_grab;
    CGPoint _grabPoint;
    UIView *_grabArea, *_leftHandle, *_rightHandle;
    BOOL _movedForKeyboard;
    CGRect _frameBeforeKeyboard;
    _UIScenePresenter *_keyboardPresenter;
    FBScene *_keyboardScene;
    UIView *_keyboardClip, *_keyboardContent, *_keyboardStrip, *_keyboardResize, *_leftFillet, *_rightFillet;
    XRSKeyboardStyle _keyboardStyle;    // 每次弹出时读取，弹出期间不变
    BOOL _keyboardGrown;        // NO 时拼接键盘高度为 0，悬浮键盘透明；动画在两种状态之间播放
    CGFloat _keyboardScale, _keyboardScaleAtStart;
    CGPoint _keyboardPlace;     // 悬浮键盘的位置，见 XRSPanelFrame
    CGRect _keyboardDragFrame;  // 拖动和缩放期间手指对应的位置，可以在边界外
    BOOL _arranged;             // 悬浮键盘弹出后，用户自己挪过小窗或键盘，不再自动避让
#if XRS_DEBUG
    BOOL _debugKeepHeight;      // 调试对比用：键盘弹出时不缩短画面
#endif
    CGFloat _keyboardTop;       // 最近一次的键盘上沿，0 表示还不知道
    BOOL _keyboardDismissed;    // 已经通知收起、键盘层还没撤掉的那一小段
    NSTimeInterval _keyboardChangedAt;      // 上一次弹出或收起的时间
    BOOL _keyboardUpdatePending;
    NSTimeInterval _keyboardShownAt, _keyboardLeavingAt;    // _keyboardLeavingAt 为 0 表示没有在收起
    BOOL _arbiterSeenUp, _arbiterSeenDown;  // 系统的键盘状态两种值都见过，才拿它纠正
    CGFloat _openHeight;        // 没有键盘时 _contentSize 的高度
    CGSize _fullSize, _contentSize;     // _contentSize 是 App 排版的大小，不算顶部，scene 比它高出 _topInset
    CGFloat _lift;              // 告诉 App 它在屏幕上方多远（负数是下方），见 sceneFrame 和 liftForPlace:
    CGFloat _shift;             // 往右错开多远，同上
    BOOL _full;                 // App 按整屏排版，和全屏时完全一样
    CGFloat _topInset;
    CGFloat _scale, _scaleAtStart;
    UIEdgeInsets _savedSafeArea, _savedPeriphery;       // 打开小窗前的值，还给系统时恢复
    BOOL _savedStatusBarDisabled;
    CGRect _savedFrame;
    UIInterfaceOrientation _savedOrientation;
    NSUInteger _savedReasons;
    FBScene *_scene;
    _UIScenePresenter *_presenter;
    BOOL _launching;            // 自己发起的后台启动也走系统的打开流程，期间不能当成「主屏幕要打开它」
    CGRect _openFrame;          // 空的表示放在右上角
    BOOL _covered;              // 横幅拖出来的卡片还盖在上面，小窗先不显示
    void (^_ready)(void);
    id _pendingResponse;                // 小窗显示时交给 App 的 UNNotificationResponse
#if XRS_DEBUG
    id _lastResponse, _realResponse;    // 给 replay 命令重放用
    NSUInteger _debugReasons;
#endif
    int _reapplyCount;          // 连续被系统改回后台的次数
    NSUInteger _generation;     // 每次打开、关闭都加一，让还没跑完的等待失效
}

+ (XRSWindowController *)shared {
    static XRSWindowController *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init]))
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardWillChangeFrame:) name:UIKeyboardWillChangeFrameNotification object:nil];
    return self;
}

#pragma mark - 打开

- (void)openBundleID:(NSString *)bundleID {
    [self openBundleID:bundleID frame:CGRectNull response:nil ready:nil];
}

- (CGSize)openSizeForBundleID:(NSString *)bundleID {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat top = _topInset > 0 ? _topInset : kXRSTopInset;
    CGFloat height = XRSPrefs.shared.fitContent ? [self openHeightForScreen:screen] : screen.height - top;
    return XRSWithHead(XRSCardSize(CGSizeMake(screen.width, height), [XRSPrefs.shared scaleForBundleID:bundleID]));
}

// 键盘无论画在哪里，系统都按屏幕底部的位置算：App 画面伸到那里的部分，点下去会变成点键盘。
// 等键盘弹出再缩短，App 会重新排版，聊天里的最新消息被挡住。所以一打开就不超过键盘上沿
- (CGFloat)openHeightForScreen:(CGSize)screen {
    CGFloat height = round(screen.height * XRSPrefs.shared.heightRatio);
    CGFloat keyboardTop = _keyboardTop > 0 ? _keyboardTop : screen.height - kXRSKeyboardHeight;
    return XRSContentHeightAboveKeyboard(height, _topInset > 0 ? _topInset : kXRSTopInset, keyboardTop, kXRSMinContentHeight);
}

- (void)reveal {
    _covered = NO;
    _window.alpha = 1;
}

- (void)callReady {
    void (^ready)(void) = _ready;
    _ready = nil;
    if (ready) ready();
}

- (void)openBundleID:(NSString *)bundleID frame:(CGRect)frame response:(id)response ready:(void (^)(void))ready {
    if ([_bundleID isEqualToString:bundleID]) {             // 已经开着
        if (ready) ready();
        return;
    }
    NSString *reason = [self blockReasonFor:bundleID];
    if (reason) {
        XRSDebugLog(@"[window] open %@ refused: %@", bundleID, reason);
        if (ready) ready();
        return;
    }
    if (_bundleID) [self close];        // 确定能打开新的，才关掉旧的
    _bundleID = [bundleID copy];
    _openFrame = frame;
    _ready = [ready copy];
    _covered = ready != nil;
    _pendingResponse = response;
#if XRS_DEBUG
    if (response) _lastResponse = response;
#endif
    NSUInteger generation = ++_generation;
    _launching = YES;
    BOOL launched = [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:bundleID suspended:YES];
    _launching = NO;
    XRSDebugLog(@"[window] open %@ launch=%d", bundleID, launched);
    [XRSHoldOpen noteBundleID:bundleID];
    [self waitForSceneWithTriesLeft:kXRSSceneTries generation:generation];
}

- (NSString *)blockReasonFor:(NSString *)bundleID {
    if (!XRSPrefs.shared.enabled) return @"disabled in settings";
    if ([(SBLockScreenManager *)[NSClassFromString(@"SBLockScreenManager") sharedInstance] isUILocked]) return @"locked";
    if (![[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID]) return @"no such app";
    SBApplication *front = [(SpringBoard *)UIApplication.sharedApplication _accessibilityFrontMostApplication];
    if ([front.bundleIdentifier isEqualToString:bundleID]) return @"already in front";
    if (![self windowScene]) return @"no portrait window scene";
    return nil;
}

- (UIWindowScene *)windowScene {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        // 横屏留给原型 D，先只认竖屏的主屏幕
        if (ws.screen == UIScreen.mainScreen && [NSStringFromClass(ws.class) isEqualToString:@"SBWindowScene"]
            && UIInterfaceOrientationIsPortrait(ws.interfaceOrientation)) return ws;
    }
    return nil;
}

- (FBScene *)sceneForBundleID:(NSString *)bundleID {
    SBSceneManager *manager = [NSClassFromString(@"SBSceneManagerCoordinator") mainDisplaySceneManager];
    SBApplication *app = [[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID];
    if (!manager || !app) return nil;
    id identity = [manager sceneIdentityForApplication:app];
    return identity ? [manager existingSceneHandleForSceneIdentity:identity].sceneIfExists : nil;
}

- (void)waitForSceneWithTriesLeft:(int)tries generation:(NSUInteger)generation {
    if (generation != _generation) return;
    FBScene *scene = [self sceneForBundleID:_bundleID];
    if (scene.isValid) {
        if (!_covered) {
            [self presentScene:scene];
            return;
        }
        // 卡片正在动，和刚才的启动错开几帧，不挤在同一帧里
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (generation != self->_generation) return;
            if (scene.isValid) [self presentScene:scene];
            else [self waitForSceneWithTriesLeft:tries - 1 generation:generation];
        });
        return;
    }
    if (tries <= 0) {
        XRSDebugLog(@"[window] no scene for %@, give up", _bundleID);
        [self tearDown];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
        [self waitForSceneWithTriesLeft:tries - 1 generation:generation];
    });
}

- (void)presentScene:(FBScene *)scene {
    UIWindowScene *ws = [self windowScene];
    if (!ws) {
        XRSDebugLog(@"[window] rotated while waiting, give up");
        [self tearDown];
        return;
    }
    for (NSString *name in @[@"isForeground", @"frame", @"safeAreaInsetsPortrait", @"peripheryInsets", @"statusBarDisabled", @"deactivationReasons", @"interfaceOrientation"]) {
        if ([scene.settings respondsToSelector:NSSelectorFromString(name)]) continue;
        XRSDebugLog(@"[window] settings has no %@, give up", name);
        [self tearDown];
        return;
    }
    // 这几个写入方法有的在运行时才生成，只能在实际的对象上检查
    id writable = [scene.settings mutableCopy];
    for (NSString *name in @[@"setForeground:", @"setFrame:", @"setInterfaceOrientation:", @"setSafeAreaInsetsPortrait:", @"setPeripheryInsets:", @"setStatusBarDisabled:", @"setDeactivationReasons:"]) {
        if ([writable respondsToSelector:NSSelectorFromString(name)]) continue;
        XRSDebugLog(@"[window] settings has no %@, give up", name);
        [self tearDown];
        return;
    }
    _fullSize = ws.screen.bounds.size;
    _scene = scene;
    _savedSafeArea = scene.settings.safeAreaInsetsPortrait;
    _topInset = _savedSafeArea.top > 0 ? _savedSafeArea.top : kXRSTopInset;
    _scale = [XRSPrefs.shared scaleForBundleID:_bundleID];
    _contentSize = CGSizeZero;      // 不沿用上一个小窗的
    [self updateLift];
    [self fitContent];
    _savedPeriphery = scene.settings.peripheryInsets;
    _savedStatusBarDisabled = scene.settings.statusBarDisabled;
    _savedFrame = scene.settings.frame;
    _savedOrientation = scene.settings.interfaceOrientation;
    _savedReasons = scene.settings.deactivationReasons;
    // 先让 App 在后台拿到新位置，再回到前台。一起给的话，上次没收起的键盘会按旧位置恢复，内容多让出一截。
    // 要在建 _presenter 之前做，之后 settingsForScene: 会把它改成前台
    if (!scene.settings.isForeground) {
        NSUInteger reasons = _savedReasons;
        [scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            [self fillSettings:settings];
            settings.foreground = NO;
            settings.deactivationReasons = reasons;
        }];
        XRSDebugLog(@"[window] placed in background frame=%@", NSStringFromCGRect(scene.settings.frame));
    }
    _presenter = [scene.uiPresentationManager createPresenterWithIdentifier:@"com.xyrith.xrsylph" priority:kXRSPriority];
    [_presenter modifyPresentationContext:^(UIMutableScenePresentationContext *context) {
        context.presentedLayerTypes &= ~((1UL << kXRSKeyboardLayer) | (1UL << kXRSKeyboardProxyLayer));
    }];
    if (_pendingResponse) [self enterForegroundWithResponse:_pendingResponse];
    else [self applySettings];
    _pendingResponse = nil;
#if XRS_DEBUG
    if (_debugReasons) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self applySettings]; });
#endif
    [_presenter activate];
    [self buildWindowIn:ws];
    [self recordWindowOpen:YES];
    XRSDebugLog(@"[window] presented %@ view=%@", scene.identifier, NSStringFromClass(_presenter.presentationView.class));
    [scene.layerManager addObserver:self];
    [self takeKeyboardFocus];
    [self updateKeyboard];
    [self watchSceneWithGeneration:_generation];
    [self callReady];
    [self waitForContentSince:CACurrentMediaTime() generation:_generation];
}

// 图标留到 App 真的画出内容再淡掉，中间不露出空白
- (void)waitForContentSince:(CFTimeInterval)start generation:(NSUInteger)generation {
    if (generation != _generation || !_waiting) return;
    BOOL known = [_scene respondsToSelector:@selector(contentState)];
    CFTimeInterval waited = CACurrentMediaTime() - start;
    if (known && _scene.contentState != kXRSContentReady && waited < kXRSContentTimeout) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSContentInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self waitForContentSince:start generation:generation];
        });
        return;
    }
    XRSDebugLog(@"[window] content state=%ld after %.2fs", known ? (long)_scene.contentState : -1, waited);
    UIView *waiting = _waiting;
    _waiting = nil;
    _waitingIcon = nil;
    [UIView animateWithDuration:0.22 animations:^{ waiting.alpha = 0; } completion:^(BOOL finished) { [waiting removeFromSuperview]; }];
}

#pragma mark - 交给 App 的「点了通知」

// 随「切到前台」的设置一起交，和系统正常点通知时一样，没有采用 scene 生命周期的 App 也能收到。
// 只发一次，不按回执重发：App 处理了但没调用完成回调时，回执也可能是失败，重发会重复跳转
- (void)enterForegroundWithResponse:(id)response {
    id action = [[NSClassFromString(@"UISNotificationResponseAction") alloc] initWithResponse:response withHandler:^(id result) {
        // 回执的错误码：4 是处理完了，1 是没有回应就丢掉了
        XRSDebugLog(@"[jump] answer code=%ld", [result respondsToSelector:@selector(error)] ? (long)[[result error] code] : 0);
    }];
    id context = [NSClassFromString(@"UIApplicationSceneTransitionContext") new];
    if (!action || ![context respondsToSelector:@selector(setActions:)]) {
        XRSDebugLog(@"[jump] cannot send action=%d context=%d", action != nil, context != nil);
        [self applySettings];
        return;
    }
    [context setActions:[NSSet setWithObject:action]];
    UIMutableApplicationSceneSettings *settings = [_scene.settings mutableCopy];
    [self fillSettings:settings];
#if XRS_DEBUG
    if (_debugReasons) settings.deactivationReasons = _debugReasons;
    XRSDebugLog(@"[jump] send fg %d->%d reasons=%lu", _scene.settings.isForeground, settings.isForeground, (unsigned long)settings.deactivationReasons);
#endif
    [_scene updateSettings:settings withTransitionContext:context completion:nil];
}

#if XRS_DEBUG
// 画面设置和附加内容这类对象不支持 KVC，会抛异常，所以直接调用读取方法。只读返回对象或整数的
static id XRSRead(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (![object respondsToSelector:sel]) return nil;
    char type = [object methodSignatureForSelector:sel].methodReturnType[0];
    if (type == '@' || type == '#') return ((id (*)(id, SEL))objc_msgSend)(object, sel);
    if (strchr("cislqBCISLQ", type)) {
        NSInvocation *call = [NSInvocation invocationWithMethodSignature:[object methodSignatureForSelector:sel]];
        call.selector = sel;
        [call invokeWithTarget:object];
        long long value = 0;
        [call getReturnValue:&value];
        return @(value);
    }
    return [NSString stringWithFormat:@"type %c", type];
}

static NSString *XRSDescribeResponse(id response) {
    UNNotification *n = XRSRead(response, @"notification");
    UNNotificationContent *c = n.request.content;
    return [NSString stringWithFormat:@"%@ origin=%@ endpoint=%d targetScene=%@ trigger=%@ content=%@ info=%lu source=%@ category=%d thread=%d targetContent=%d",
            [response class], XRSRead(response, @"originIdentifier"), XRSRead(response, @"targetConnectionEndpoint") != nil, XRSRead(response, @"targetSceneIdentifier"),
            [n.request.trigger class], [c class], (unsigned long)c.userInfo.count, XRSRead(n, @"sourceIdentifier"), c.categoryIdentifier.length > 0, c.threadIdentifier.length > 0, c.targetContentIdentifier != nil];
}

// 记录系统自己交「点了通知」时的状态，并留下样本给 replay 命令重放。只记类型和状态，不记通知内容
- (void)debugSawSettings:(id)settings context:(id)context scene:(FBScene *)scene {
    if (![context respondsToSelector:NSSelectorFromString(@"actions")]) return;
    @try { [self debugLogRealTap:settings context:context scene:scene]; }
    @catch (NSException *e) { XRSDebugLog(@"[real] %@ %@", e.name, e.reason); }
}

- (void)debugLogRealTap:(id)settings context:(id)context scene:(FBScene *)scene {
    for (id action in XRSRead(context, @"actions")) {
        if (![action isKindOfClass:NSClassFromString(@"UISNotificationResponseAction")] || scene == _scene) continue;
        id response = XRSRead(action, @"response");
        UIMutableApplicationSceneSettings *now = scene.settings, *next = settings;
        XRSDebugLog(@"[real] %@ fg %d->%d reasons %lu->%lu", scene.identifier, now.isForeground, next.isForeground, (unsigned long)now.deactivationReasons, (unsigned long)next.deactivationReasons);
        XRSDebugLog(@"[real] response %@", XRSDescribeResponse(response));
        XRSDebugLog(@"[real] context %@ actions=%@", [context class], [[XRSRead(context, @"actions") allObjects] valueForKey:@"class"]);
        for (NSString *key in @[@"payload", @"userLaunchEventTime", @"originatingProcess", @"_lifecycleActionType"]) {
            if (![context respondsToSelector:NSSelectorFromString(key)]) continue;
            id v = XRSRead(context, key);
            XRSDebugLog(@"[real] %@=%@", key, [v isKindOfClass:NSDictionary.class] ? (id)[v allKeys] : [v isKindOfClass:NSNumber.class] ? v : (id)[v class]);
        }
        if (_lastResponse) {
            NSDictionary *a = [(UNNotification *)XRSRead(_lastResponse, @"notification") request].content.userInfo, *b = [(UNNotification *)XRSRead(response, @"notification") request].content.userInfo;
            XRSDebugLog(@"[real] same keys as last ball: %d", [[NSSet setWithArray:a.allKeys] isEqualToSet:[NSSet setWithArray:b.allKeys]]);
        }
        _realResponse = response;
    }
}

// 打开小窗并重放一次「点了通知」。kind 是 real（正常点击时留下的）或 ball（从横幅拖出来的），
// reasons 是交给 App 那一刻的 deactivationReasons，0.6 秒后恢复
- (void)debugReplay:(NSString *)kind bundleID:(NSString *)bundleID reasons:(NSUInteger)reasons {
    id response = [kind isEqualToString:@"real"] ? _realResponse : _lastResponse;
    XRSDebugLog(@"[jump] replay %@ response=%@", kind, response ? XRSDescribeResponse(response) : nil);
    if (!response) return;
    _debugReasons = reasons;
    if ([_bundleID isEqualToString:bundleID]) [self enterForegroundWithResponse:response];
    else [self openBundleID:bundleID frame:CGRectNull response:response ready:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ self->_debugReasons = 0; });
}
#endif

// 连续崩溃时，用来判断是不是小窗引起的
- (void)recordWindowOpen:(BOOL)open {
    XRSWritePref(kXRSBoot, XRSBootStateSettingWindowOpen(XRSPrefs.shared.bootState, open), NO);
    [XRSPrefs.shared reload];
}

- (CGSize)sceneSize {
    return CGSizeMake(_contentSize.width, _contentSize.height + _topInset);
}

// App 按自己在屏幕上的位置算键盘挡住了多少，也按这个位置判断点的是不是键盘。它其实显示在小窗里，键盘挡不到它。
// 整屏排版时告诉它在屏幕外面（左右也错开，见 updateLift），它就不会为键盘让位，小窗和里面的内容都不用动
- (CGRect)sceneFrame { return (CGRect){CGPointMake(_shift, -_lift), [self sceneSize]}; }

// 系统会按 scene 的位置摆放它的画面，容器跟着挪，露出来的还是同一块
- (void)sizeContent {
    CGPoint origin = _presenter.presentationView.frame.origin;
    CGRect b = {origin, [self sceneSize]};
    if (CGRectEqualToRect(_content.bounds, b)) return;
    XRSDebugLog(@"[window] content bounds %@", NSStringFromCGRect(b));
    _content.bounds = b;
}

// 把顶部安全区设成 0 对 App 不起作用（「设置」实测仍留 59 点），所以照常保留，再由 _clip 裁掉
- (void)fillSettings:(UIMutableApplicationSceneSettings *)settings {
    settings.frame = [self sceneFrame];
    settings.interfaceOrientation = UIInterfaceOrientationPortrait;
    settings.safeAreaInsetsPortrait = _full && _savedSafeArea.top > 0 ? _savedSafeArea : UIEdgeInsetsMake(_topInset, 0, 0, 0);
    settings.peripheryInsets = UIEdgeInsetsZero;
    settings.statusBarDisabled = YES;
    settings.deactivationReasons = 0;
    settings.foreground = YES;
}

- (void)applySettings {
    [_scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) { [self fillSettings:settings]; }];
    if (_card) [self sizeContent];
}

- (BOOL)hostsScene:(id)scene { return _presenter && scene == _scene; }

// 切换主 App 时，系统会把不在主布局里的 App 放回后台，画面随即清空，小窗会闪白。
// 在设置生效前改回来，App 不会经历这次退出
- (id)settingsForScene:(FBScene *)scene replacing:(id)settings {
    if (![self hostsScene:scene]) return settings;
    UIMutableApplicationSceneSettings *now = settings;
    BOOL background = !now.isForeground;
    if (!background && CGRectEqualToRect(now.frame, [self sceneFrame])) return settings;
    UIMutableApplicationSceneSettings *m = [settings respondsToSelector:@selector(setForeground:)] ? settings : [settings mutableCopy];
    if (![m respondsToSelector:@selector(setForeground:)]) return settings;
    XRSDebugLog(@"[window] keep foreground, system wanted fg=%d frame=%@", !background, NSStringFromCGRect(now.frame));
    [self fillSettings:m];
    return m;
}

static BOOL XRSIsFullScreen(CGSize size, CGSize full) {
    return CGSizeEqualToSize(size, full) || CGSizeEqualToSize(size, CGSizeMake(full.height, full.width));
}

// 恢复成打开小窗前的设置，全屏打开时才不会露出缩短过的画面
- (void)restoreScene:(FBScene *)scene background:(BOOL)background {
    if (!scene.isValid) return;
    // 记下的大小不是整屏时不用它，否则会一直带着错误的大小
    BOOL usable = XRSIsFullScreen(_savedFrame.size, _fullSize) && _savedOrientation != UIInterfaceOrientationUnknown;
    CGRect frame = {CGPointZero, usable ? _savedFrame.size : _fullSize};      // 全屏时总在原点
    UIInterfaceOrientation orientation = usable ? _savedOrientation : UIInterfaceOrientationPortrait;
    UIEdgeInsets safe = _savedSafeArea, periphery = _savedPeriphery;
    BOOL statusBarDisabled = _savedStatusBarDisabled;
    NSUInteger reasons = _savedReasons;
    [scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.frame = frame;
        settings.interfaceOrientation = orientation;
        settings.safeAreaInsetsPortrait = safe;
        settings.peripheryInsets = periphery;
        settings.statusBarDisabled = statusBarDisabled;
        if (!background) return;        // 转全屏时 App 一直在前台，活跃状态由系统接手
        settings.deactivationReasons = reasons;
        settings.foreground = NO;
    }];
}

#if XRS_DEBUG
static void XRSDumpViews(UIView *v, int depth, NSMutableString *out) {
    if (depth > 6) return;
    [out appendFormat:@"\n%*s%@ %@ hidden=%d", depth * 2, "", NSStringFromClass(v.class), NSStringFromCGRect(v.frame), v.hidden];
    if ([v respondsToSelector:@selector(sceneLayer)]) [out appendFormat:@" layer=%@", [[v valueForKey:@"sceneLayer"] description]];
    for (UIView *sub in v.subviews) XRSDumpViews(sub, depth + 1, out);
}

// 键盘归在哪一类画面层，只能在真机上看。有变化才记，不记内容
- (void)logLayers {
    static NSString *last;
    NSMutableString *out = [NSMutableString string];
    @try {
        for (id layer in [(id)_scene valueForKeyPath:@"layerManager.layers"])
            [out appendFormat:@"\nlayer type=%@ ctx=%@ ext=%@ level=%@", [layer valueForKey:@"type"], [layer valueForKey:@"contextID"], [layer valueForKey:@"externalSceneID"], [layer valueForKey:@"level"]];
        id presenter = _presenter;
        [out appendFormat:@"\npresentedLayerTypes=%@", [presenter valueForKeyPath:@"presentationContext.presentedLayerTypes"]];
        Class manager = NSClassFromString(@"FBSceneManager");
        id keyboard = [manager respondsToSelector:@selector(keyboardScene)] ? [manager valueForKey:@"keyboardScene"] : nil;
        [out appendFormat:@"\nkeyboardScene=%@ frame=%@", [keyboard valueForKey:@"identifier"], [keyboard valueForKeyPath:@"settings.frame"]];
        XRSDumpViews(_presenter.presentationView, 1, out);
    } @catch (NSException *e) {
        [out appendFormat:@"\n%@", e.reason];
    }
    if ([out isEqualToString:last]) return;
    last = [out copy];
    XRSDebugLog(@"[layers]%@", out);
}
#endif

// App 自己退出或被系统清掉时，收走空窗口
- (void)watchSceneWithGeneration:(NSUInteger)generation {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation) return;
        if (!self->_scene.isValid) {
            XRSDebugLog(@"[window] scene gone");
            [self tearDown];
            return;
        }
#if XRS_DEBUG
        [self logLayers];
#endif
        // 正常由 settingsForScene:replacing: 当场拦下，这里是没拦到时的后备
        UIMutableApplicationSceneSettings *now = self->_scene.settings;
        if (!now.isForeground || !CGRectEqualToRect(now.frame, [self sceneFrame])) {
            XRSDebugLog(@"[window] changed by system fg=%d frame=%@ reasons=%lu, reapply", now.isForeground, NSStringFromCGRect(now.frame), (unsigned long)now.deactivationReasons);
            if (++self->_reapplyCount > kXRSMaxReapply) {
                [self close];
                return;
            }
            [self applySettings];
        } else {
            self->_reapplyCount = 0;
        }
        [self sizeContent];
        [self recheckKeyboard];
        [self watchSceneWithGeneration:generation];
    });
}

#pragma mark - 界面

- (void)buildWindowIn:(UIWindowScene *)ws {
    _window = [[XRSWindow alloc] initWithWindowScene:ws];
    _window.windowLevel = kXRSWindowLevel;     // 在 App 之上，在横幅、控制中心和锁屏之下；数值待真机核对
    _window.backgroundColor = UIColor.clearColor;
    _window.rootViewController = [XRSRootViewController new];

    _card = [XRSCardView new];

    CGSize scene = [self sceneSize];
    _content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, scene.width, scene.height)];
    [_content addSubview:_presenter.presentationView];
    [self sizeContent];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    [_clip addSubview:_content];
    [_card.body addSubview:_clip];
    _waiting = [self iconCoverWithSize:kXRSCardIcon];
    _waitingIcon = _waiting.subviews.firstObject;
    [_card.body addSubview:_waiting];

    _grabArea = [UIView new];           // 小窗上方那一条的触摸由它接住，不漏给下面的主 App
    _grabArea.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];     // 近乎透明，仍能收到触摸
    [_card addSubview:_grabArea];
    if (XRSPrefs.shared.dragResize) {
        _leftHandle = [self addHandle];
        _rightHandle = [self addHandle];
    }

    CGSize size = [self cardSize];
    CGPoint origin = CGRectIsNull(_openFrame) ? CGPointMake(_fullSize.width - size.width, 0) : _openFrame.origin;
    _card.frame = XRSSettledFrame((CGRect){origin, size}, [self bounds]);
    [self layoutCard];
    [_window.rootViewController.view addSubview:_card];
    [self addGrab];
    _window.alpha = _covered ? 0 : 1;
    _window.hidden = NO;        // 不调 makeKeyWindow：主 App 应当保持活跃
}

// 小窗底色加 App 图标，等待和收走时用
- (UIView *)iconCoverWithSize:(CGFloat)side {
    UIView *cover = [UIView new];
    cover.backgroundColor = UIColor.secondarySystemBackgroundColor;
    cover.userInteractionEnabled = NO;
    UIImageView *icon = [[UIImageView alloc] initWithImage:XRSAppIcon(_bundleID)];
    icon.bounds = CGRectMake(0, 0, side, side);
    icon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [cover addSubview:icon];
    return cover;
}

- (void)addGrab {
    _grab = [[XRSGrabRecognizer alloc] initWithTarget:self action:@selector(grabbed:)];
    __weak XRSWindowController *weakSelf = self;
    NSUInteger generation = _generation;
    _grab.zone = ^XRSGrabZone(CGPoint p) {
        XRSWindowController *c = weakSelf;
        if (c) {
            c->_grab.growsOnHold = XRSPrefs.shared.holdFull;        // 小窗开着时改设置也马上生效
            c->_grab.startsOutside = !CGRectContainsPoint(c->_card.frame, p);
        }
        return [c grabZoneAt:p];
    };
    _grab.acceptsDoubleTap = ^BOOL(CGPoint p) {
        XRSWindowController *c = weakSelf;
        CGRect f = c ? c->_card.frame : CGRectNull;
        return XRSPrefs.shared.doubleTapClose && [c grabZoneAt:p] == XRSGrabDirect && fabs(p.x - CGRectGetMidX(f)) < f.size.width * kXRSDoubleTapRatio / 2;
    };
    _grab.held = ^(BOOL held) {
        XRSWindowController *c = weakSelf;
        if (c) c->_card.lifted = held;
    };
    _grab.doubleTapped = ^{
        XRSWindowController *c = weakSelf;
        if (!c || generation != c->_generation) return;
        XRSDebugLog(@"[window] double tap");
        [c closeSliding];
    };
    BOOL ok = [_grab attach];
    XRSDebugLog(@"[window] grab attached=%d", ok);
    if (ok) return;
    // 挂不上系统手势时，至少小窗顶上那一条还能用
    _grab = nil;
    [_grabArea addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    UITapGestureRecognizer *twice = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSliding)];
    twice.numberOfTapsRequired = 2;
    [_grabArea addGestureRecognizer:twice];
}

// 系统手势不管上面盖着什么都会收到触摸。横幅、控制中心、通知中心盖住小窗时，那里的触摸不归小窗
- (UIView *)viewCoveringPoint:(CGPoint)p except:(UIWindow *)gestureWindow {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)s).screen != UIScreen.mainScreen) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            if (w == _window || w == gestureWindow || w.hidden || w.alpha < 0.01 || !w.userInteractionEnabled || w.windowLevel <= (_window ? _window.windowLevel : kXRSWindowLevel)) continue;
            UIView *v = [w hitTest:[w convertPoint:p fromCoordinateSpace:w.screen.coordinateSpace] withEvent:nil];
            if (v && v != w && v != w.rootViewController.view) return v;
        }
    }
    return nil;
}

- (XRSGrabZone)grabZoneAt:(CGPoint)p {
    XRSGrabZone zone = [self cardZoneAt:p];
    UIView *cover = zone == XRSGrabNone ? nil : [self viewCoveringPoint:p except:_grab.view.window];
    if (!cover) return zone;
    XRSDebugLog(@"[window] covered by %@ in %@ level=%.0f", cover.class, cover.window.class, cover.window.windowLevel);
    return XRSGrabNone;
}

- (XRSGrabZone)cardZoneAt:(CGPoint)p {
    if (!_card || _covered) return XRSGrabNone;
    if (_keyboardClip && CGRectContainsPoint(_keyboardClip.frame, p)) return XRSGrabNone;
    CGRect f = _card.frame;
    CGFloat title = kXRSHead + MAX(kXRSTitleBarMin, kXRSTitleBar * [self contentScale]);
    if (CGRectContainsPoint(CGRectMake(f.origin.x, f.origin.y - kXRSGrabAbove, f.size.width, kXRSGrabAbove + title), p)) return XRSGrabDirect;
    if (XRSPrefs.shared.pullFull) {
        BOOL left = CGRectGetMidX(f) < _fullSize.width / 2;
        CGFloat x = left ? CGRectGetMaxX(f) - kXRSPullInside : f.origin.x - kXRSPullOutside, width = kXRSPullInside + kXRSPullOutside;
        if (CGRectContainsPoint(CGRectMake(x, f.origin.y, width, f.size.height), p)) return left ? XRSGrabRightEdge : XRSGrabLeftEdge;
        // 最底下留给回主屏幕的手势
        CGRect bottom = CGRectMake(f.origin.x, CGRectGetMaxY(f) - kXRSPullInsideBottom, f.size.width, kXRSPullInsideBottom + kXRSPullOutside);
        if (CGRectContainsPoint(bottom, p) && p.y < _fullSize.height - 30) return XRSGrabBottomEdge;
    }
    if (!CGRectContainsPoint(f, p)) return XRSGrabNone;
    return p.y < CGRectGetMaxY(f) - MAX(kXRSInputBarMin, kXRSInputBar * [self contentScale]) ? XRSGrabHold : XRSGrabNone;
}

- (void)grabbed:(XRSGrabRecognizer *)grab {
    if (!_card || grab != _grab) return;
    CGPoint p = grab.point;
    BOOL cancelled = grab.state == UIGestureRecognizerStateCancelled;
    switch (grab.state) {
        case UIGestureRecognizerStateBegan:
            XRSDebugLog(@"[window] grab began kind=%ld zone=%ld outside=%d", (long)grab.kind, (long)grab.startZone, grab.startsOutside);
            _grabPoint = p;
            _grabKind = grab.kind;
            if (_grabKind == XRSGrabMove) [self dragBegan];
            else [self growBegan];
            break;
        case UIGestureRecognizerStateChanged:
            if (_grabKind == XRSGrabGrow && grab.kind == XRSGrabMove) {     // 按着拖走了，改成移动
                [self setWide:NO];
                _grabKind = XRSGrabMove;
                _grow = 0;
                [self showPushed:0 at:_dragFrame];
                [self dragBegan];
            }
            if (_grabKind == XRSGrabMove) [self dragBy:CGPointMake(p.x - _grabPoint.x, p.y - _grabPoint.y)];
            else if (_grabKind == XRSGrabPull) {
                BOOL bottom = grab.startZone == XRSGrabBottomEdge, left = grab.startZone == XRSGrabRightEdge;
                CGFloat distance = bottom ? p.y - grab.start.y : (p.x - grab.start.x) * (left ? 1 : -1);
                [self setGrow:XRSGrowForPull(_dragFrame, distance, bottom, [self screenBounds])];
            }
            _grabPoint = p;
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
            XRSDebugLog(@"[window] grab ended kind=%ld state=%ld vx=%.0f grow=%.2f", (long)_grabKind, (long)grab.state, grab.velocityX, _grow);
            if (_grabKind == XRSGrabMove) [self dragEnded:grab.velocityX cancelled:cancelled];
            else [self growEnded:cancelled];
            break;
        default: break;
    }
}

// 底部两个角都能缩放：小窗靠左或靠右时，总有一个角在屏幕内侧
- (UIView *)addHandle {
    UIView *v = [UIView new];
    v.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];     // 近乎透明，仍能收到触摸
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resize:)]];
    [_card addSubview:v];
    return v;
}

// 走系统正常的打开流程，会经过交还画面的拦截
- (void)goFullScreen {
    XRSDebugLog(@"[window] full screen");
    if (_bundleID) [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:_bundleID suspended:NO];
}

// 松手才换成整屏的话，展开动画放的是小窗里的排版，淡掉后露出另一种排版，看着会顿一下。
// 所以开始放大就先按整屏的宽和高排好，小窗里露出的是上面一截，松手后 App 什么都不用再做。
// App 重新排版要一点时间，期间用原来的画面盖住，再淡过去
- (void)setWide:(BOOL)wide {
    if (_wide == wide) return;
    UIView *cover = _card ? [_clip snapshotViewAfterScreenUpdates:NO] : nil;
    _wide = wide;
    if (!wide) [self scheduleKeyboardUpdate];       // 拉的时候没有跟着键盘调整，放弃后补上
    if (![self fitContent] || !_card) return;
    CGFloat scale = [self contentScale];
    _content.transform = CGAffineTransformMakeScale(scale, scale);
    _content.center = CGPointMake(_clip.bounds.size.width / 2, kXRSHead + ([self sceneSize].height / 2 - _topInset) * scale);
    if (!cover) return;
    cover.frame = _clip.bounds;
    cover.userInteractionEnabled = NO;
    [_clip addSubview:cover];
    [UIView animateWithDuration:0.2 delay:0.12 options:UIViewAnimationOptionCurveEaseInOut animations:^{ cover.alpha = 0; } completion:^(BOOL finished) { [cover removeFromSuperview]; }];
}

// 固定比例：App 和全屏时一样排版，整个等比缩小。只给它矮一截的画面的话，按屏幕高度排版的 App 底部会被切掉。
// 随大小变化：小窗小就少显示一点，大就多显示一点，字的大小尽量不变。宽和高按同一比例变，小窗的形状不变。
// 返回排版的尺寸有没有变
- (BOOL)fitContent {
    _full = _wide || !XRSPrefs.shared.fitContent;
    CGFloat width = _full ? _fullSize.width : XRSLayoutWidth(_scale, _fullSize.width);
    _openHeight = _full ? _fullSize.height - _topInset : round([self openHeightForScreen:_fullSize] * width / _fullSize.width);
    CGSize size = CGSizeMake(width, _openHeight);
    if (CGSizeEqualToSize(size, _contentSize)) return NO;
    _contentSize = size;
    XRSDebugLog(@"[window] layout %.0fx%.0f scale=%.2f", width, _openHeight, [self contentScale]);
    if (!_card) return YES;         // 刚打开，App 原来的设置还没记下，不能先改
    [self applySettings];
    return YES;
}

// _scale 是小窗占屏幕宽度的比例，画面实际缩小多少还要看 App 按多宽排版
- (CGFloat)contentScale { return _contentSize.width > 0 ? _scale * _fullSize.width / _contentSize.width : _scale; }
- (CGSize)cardSize { return XRSWithHead(XRSCardSize(_contentSize, [self contentScale])); }

- (BOOL)typing { return _keyboardPresenter && !_keyboardDismissed; }
// 原生和拼接的键盘在时，小窗要给它留出位置。悬浮键盘可以拖开，不限制小窗
- (XRSBounds)bounds {
    CGSize area = _fullSize;
    if ([self typing] && _keyboardStyle == XRSKeyboardNative) area.height = [self keyboardTop];
    if ([self typing] && _keyboardStyle == XRSKeyboardAttached) area.height -= kXRSKeyboardBottom - kXRSWindowEdge + [self keyboardSize].height;
    return (XRSBounds){area, kXRSWindowTop, kXRSWindowEdge};
}

// 和键盘相接的一边不留圆角，两块才像一个整体
- (void)updateCorners {
    CACornerMask top = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner, bottom = kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    _card.body.layer.maskedCorners = _keyboardClip && _keyboardStyle == XRSKeyboardAttached ? top : (top | bottom);
}

- (void)layoutCard {
    CGSize s = _card.bounds.size;
    _grabArea.frame = CGRectMake(0, -kXRSGrabAbove, s.width, kXRSGrabAbove);
    _leaving.frame = CGRectMake(0, 0, s.width, s.height);
    _leftHandle.frame = CGRectMake(0, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    _rightHandle.frame = CGRectMake(s.width - kXRSHandle, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    CGFloat scale = [self contentScale];
    _content.transform = CGAffineTransformMakeScale(scale, scale);
    [self updateCorners];
    CGSize scene = [self sceneSize];
    _clip.frame = _waiting.frame = CGRectMake(0, 0, s.width, s.height);
    _waitingIcon.center = CGPointMake(s.width / 2, s.height / 2);
    _content.center = CGPointMake(s.width / 2, kXRSHead + (scene.height / 2 - _topInset) * scale);
}

static BOOL XRSPanEnded(UIPanGestureRecognizer *pan) {
    return pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled;
}

- (void)resize:(UIPanGestureRecognizer *)pan {
    BOOL left = pan.view == _leftHandle;
    if (pan.state == UIGestureRecognizerStateBegan) _scaleAtStart = _scale;
    CGFloat dx = [pan translationInView:_window.rootViewController.view].x * (left ? -1 : 1);
    _scale = XRSClampScale(_scaleAtStart + dx / _fullSize.width, kXRSScaleMin, kXRSScaleMax);
    _card.frame = XRSResizedFrame(_card.frame, [self cardSize], left);
    [self layoutCard];
    [self layoutKeyboard];
    if (!XRSPanEnded(pan)) return;
    XRSDebugLog(@"[window] scale=%.3f", _scale);
    if ([self fitContent]) {        // 拖动中只缩放，松手才让 App 重新排版
        _card.frame = XRSResizedFrame(_card.frame, [self cardSize], left);
        [self layoutCard];
    }
    NSDictionary *scales = [XRSPrefs.shared scalesBySettingScale:_scale forBundleID:_bundleID];
    if (scales) {
        XRSWritePref(kXRSScales, scales, NO);
        [XRSPrefs.shared reload];
    }
    [self moveCardTo:XRSSettledFrame(_card.frame, [self bounds])];      // 只改了大小，键盘收起后仍回原处
}

- (void)reloadScale {
    CGFloat scale = [XRSPrefs.shared scaleForBundleID:_bundleID];
    if (!_card) return;
    BOOL same = scale == _scale;
    _scale = scale;
    if (![self fitContent] && same) return;
    if ([self typing]) [self avoidKeyboard];
    else [self moveCardTo:[self homeFrame]];
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    UIView *root = _window.rootViewController.view;
    CGPoint t = [pan translationInView:root];
    [pan setTranslation:CGPointZero inView:root];
    if (pan.state == UIGestureRecognizerStateBegan) [self dragBegan];
    if (XRSPanEnded(pan)) [self dragEnded:[pan velocityInView:root].x cancelled:pan.state == UIGestureRecognizerStateCancelled];
    else [self dragBy:t];
}

- (XRSBounds)screenBounds { return (XRSBounds){_fullSize, kXRSWindowTop, kXRSWindowEdge}; }

// 手指的位置先记下，画面跟着屏幕刷新统一更新，不受触摸事件疏密的影响
- (void)startTicker:(NSString *)name {
    [_ticker stop];
    __weak XRSWindowController *weakSelf = self;
    _ticker = [XRSFrameTicker startWithName:name step:^(CFTimeInterval dt) { [weakSelf step:dt]; }];
}

- (void)step:(CFTimeInterval)dt {
    if (!_card) return;
    if (_grabKind == XRSGrabGrow) {
        _growTime += dt;
        [self setGrow:XRSGrowForHold(_growTime)];
    }
    if (!_moved) return;
    _moved = NO;
    if (_grabKind == XRSGrabMove) {
        [self showPushed:XRSPrefs.shared.pushClose ? XRSPushedOut(_dragFrame, [self bounds]) : 0 at:_dragFrame];
        return;
    }
    [self showPushed:0 at:_dragFrame];
    CGFloat scale = XRSGrownScale(_dragFrame, _grow, [self screenBounds]);
    _card.center = XRSGrownCenter(_dragFrame, _grow, [self screenBounds]);
    _card.transform = CGAffineTransformMakeScale(scale, scale);
}

- (void)dragBegan {
    _grabKind = XRSGrabMove;
    _dragFrame = _card.frame;
    _card.lifted = YES;
    [self startTicker:@"drag"];
}

- (void)dragBy:(CGPoint)t {
    _dragFrame = XRSDraggedFrame(CGRectOffset(_dragFrame, t.x, t.y), [self bounds]);
    _moved = YES;
}

- (void)finishTicker {
    [self step:0];      // 松手前最后的位置可能还没画
    [_ticker stop];
    _ticker = nil;
    [XRSFrameTicker keepHighFor:0.5 name:@"settle"];
    _card.lifted = NO;
}

- (void)dragEnded:(CGFloat)velocityX cancelled:(BOOL)cancelled {
    [self finishTicker];
    if (!cancelled && XRSPrefs.shared.pushClose && XRSPushCloses(_dragFrame, velocityX, [self bounds])) [self closeSliding];
    else [self settle:_dragFrame];
}

- (void)growBegan {
    _dragFrame = _card.frame;
    _grow = _growTime = 0;
    _card.lifted = YES;
    _feedback = [UISelectionFeedbackGenerator new];
    [_feedback prepare];
    [self startTicker:@"grow"];
}

- (void)setGrow:(CGFloat)grow {
    if (grow > kXRSGrowFull && _grow <= kXRSGrowFull) [_feedback selectionChanged];     // 可以松手了
    if (grow > kXRSGrowWide) [self setWide:YES];
    _grow = grow;
    _moved = YES;
}

- (void)growEnded:(BOOL)cancelled {
    [self finishTicker];
    BOOL full = !cancelled && _grow > kXRSGrowFull;
    _grow = 0;
    _feedback = nil;
    if (full) {
        [self growFullScreen];
        return;
    }
    [self setWide:NO];
    [self moveCardTo:_dragFrame];
}

- (void)growFullScreen {
    _goingFull = YES;
    XRSDebugTimeBegin(@"full");
    [XRSFrameTicker keepHighFor:0.6 name:@"full"];
    [self goFullScreen];
    XRSDebugTimeMark(@"launch returned");
    // 系统没有打开时，小窗不能停在放大的样子
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation || !self->_card) return;
        XRSDebugLog(@"[window] full screen did not happen");
        self->_goingFull = NO;
        [self setWide:NO];
        [self settle:self->_dragFrame];
    });
}

// 推出屏幕时收成图标卡片，和打开时反过来，看得出松手就会关掉；往回拖就原样恢复
- (void)showPushed:(CGFloat)amount at:(CGRect)f {
    if (amount > 0 && !_leaving) {
        _leaving = [self iconCoverWithSize:kXRSCardIcon];
        _leaving.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        _leaving.subviews.firstObject.center = CGPointMake(f.size.width / 2, f.size.height / 2);
        [_card.body addSubview:_leaving];
    }
    _leaving.alpha = MIN(1, amount * 1.8);
    _card.transform = CGAffineTransformIdentity;
    _card.frame = f;
    [self layoutKeyboard];
    CGFloat scale = 1 - (1 - kXRSPushedScale) * amount;
    _card.transform = CGAffineTransformMakeScale(scale, scale);
}

- (void)settle:(CGRect)f {
    _movedForKeyboard = NO;     // 用户自己挪过，键盘收起时不再放回原处
    _arranged = YES;
    [self moveCardTo:XRSSettledFrame(f, [self bounds])];
}

- (void)moveCardTo:(CGRect)f {
    void (^move)(void) = ^{
        self->_card.transform = CGAffineTransformIdentity;
        self->_leaving.alpha = 0;
        self->_card.frame = f;
        [self layoutCard];
        [self layoutKeyboard];
    };
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction animations:move completion:nil];
}

#pragma mark - 键盘

- (SBWorkspaceKeyboardFocusController *)focusController {
    SBWorkspaceKeyboardFocusController *c = [[NSClassFromString(@"SBMainWorkspace") sharedInstanceIfExists] keyboardFocusController];
    BOOL ok = [c respondsToSelector:@selector(userFocusRequestForScene:reason:completion:)] && [c respondsToSelector:@selector(removeKeyboardFocusFromScene:)];
    return ok ? c : nil;
}

// 小窗里的 App 不在系统的主布局里，键盘默认仍归主 App，要主动请求
- (void)takeKeyboardFocus {
    SBWorkspaceKeyboardFocusController *c = [self focusController];
    XRSDebugLog(@"[keyboard] request focus controller=%d", c != nil);
    [c userFocusRequestForScene:_scene reason:@"xrsylph" completion:nil];
}

// 键盘弹出时，App 的画面里会多一个键盘层。直接看这一层，因为 SpringBoard 不是每次都收到键盘通知
- (BOOL)sceneHasKeyboard {
    for (FBSceneLayer *layer in _scene.layerManager.layers) if (layer.type == kXRSKeyboardLayer) return YES;
    return NO;
}

- (void)sceneLayerManagerDidUpdateLayers:(id)manager {
    dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleKeyboardUpdate]; });
}

- (void)scheduleKeyboardUpdate {
    if (_keyboardUpdatePending) return;
    _keyboardUpdatePending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSKeyboardSettle * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_keyboardUpdatePending = NO;
        [self updateKeyboard];
    });
}

- (void)updateKeyboard {
    if (!_card || _wide) return;
    BOOL has = [self sceneHasKeyboard];
    if (!has) _keyboardDismissed = NO;
    if (has && !_keyboardDismissed) {
        _keyboardLeavingAt = 0;
        [self showKeyboard];
        [self setContentHeight:XRSContentHeightAboveKeyboard(_openHeight, _topInset, [self keyboardTop], kXRSMinContentHeight)];
        [self avoidKeyboard];
        return;
    }
    if ([self holdKeyboard]) return;
    BOOL sliding = has && NSProcessInfo.processInfo.systemUptime - _keyboardChangedAt < kXRSKeyboardSlide;
    if (!sliding) [self hideKeyboard];
    _keyboardGrown = NO;
    [self setContentHeight:_openHeight];
    if (!_keyboardPresenter) [self updateLift];     // 刚判断出要换位置的，这时换
    [self returnFromKeyboard];
}

- (BOOL)holdKeyboard {
    if (!_keyboardClip || !_keyboardGrown) return NO;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!_keyboardLeavingAt) _keyboardLeavingAt = now;
    if (_keyboardLeavingAt - _keyboardShownAt > kXRSKeyboardFresh || now - _keyboardLeavingAt >= kXRSKeyboardHold) return NO;
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kXRSKeyboardHold + 0.02) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation == self->_generation) [self updateKeyboard];
    });
    return YES;
}

- (CGFloat)keyboardTop {
    return _keyboardTop > 0 ? _keyboardTop : _fullSize.height - kXRSKeyboardHeight;
}

// App 按整屏坐标计算键盘挡住了多少。小窗已经移到键盘上方，画面却比键盘上沿还低，
// App 就会在底部多留一截空白，所以键盘在时把画面缩短到键盘上沿。
// 打开时就已经是这个高度（见 openHeightForScreen:），键盘比上次高时才需要再变。
// 整屏排版时 App 不知道有键盘挡着，不用变，见 sceneFrame
- (void)setContentHeight:(CGFloat)height {
#if XRS_DEBUG
    if (_debugKeepHeight) height = _openHeight;
#endif
    if (_full || height == _contentSize.height) return;
    XRSDebugLog(@"[keyboard] content height %.0f -> %.0f", _contentSize.height, height);
    _contentSize.height = height;
    [self applySettings];
}

// 系统自己记录的键盘状态。类和属性随版本变化，取不到就返回 nil
- (id)keyboardArbiter {
    Class cls = NSClassFromString(@"UIKeyboardSceneDelegate");
    if (![cls respondsToSelector:@selector(automaticKeyboardArbiterClient)]) return nil;
    id client = [cls automaticKeyboardArbiterClient];
    return [client respondsToSelector:@selector(keyboardVisible)] ? client : nil;
}

// 漏掉一次通知，键盘就会一直不出现，或者一直占着屏幕底部。每秒和系统的记录核对一次
- (void)recheckKeyboard {
    id arbiter = [self keyboardArbiter];
    if (!arbiter) return;
    BOOL up = [arbiter keyboardVisible];
    if (up) _arbiterSeenUp = YES;
    else _arbiterSeenDown = YES;
    if (!_arbiterSeenUp || !_arbiterSeenDown || ![self sceneHasKeyboard]) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (up != _keyboardDismissed || now - _keyboardChangedAt < 1) return;
    XRSDebugLog(@"[keyboard] missed notification, up=%d", up);
    _keyboardDismissed = !up;
    _keyboardChangedAt = now - kXRSKeyboardSlide;       // 动画早已结束，不用再等
    [self updateKeyboard];
}

// 键盘画在 App 的画面里会跟着小窗缩小，还会被裁掉，所以单独显示，放在哪里由样式决定。
// 只露出键盘那一块，上面透明的部分不挡触摸
- (void)showKeyboard {
    CGRect full = {CGPointZero, _fullSize};
    FBScene *scene = [NSClassFromString(@"FBSceneManager") keyboardScene];
    if (_keyboardPresenter && scene != _keyboardScene) [self hideKeyboard];     // 键盘进程重启后画面会换一个
    if (!_keyboardPresenter) {
        if (!scene.isValid) return;
        _keyboardScene = scene;
        _keyboardStyle = XRSPrefs.shared.keyboardStyle;
        _keyboardScale = XRSPrefs.shared.keyboardScale;
        _keyboardPlace = XRSPrefs.shared.keyboardPlace;
        _arranged = NO;
        _keyboardChangedAt = NSProcessInfo.processInfo.systemUptime;        // 刚出现时系统的记录可能还没跟上，先不核对
        _keyboardPresenter = [scene.uiPresentationManager createPresenterWithIdentifier:@"com.xyrith.xrsylph.keyboard" priority:kXRSPriority];
        [_keyboardPresenter activate];
        _keyboardClip = [UIView new];
        _keyboardClip.clipsToBounds = YES;
        _keyboardContent = [[UIView alloc] initWithFrame:full];
        [_keyboardContent addSubview:_keyboardPresenter.presentationView];
        [_keyboardClip addSubview:_keyboardContent];
        _keyboardStrip = [UIView new];
        _keyboardStrip.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];
        [_keyboardStrip addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragStrip:)]];
        UIView *bar = [UIView new];
        bar.backgroundColor = [UIColor.systemGrayColor colorWithAlphaComponent:0.9];
        bar.layer.cornerRadius = 2;
        [_keyboardStrip addSubview:bar];
        [_keyboardClip addSubview:_keyboardStrip];
        _keyboardResize = [UIView new];
        _keyboardResize.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];
        [_keyboardResize addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resizeKeyboard:)]];
        UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.left.and.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]]];
        mark.tintColor = UIColor.systemGrayColor;
        mark.contentMode = UIViewContentModeCenter;
        [_keyboardResize addSubview:mark];
        [_keyboardClip addSubview:_keyboardResize];     // 不放进 _keyboardStrip，免得两个拖动手势互相抢
        _leftFillet = [XRSFilletView new];
        _rightFillet = [XRSFilletView new];
        _rightFillet.transform = CGAffineTransformMakeScale(-1, 1);
        [_window.rootViewController.view addSubview:_leftFillet];
        [_window.rootViewController.view addSubview:_rightFillet];
        [_window.rootViewController.view addSubview:_keyboardClip];
        XRSDebugLog(@"[keyboard] show style=%ld top=%.0f", (long)_keyboardStyle, [self keyboardTop]);
        _keyboardGrown = NO;
        [self layoutKeyboard];
        [self watchPush];
    }
    if (!_keyboardGrown) _keyboardShownAt = NSProcessInfo.processInfo.systemUptime;
    _keyboardGrown = YES;       // 由 avoidKeyboard 播放出现的动画
}

- (CGFloat)shownKeyboardScale {
    if (_keyboardStyle == XRSKeyboardNative) return 1;
    // 拼接时键盘不比小窗窄，否则接不成一体
    return _keyboardStyle == XRSKeyboardAttached ? MAX(_keyboardScale, _scale) : _keyboardScale;
}

- (CGFloat)keyboardStripHeight {
    if (_keyboardStyle == XRSKeyboardNative) return 0;
    return _keyboardStyle == XRSKeyboardAttached ? kXRSKeyboardStrip : kXRSKeyboardGrab;
}

// 下方：正好低一个键盘的高度。QQ 换算的方向是反的，这时它算出来的键盘在画面底边，不推也不拉；再低就会往下推过头。
// 上方：比屏幕高就行，只要和键盘不重叠
- (CGFloat)liftForPlace:(XRSPlace)place { return XRSPlaceIsAbove(place) ? _fullSize.height : [self keyboardTop] - _fullSize.height; }

// 小窗画面里有内容的行数，读不到时返回 -1。只在内存里数，不保存画面
- (int)busyRows:(int *)rows {
    CGSize size = _clip.bounds.size;
    int w = size.width, h = size.height;
    if (w < 1 || h < 1) return -1;
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(data.mutableBytes, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!c) return -1;
    CGContextTranslateCTM(c, 0, h);
    CGContextScaleCTM(c, 1, -1);
    UIGraphicsPushContext(c);
    BOOL ok = [_clip drawViewHierarchyInRect:CGRectMake(0, 0, size.width, size.height) afterScreenUpdates:NO];
    UIGraphicsPopContext();
    CGContextRelease(c);
    *rows = h;
    return ok ? XRSBusyRows(data.bytes, w, h, w * 4) : -1;
}

// 键盘刚出现时 App 还没怎么动，过一会儿再看一次：内容没了，就是被它自己顶出了画面，换个位置并记住。
// 键盘在的时候换，App 不会重新排版，所以等键盘收起再换，下次弹出时再确认一遍。
// 确认过的 App 不再检查
- (void)watchPush {
    if (!_full || _wide || _waiting || XRSPlaceIsSettled([XRSPrefs.shared placeForBundleID:_bundleID])) return;
    int rows = 0, before = [self busyRows:&rows];
    [self checkPushFrom:before rows:rows];
}

- (void)checkPushFrom:(int)before rows:(int)rows {
    NSUInteger generation = _generation;
    id keyboard = _keyboardPresenter;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSPushWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // 键盘已经收起、关窗或正在改大小时，两次画面没法比
        if (generation != self->_generation || self->_keyboardPresenter != keyboard || self->_wide) return;
        int now = 0, after = [self busyRows:&now];
        if (now != rows) return;
        XRSPlace place = [XRSPrefs.shared placeForBundleID:self->_bundleID];
        XRSPushResult result = XRSJudgePush(before, after, rows);
        XRSPlace next = XRSNextPlace(place, result);
        XRSDebugLog(@"[push] %@ rows %d -> %d of %d result=%ld place=%ld -> %ld", self->_bundleID, before, after, rows, (long)result, (long)place, (long)next);
        if (next != place) [XRSPrefs.shared savePlace:next forBundleID:self->_bundleID];
    });
}

// 放下方时上下和键盘有重叠，点到那里会变成点键盘，所以再往右错开一个屏幕宽
- (void)updateLift {
    CGFloat lift = XRSPrefs.shared.fitContent ? 0 : [self liftForPlace:[XRSPrefs.shared placeForBundleID:_bundleID]];
#if XRS_DEBUG
    if (!isnan(sDebugLift)) lift = sDebugLift;
#endif
    CGFloat shift = lift < 0 ? _fullSize.width : 0;
#if XRS_DEBUG
    if (!isnan(sDebugShift)) shift = sDebugShift;
#endif
    if (lift == _lift && shift == _shift) return;
    _lift = lift;
    _shift = shift;
    if (_card) [self applySettings];
}

- (CGSize)keyboardSize {
    CGFloat scale = [self shownKeyboardScale], height = _fullSize.height - [self keyboardTop];
    return CGSizeMake(round(_fullSize.width * scale), round(height * scale) + [self keyboardStripHeight]);
}

// 悬浮键盘可放的范围
- (XRSBounds)keyboardBounds {
    return (XRSBounds){CGSizeMake(_fullSize.width, _fullSize.height - kXRSKeyboardBottom + kXRSWindowEdge), kXRSWindowTop, kXRSWindowEdge};
}

// 只有拼接时才和小窗的位置有关
- (CGRect)keyboardFrameForCard:(CGRect)card {
    CGSize size = [self keyboardSize];
    if (_keyboardStyle == XRSKeyboardNative) return CGRectMake(0, [self keyboardTop], size.width, size.height);
    if (_keyboardStyle == XRSKeyboardFloating) return XRSPanelFrame(size, _keyboardPlace, [self keyboardBounds]);
    if (!_keyboardGrown) size.height = 0;
    return XRSFrameUnderCard(card, size, (XRSBounds){_fullSize, kXRSWindowTop, kXRSWindowEdge});
}

// 键盘画面始终是整屏大小，这里把其中键盘那一块缩放后对齐到 _keyboardClip。
// 内容按上沿对齐，拼接时 _keyboardClip 变高，键盘就像从小窗里长出来
- (void)layoutKeyboard {
    if (!_keyboardClip) return;
    BOOL native = _keyboardStyle == XRSKeyboardNative, floating = _keyboardStyle == XRSKeyboardFloating, attached = _keyboardStyle == XRSKeyboardAttached;
    CGRect card = _card.frame, f = [self keyboardFrameForCard:card];
    CGFloat scale = [self shownKeyboardScale], strip = [self keyboardStripHeight];
    _keyboardClip.frame = f;
    _keyboardClip.alpha = floating && !_keyboardGrown ? 0 : 1;
    _keyboardClip.backgroundColor = native ? nil : UIColor.secondarySystemBackgroundColor;
    _keyboardContent.transform = CGAffineTransformMakeScale(scale, scale);
    _keyboardContent.center = CGPointMake(f.size.width / 2, strip + (_fullSize.height / 2 - [self keyboardTop]) * scale);
    _keyboardStrip.hidden = _keyboardResize.hidden = native;
    _keyboardStrip.frame = CGRectMake(0, 0, f.size.width, strip);
    UIView *bar = _keyboardStrip.subviews.firstObject;
    bar.hidden = !floating;
    bar.frame = CGRectMake((f.size.width - 36) / 2, 9, 36, 4);
    BOOL left = [self resizesFromLeft];
    _keyboardResize.frame = CGRectMake(left ? 0 : f.size.width - kXRSKeyboardResize, 0, kXRSKeyboardResize, strip);
    _keyboardResize.subviews.firstObject.frame = CGRectMake(left ? 8 : kXRSKeyboardResize - 28, 0, 20, strip);

    // 拼接时，宽出来的部分够放下圆角和弧线才画，否则两边直接对齐
    CGFloat need = kXRSCorner + kXRSFillet;
    BOOL leftStep = attached && CGRectGetMinX(card) - CGRectGetMinX(f) >= need;
    BOOL rightStep = attached && CGRectGetMaxX(f) - CGRectGetMaxX(card) >= need;
    _keyboardClip.layer.cornerRadius = native ? 0 : kXRSCorner;
    _keyboardClip.layer.cornerCurve = kCACornerCurveContinuous;
    _keyboardClip.layer.maskedCorners = kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner
        | (floating || leftStep ? kCALayerMinXMinYCorner : 0) | (floating || rightStep ? kCALayerMaxXMinYCorner : 0);
    CGFloat y = f.origin.y - kXRSFillet / 2;
    _leftFillet.center = CGPointMake(CGRectGetMinX(card) - kXRSFillet / 2, y);
    _rightFillet.center = CGPointMake(CGRectGetMaxX(card) + kXRSFillet / 2, y);
    _leftFillet.alpha = leftStep && _keyboardGrown ? 1 : 0;
    _rightFillet.alpha = rightStep && _keyboardGrown ? 1 : 0;
}

- (void)dragStrip:(UIPanGestureRecognizer *)pan {
    if (_keyboardStyle == XRSKeyboardAttached) [self drag:pan];
    else [self dragKeyboard:pan];
}

- (void)dragKeyboard:(UIPanGestureRecognizer *)pan {
    UIView *root = _window.rootViewController.view;
    CGPoint t = [pan translationInView:root];
    [pan setTranslation:CGPointZero inView:root];
    // 从手指的位移累加，拖出边界再拖回来时仍然跟手
    if (pan.state == UIGestureRecognizerStateBegan) _keyboardDragFrame = _keyboardClip.frame;
    _keyboardDragFrame = CGRectOffset(_keyboardDragFrame, t.x, t.y);
    _arranged = YES;
    CGRect f = _keyboardDragFrame;
    BOOL ended = XRSPanEnded(pan);
    if (ended && fabs(CGRectGetMidX(f) - _fullSize.width / 2) < kXRSKeyboardSnap) f.origin.x = (_fullSize.width - f.size.width) / 2;
    _keyboardPlace = XRSPanelPlace(f, [self keyboardBounds]);
    if (!ended) {
        [self layoutKeyboard];
        return;
    }
    [UIView animateWithDuration:0.2 animations:^{ [self layoutKeyboard]; }];
    [self saveKeyboard];
}

// 拼接且靠右时键盘往左伸，缩放的一端也放在左边，手指往外拖就是变大
- (BOOL)resizesFromLeft { return _keyboardStyle == XRSKeyboardAttached && CGRectGetMidX(_card.frame) > _fullSize.width / 2; }

- (void)resizeKeyboard:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        _keyboardScaleAtStart = [self shownKeyboardScale];
        _keyboardDragFrame = _keyboardClip.frame;
    }
    CGFloat dx = [pan translationInView:_window.rootViewController.view].x * ([self resizesFromLeft] ? -1 : 1);
    _keyboardScale = XRSClampScale(_keyboardScaleAtStart + dx / _fullSize.width, kXRSKeyboardScaleMin, kXRSKeyboardScaleMax);
    if (_keyboardStyle == XRSKeyboardFloating) {
        // 左下角不动
        CGSize size = [self keyboardSize];
        _arranged = YES;
        _keyboardPlace = XRSPanelPlace(CGRectMake(_keyboardDragFrame.origin.x, CGRectGetMaxY(_keyboardDragFrame) - size.height, size.width, size.height), [self keyboardBounds]);
    } else {
        _card.frame = XRSDraggedFrame(_card.frame, [self bounds]);      // 变高后底部放不下时，整块上移
    }
    [self layoutKeyboard];
    if (XRSPanEnded(pan)) [self saveKeyboard];
}

- (void)saveKeyboard {
    XRSDebugLog(@"[keyboard] scale=%.2f place=%@", _keyboardScale, NSStringFromCGPoint(_keyboardPlace));
    XRSWritePref(kXRSKeyboardScale, @(_keyboardScale), NO);
    if (_keyboardStyle == XRSKeyboardFloating) {
        XRSWritePref(kXRSKeyboardX, @(_keyboardPlace.x), NO);
        XRSWritePref(kXRSKeyboardY, @(_keyboardPlace.y), NO);
    }
    [XRSPrefs.shared reload];
}

- (void)hideKeyboard {
    if (!_keyboardPresenter) return;
    XRSDebugLog(@"[keyboard] hide");
    [_keyboardPresenter deactivate];
    [_keyboardClip removeFromSuperview];
    [_keyboardPresenter invalidate];
    _keyboardPresenter = nil;
    _keyboardScene = nil;
    [_leftFillet removeFromSuperview];
    [_rightFillet removeFromSuperview];
    _keyboardClip = _keyboardContent = _keyboardStrip = _keyboardResize = _leftFillet = _rightFillet = nil;
    _keyboardGrown = NO;
    _keyboardLeavingAt = 0;
    [self updateCorners];
}

// 键盘弹出前的位置，按现在的大小换算，仍靠原来那一边
- (CGRect)homeFrame {
    CGRect old = _movedForKeyboard ? _frameBeforeKeyboard : _card.frame;
    CGSize size = [self cardSize];
    CGRect f = CGRectMake(CGRectGetMidX(old) - size.width / 2, old.origin.y, size.width, size.height);
    return XRSSettledFrame(f, (XRSBounds){_fullSize, kXRSWindowTop, kXRSWindowEdge});
}

- (void)avoidKeyboard {
    CGRect home = [self homeFrame];
    BOOL floating = _keyboardStyle == XRSKeyboardFloating;
    CGRect f = floating ? XRSFrameAvoidingPanel(home, [self bounds], [self keyboardFrameForCard:home]) : XRSDraggedFrame(home, [self bounds]);
    BOOL stay = floating && _arranged;
    if (stay) f = (CGRect){_card.frame.origin, home.size};
    if (!stay && !_movedForKeyboard && !CGRectEqualToRect(f, home)) {
        _frameBeforeKeyboard = _card.frame;
        _movedForKeyboard = YES;
    }
    BOOL placed = CGRectEqualToRect(f, _card.frame) && CGRectEqualToRect([self keyboardFrameForCard:f], _keyboardClip.frame) && _keyboardClip.alpha == 1;
    if (!placed) [self moveCardTo:f];
}

- (void)returnFromKeyboard {
    CGRect home = [self homeFrame];
    BOOL resized = !CGSizeEqualToSize(home.size, _card.frame.size);
    if (!_movedForKeyboard && !resized && !_keyboardClip) return;
    _movedForKeyboard = NO;
    [self moveCardTo:home];
}

// 小窗没开时也记下键盘高度，下次打开小窗直接能用
- (void)keyboardWillChangeFrame:(NSNotification *)note {
    CGRect k = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGSize screen = UIScreen.mainScreen.bounds.size;
    BOOL visible = k.size.height > 0 && k.origin.y < screen.height;
    BOOL portrait = k.size.width == MIN(screen.width, screen.height);
    if (visible && portrait && k.size.height >= kXRSKeyboardMinHeight) _keyboardTop = k.origin.y;
    if (!_card) return;
    XRSDebugLog(@"[keyboard] frame=%@ visible=%d", NSStringFromCGRect(k), visible);
    if (_keyboardDismissed == visible) _keyboardChangedAt = NSProcessInfo.processInfo.systemUptime;
    _keyboardDismissed = !visible;
    [self scheduleKeyboardUpdate];
    if (visible) return;
    // 等键盘收起的动画播完再撤走画面
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kXRSKeyboardSlide + 0.05) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation == self->_generation) [self updateKeyboard];
    });
}

#if XRS_DEBUG
// 只记归属和层的类别，不记主 App 是哪一个，也不记输入内容
- (void)logKeyboardState {
    FBScene *main = [self mainAppScene];
    id focus = nil, position = nil;
    id arbiter = [self keyboardArbiter];
    @try {
        focus = [(id)[self focusController] valueForKey:@"externalSceneWithFocus"];
        NSString *state = [arbiter respondsToSelector:NSSelectorFromString(@"currentUIState")] ? @"currentUIState" : @"currentState";
        position = [arbiter valueForKeyPath:[state stringByAppendingString:@".keyboardPosition"]];
    } @catch (NSException *e) {
        XRSDebugLog(@"[state] %@", e.reason);
    }
    NSString *owner = !focus ? @"none" : focus == _scene ? @"window" : focus == main ? @"main" : NSStringFromClass([focus class]);
    XRSDebugLog(@"[state] focus=%@ window=%@ main=%@ dismissed=%d shown=%d top=%.0f height=%.0f/%.0f arbiter=%@ up=%d position=%@ mainReasons=%lu",
                owner, [_scene.layerManager.layers valueForKey:@"type"], [main.layerManager.layers valueForKey:@"type"], _keyboardDismissed, _keyboardPresenter != nil,
                [self keyboardTop], _contentSize.height, _openHeight, NSStringFromClass([arbiter class]), [arbiter keyboardVisible], position,
                (unsigned long)main.settings.deactivationReasons);
}

- (FBScene *)mainAppScene {
    NSString *front = [(SpringBoard *)UIApplication.sharedApplication _accessibilityFrontMostApplication].bundleIdentifier;
    return front ? [self sceneForBundleID:front] : nil;
}

- (void)debugCheck:(NSString *)bundleID {
    NSString *front = [(SpringBoard *)UIApplication.sharedApplication _accessibilityFrontMostApplication].bundleIdentifier;
    FBScene *scene = [self sceneForBundleID:bundleID];
    UIMutableApplicationSceneSettings *now = scene.settings;
    id focus = nil;
    @try { focus = [(id)[self focusController] valueForKey:@"externalSceneWithFocus"]; } @catch (NSException *e) {}
    CGSize full = UIScreen.mainScreen.bounds.size;
    BOOL isFront = [front isEqualToString:bundleID], big = XRSIsFullScreen(now.frame.size, full);
    BOOL ok = isFront && big && now.isForeground && now.deactivationReasons == 0 && !now.statusBarDisabled && focus == scene && !_bundleID;
    XRSDebugLog(@"[check] %@ ok=%d front=%d fg=%d full=%d size=%@ reasons=%lu orientation=%ld statusBarOff=%d focus=%d window=%d", bundleID, ok, isFront, now.isForeground, big,
                NSStringFromCGSize(now.frame.size), (unsigned long)now.deactivationReasons, (long)now.interfaceOrientation, now.statusBarDisabled, focus == scene, _bundleID != nil);
}

- (void)debugWindowLevel:(CGFloat)level {
    _window.windowLevel = level;
    XRSDebugLog(@"[window] level=%.0f", level);
}

- (void)debugFocusMainApp:(BOOL)mainApp {
    FBScene *scene = mainApp ? [self mainAppScene] : _scene;
    XRSDebugLog(@"[keyboard] debug focus main=%d scene=%d", mainApp, scene != nil);
    if (scene.isValid) [[self focusController] userFocusRequestForScene:scene reason:@"xrsylph" completion:nil];
}

- (void)debugKeyboardStyle:(NSString *)name {
    NSUInteger style = [@[@"float", @"attach", @"native"] indexOfObject:name];
    if (style == NSNotFound) return;
    XRSWritePref(kXRSKeyboardStyle, @(style), NO);
    [XRSPrefs.shared reload];
    if (_keyboardPresenter) [self hideKeyboard];
    [self updateKeyboard];
}

// 从标题栏到输入栏各取一点，看判成哪种
- (void)debugZones {
    CGRect f = _card.frame;
    CGFloat x = CGRectGetMidX(f);
    XRSDebugLog(@"[window] zones above=%ld title=%ld content=%ld input=%ld", (long)[self grabZoneAt:CGPointMake(x, f.origin.y - 10)], (long)[self grabZoneAt:CGPointMake(x, f.origin.y + 14)],
                (long)[self grabZoneAt:CGPointMake(x, CGRectGetMidY(f))], (long)[self grabZoneAt:CGPointMake(x, CGRectGetMaxY(f) - 8)]);
}

// 模拟拖一段再放回、拉边、按住标题栏，看帧数和结果
- (void)debugGrab:(NSString *)kind amount:(CGFloat)amount {
    if (!_card) return;
    BOOL drag = [kind isEqualToString:@"drag"], hold = [kind isEqualToString:@"hold"];
    NSUInteger generation = _generation;
    if (drag) [self dragBegan];
    else {
        _grabKind = hold ? XRSGrabGrow : XRSGrabPull;
        [self growBegan];
    }
    for (int i = 1; i <= 60; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 8 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation || hold) return;
        if (drag) [self dragBy:CGPointMake(-amount / 60, amount / 60)];
        else [self setGrow:XRSGrowForPull(self->_dragFrame, amount * i / 60, NO, [self screenBounds])];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((hold ? amount : 0.6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != self->_generation) return;
        if (drag) [self dragEnded:0 cancelled:NO];
        else [self growEnded:NO];
    });
}

- (void)debugPush {
    int rows = 0;
    double start = CACurrentMediaTime();
    int busy = [self busyRows:&rows];
    XRSDebugLog(@"[push] now %@ rows %d of %d place=%ld took %.1fms", _bundleID, busy, rows, (long)[XRSPrefs.shared placeForBundleID:_bundleID], (CACurrentMediaTime() - start) * 1000);
}

- (void)debugLift:(CGFloat)lift shift:(CGFloat)shift {
    if (!isnan(lift)) sDebugLift = lift;
    if (!isnan(shift)) sDebugShift = shift;
    [self updateLift];
    XRSDebugLog(@"[window] lift=%.0f shift=%.0f", _lift, _shift);
}

- (void)debugKeepHeight:(BOOL)keep {
    _debugKeepHeight = keep;
    [self updateKeyboard];
}
#endif

#pragma mark - 关闭

- (void)close {
    if (!_bundleID) return;
    XRSDebugLog(@"[window] close %@", _bundleID);
    FBScene *scene = _scene;
    [self tearDown];
    [self restoreScene:scene background:YES];
}

- (void)handOffToSystemQuietly:(BOOL)quiet {
    if (!_bundleID || _launching) return;
    XRSDebugLog(@"[window] hand off %@", _bundleID);
    FBScene *scene = _scene;
    XRSDebugTimeMark(@"hand off");
    [self animateSnapshotAwayQuietly:quiet];
    XRSDebugTimeMark(@"snapshot");
    // 先把动画交给渲染进程：后面撤小窗、打开 App 会占住主线程，不提交的话动画要等它们做完才开始
    [CATransaction flush];
    XRSDebugTimeMark(@"flush");
    // 键盘的归属留给这个 App：先撤掉的话，全屏后系统不一定会重新交给它
    [self tearDownKeepingFocus:YES];
    XRSDebugTimeMark(@"tear down");
    [self restoreScene:scene background:NO];
    XRSDebugTimeMark(@"restore");
    // 不等系统确认，以免拖住打开过程；过一会儿再核对，画面大小不对就补一次
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        if (!scene.isValid || [self hostsScene:scene]) return;
        CGSize size = scene.settings.frame.size;
        if (XRSIsFullScreen(size, self->_fullSize)) return;
        XRSDebugLog(@"[window] hand off left size %@, restore again", NSStringFromCGSize(size));
        [self restoreScene:scene background:NO];
    });
}

// 画面马上交还给系统，收起动画用截图播放：动画和交还互不等待，动画出问题也不会卡住全屏打开
// 用户自己关掉时，小窗收成图标卡片，从靠着的那一边滑出去
- (void)closeSliding {
    if (!_bundleID) return;
    UIWindowScene *ws = _window.windowScene;
    if (_card && ws) {
        CGSize size = _card.bounds.size;
        UIView *shot = [_card.body snapshotViewAfterScreenUpdates:NO];
        XRSCardView *card = [[XRSCardView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
        shot.frame = card.bounds;
        if (shot) [card.body addSubview:shot];
        UIView *cover = [self iconCoverWithSize:kXRSCardIcon];
        cover.frame = card.bounds;
        cover.subviews.firstObject.center = CGPointMake(size.width / 2, size.height / 2);
        cover.alpha = _leaving.alpha;
        [card.body addSubview:cover];
        card.center = _card.center;
        card.transform = _card.transform;
        CGFloat exit = size.width * kXRSPushedScale / 2 + 12;
        CGFloat x = _card.center.x > _fullSize.width / 2 ? _fullSize.width + exit : -exit;
        XRSWindow *w = [[XRSWindow alloc] initWithWindowScene:ws];
        w.windowLevel = _window.windowLevel;
        w.userInteractionEnabled = NO;
        w.rootViewController = [XRSRootViewController new];
        [w.rootViewController.view addSubview:card];
        w.hidden = NO;
        [UIView animateWithDuration:0.12 animations:^{ cover.alpha = 1; }];
        [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            card.transform = CGAffineTransformMakeScale(kXRSPushedScale, kXRSPushedScale);
            card.center = CGPointMake(x, card.center.y);
        } completion:^(BOOL finished) {
            w.hidden = YES;
            w.windowScene = nil;
        }];
    }
    NSString *bundleID = _bundleID;
    [self close];
    [XRSPrelaunch windowClosedForBundleID:bundleID];
}

- (void)animateSnapshotAwayQuietly:(BOOL)quiet {
    // 已经按整屏排好时截整个画面，包括小窗里没露出来的下半截，展开时跟着露出来
    UIView *shot = _goingFull && _wide ? [_content snapshotViewAfterScreenUpdates:NO] : [_card.body snapshotViewAfterScreenUpdates:NO];
    if (!shot || !_window.windowScene) return;
    XRSWindow *w = [[XRSWindow alloc] initWithWindowScene:_window.windowScene];
    w.windowLevel = _window.windowLevel;
    w.userInteractionEnabled = NO;
    w.rootViewController = [XRSRootViewController new];
    if (_goingFull) {
        [self expandSnapshot:shot in:w quiet:quiet];
        return;
    }
    shot.frame = _card.frame;
    shot.layer.cornerRadius = kXRSCorner;
    shot.clipsToBounds = YES;
    [w.rootViewController.view addSubview:shot];
    w.hidden = NO;
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        shot.transform = CGAffineTransformMakeScale(0.2, 0.2);
        shot.alpha = 0;
    } completion:^(BOOL finished) {
        w.hidden = YES;
        w.windowScene = nil;
    }];
}

// 从松手的样子展开到整屏，快到时淡掉，露出下面系统打开的 App。
// 已经按整屏排好时，截图就是 App 全屏的样子，展开到底正好重合。
// 没来得及排好时小窗比整屏矮，外面套一层底色一起展开，截图放到 App 全屏后标题栏所在的高度
- (void)expandSnapshot:(UIView *)shot in:(UIWindow *)w quiet:(BOOL)quiet {
    CGSize card = _card.bounds.size, size = _wide ? [self sceneSize] : card;
    CGFloat from = _card.transform.a, start = _wide ? from * [self contentScale] : from, end = _fullSize.width / size.width;
    CGFloat startTop = _wide ? kXRSHead * from - _topInset * start : 0;     // 截图的顶边离底板顶边多远
    CGFloat endTop = _wide ? 0 : MAX(0, _topInset - kXRSHead / [self contentScale]);
    UIView *panel = [[UIView alloc] initWithFrame:_card.frame];
    panel.backgroundColor = UIColor.secondarySystemBackgroundColor;
    panel.layer.cornerRadius = kXRSCorner * from;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.clipsToBounds = YES;
    shot.bounds = (CGRect){CGPointZero, size};
    shot.transform = CGAffineTransformMakeScale(start, start);
    shot.center = CGPointMake(card.width * from / 2, startTop + size.height * start / 2);
    [panel addSubview:shot];
    [w.rootViewController.view addSubview:panel];
    w.hidden = NO;
    CGRect full = {CGPointZero, _fullSize};
    [UIView animateWithDuration:0.34 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:0 animations:^{
        panel.frame = full;
        panel.layer.cornerRadius = kXRSScreenCorner;
        shot.transform = CGAffineTransformMakeScale(end, end);
        shot.center = CGPointMake(full.size.width / 2, endTop + size.height * end / 2);
    } completion:nil];
    // 系统的动画关不掉时，盖到它放完再淡
    [UIView animateWithDuration:0.18 delay:quiet ? 0.3 : 0.6 options:UIViewAnimationOptionCurveEaseInOut animations:^{ panel.alpha = 0; } completion:^(BOOL finished) {
        w.hidden = YES;
        w.windowScene = nil;
    }];
}

- (void)tearDown { [self tearDownKeepingFocus:NO]; }

- (void)tearDownKeepingFocus:(BOOL)keepFocus {
    _generation++;
    if (_presenter) [self recordWindowOpen:NO];
    if (_scene.isValid && !keepFocus) [[self focusController] removeKeyboardFocusFromScene:_scene];
    [_scene.layerManager removeObserver:self];
    [self hideKeyboard];
    _keyboardDismissed = NO;
    _movedForKeyboard = NO;
    _reapplyCount = 0;
    _pendingResponse = nil;
    [_presenter deactivate];
    [_presenter.presentationView removeFromSuperview];
    [_presenter invalidate];
    _presenter = nil;
    _window.hidden = YES;
    _window.windowScene = nil;
    _window = nil;
    _card = nil;
    [_grab detach];
    _grab = nil;
    [_ticker stop];
    _ticker = nil;
    _wide = NO;
    _goingFull = NO;
    _moved = NO;
    _grow = 0;
    _feedback = nil;
    _clip = _content = _grabArea = _leaving = _leftHandle = _rightHandle = nil;
    _waiting = nil;
    _waitingIcon = nil;
    _scene = nil;
    _bundleID = nil;
    _covered = NO;
    [self callReady];
}
@end
