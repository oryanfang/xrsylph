#import "XRSWindowController.h"
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import "XRSPrivate.h"
#import "XRSBootGuard.h"
#import "XRSDebug.h"
#import "XRSGeometry.h"
#import "XRSPrefs.h"

static const CGFloat kXRSGrabHeight = 22;       // 把手的触摸区，浮在 App 标题栏中间，两侧留给返回和右上角按钮
static const CGFloat kXRSGrabRatio = 0.4;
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
static const CGFloat kXRSFillet = 12;                   // 键盘比小窗宽出来的地方，用内凹的弧线接上
static const NSTimeInterval kXRSKeyboardFresh = 1.5;    // 刚弹出不久又收起，多半是切换 App 时系统在来回切换输入归属
static const NSTimeInterval kXRSKeyboardHold = 0.4;     // 这种收起先等一等，期间再弹出就当作没收起过
static const CGFloat kXRSMinContentHeight = 300;       // 键盘再高，小窗里的 App 也至少有这么高
static const NSTimeInterval kXRSKeyboardSettle = 0.05;  // 收起和弹出的通知会在几毫秒内接连到，合并成一次处理
static const NSTimeInterval kXRSKeyboardSlide = 0.4;    // 键盘收起动画的时长，播完再撤走画面
static const NSInteger kXRSPriority = 100;      // 高于系统自己的显示者，画面才会给小窗
static const int kXRSMaxReapply = 5;            // 连续抢回这么多次还不行就关掉小窗，不和系统一直抢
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

@implementation XRSWindowController {
    XRSWindow *_window;
    UIView *_clip;              // 显示区域，裁掉 App 顶部给灵动岛留的空白
    UIView *_content;           // 缩放加在这一层：系统更新画面时会重置 presentationView 自己的 transform 和 frame
    UIView *_card, *_grabArea, *_grabber, *_leftHandle, *_rightHandle;
    NSUInteger _controlsShown;          // 每次点把手加一，让上一次的自动隐藏失效
    UIVisualEffectView *_controls;      // 全屏和关闭，点把手才出现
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
    CGSize _fullSize, _contentSize;     // _contentSize 是看得见的部分，scene 比它高出 _topInset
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
    XRSPrefs *p = XRSPrefs.shared;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    return XRSCardSize(CGSizeMake(screen.width, round(screen.height * p.heightRatio)), [p scaleForBundleID:bundleID]);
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
        [self presentScene:scene];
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
    // App 按整屏宽度、较短的高度运行，再整体缩小。只靠缩小的话，占地小了字也看不清
    _contentSize = CGSizeMake(_fullSize.width, round(_fullSize.height * XRSPrefs.shared.heightRatio));
    _openHeight = _contentSize.height;
    _scene = scene;
    _savedSafeArea = scene.settings.safeAreaInsetsPortrait;
    _topInset = _savedSafeArea.top > 0 ? _savedSafeArea.top : 59;
    _savedPeriphery = scene.settings.peripheryInsets;
    _savedStatusBarDisabled = scene.settings.statusBarDisabled;
    _savedFrame = scene.settings.frame;
    _savedOrientation = scene.settings.interfaceOrientation;
    _savedReasons = scene.settings.deactivationReasons;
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

// 把顶部安全区设成 0 对 App 不起作用（「设置」实测仍留 59 点），所以照常保留，再由 _clip 裁掉
- (void)fillSettings:(UIMutableApplicationSceneSettings *)settings {
    settings.frame = (CGRect){CGPointZero, [self sceneSize]};
    settings.interfaceOrientation = UIInterfaceOrientationPortrait;
    settings.safeAreaInsetsPortrait = UIEdgeInsetsMake(_topInset, 0, 0, 0);
    settings.peripheryInsets = UIEdgeInsetsZero;
    settings.statusBarDisabled = YES;
    settings.deactivationReasons = 0;
    settings.foreground = YES;
}

- (void)applySettings {
    [_scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) { [self fillSettings:settings]; }];
}

- (BOOL)hostsScene:(id)scene { return _presenter && scene == _scene; }

// 切换主 App 时，系统会把不在主布局里的 App 放回后台，画面随即清空，小窗会闪白。
// 在设置生效前改回来，App 不会经历这次退出
- (id)settingsForScene:(FBScene *)scene replacing:(id)settings {
    if (![self hostsScene:scene]) return settings;
    UIMutableApplicationSceneSettings *now = settings;
    BOOL background = !now.isForeground;
    if (!background && CGSizeEqualToSize(now.frame.size, [self sceneSize])) return settings;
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
    CGRect frame = usable ? _savedFrame : (CGRect){CGPointZero, _fullSize};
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
        if (!now.isForeground || !CGSizeEqualToSize(now.frame.size, [self sceneSize])) {
            XRSDebugLog(@"[window] changed by system fg=%d frame=%@ reasons=%lu, reapply", now.isForeground, NSStringFromCGRect(now.frame), (unsigned long)now.deactivationReasons);
            if (++self->_reapplyCount > kXRSMaxReapply) {
                [self close];
                return;
            }
            [self applySettings];
        } else {
            self->_reapplyCount = 0;
        }
        [self recheckKeyboard];
        [self watchSceneWithGeneration:generation];
    });
}

#pragma mark - 界面

- (void)buildWindowIn:(UIWindowScene *)ws {
    _window = [[XRSWindow alloc] initWithWindowScene:ws];
    _window.windowLevel = UIWindowLevelNormal + 50;     // 在 App 之上，在横幅、控制中心和锁屏之下；数值待真机核对
    _window.backgroundColor = UIColor.clearColor;
    _window.rootViewController = [XRSRootViewController new];
    _scale = [XRSPrefs.shared scaleForBundleID:_bundleID];

    _card = [UIView new];
    _card.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _card.layer.cornerRadius = kXRSCorner;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;

    CGSize scene = [self sceneSize];
    _content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, scene.width, scene.height)];
    [_content addSubview:_presenter.presentationView];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    [_clip addSubview:_content];
    [_card addSubview:_clip];

    _grabArea = [UIView new];
    [_grabArea addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [_grabArea addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleControls)]];
    _grabArea.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];
    _grabber = [UIView new];
    _grabber.backgroundColor = [UIColor.systemGrayColor colorWithAlphaComponent:0.9];
    _grabber.layer.cornerRadius = 2;
    [_grabArea addSubview:_grabber];
    [_card addSubview:_grabArea];
    [self buildControls];
    if (XRSPrefs.shared.dragResize) {
        _leftHandle = [self addHandle];
        _rightHandle = [self addHandle];
    }

    CGSize size = [self cardSize];
    CGPoint origin = CGRectIsNull(_openFrame) ? CGPointMake(_fullSize.width - size.width, 0) : _openFrame.origin;
    _card.frame = XRSSettledFrame((CGRect){origin, size}, [self bounds]);
    [self layoutCard];
    [_window.rootViewController.view addSubview:_card];
    _window.alpha = _covered ? 0 : 1;
    _window.hidden = NO;        // 不调 makeKeyWindow：主 App 应当保持活跃
}

// 底部两个角都能缩放：小窗靠左或靠右时，总有一个角在屏幕内侧
- (UIView *)addHandle {
    UIView *v = [UIView new];
    v.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.01];     // 近乎透明，仍能收到触摸
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resize:)]];
    [_card addSubview:v];
    return v;
}

static BOOL XRSUsesChinese(void) {
    NSInteger language = XRSPrefs.shared.language;
    return language ? language == 1 : [NSLocale.preferredLanguages.firstObject hasPrefix:@"zh"];
}

- (void)buildControls {
    _controls = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
    _controls.layer.cornerRadius = 17;
    _controls.clipsToBounds = YES;
    _controls.hidden = YES;
    NSArray *items = @[@[@"arrow.up.left.and.arrow.down.right", NSStringFromSelector(@selector(goFullScreen)), @"全屏", @"Full Screen"], @[@"xmark", NSStringFromSelector(@selector(close)), @"关闭", @"Close"]];
    for (NSUInteger i = 0; i < items.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setImage:[UIImage systemImageNamed:items[i][0] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        b.tintColor = UIColor.labelColor;
        b.accessibilityLabel = XRSUsesChinese() ? items[i][2] : items[i][3];
        b.frame = CGRectMake(i * 48, 0, 48, 34);
        [b addTarget:self action:NSSelectorFromString(items[i][1]) forControlEvents:UIControlEventTouchUpInside];
        [_controls.contentView addSubview:b];
    }
    [_card addSubview:_controls];
}

- (void)toggleControls {
    _controls.hidden = !_controls.hidden;
    NSUInteger shown = ++_controlsShown;
    if (_controls.hidden) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (shown == self->_controlsShown) self->_controls.hidden = YES;
    });
}

// 走系统正常的打开流程，会经过交还画面的拦截
- (void)goFullScreen {
    XRSDebugLog(@"[window] full screen button");
    if (_bundleID) [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:_bundleID suspended:NO];
}

- (CGSize)cardSize { return XRSCardSize(_contentSize, _scale); }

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
    _card.layer.maskedCorners = _keyboardClip && _keyboardStyle == XRSKeyboardAttached ? top : (top | bottom);
}

- (void)layoutCard {
    CGSize s = _card.bounds.size;
    CGFloat grabWidth = round(s.width * kXRSGrabRatio);
    _grabArea.frame = CGRectMake((s.width - grabWidth) / 2, 0, grabWidth, kXRSGrabHeight);
    _grabber.frame = CGRectMake((grabWidth - 32) / 2, 4, 32, 4);
    _controls.frame = CGRectMake((s.width - 96) / 2, kXRSGrabHeight + 4, 96, 34);
    _leftHandle.frame = CGRectMake(0, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    _rightHandle.frame = CGRectMake(s.width - kXRSHandle, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    _content.transform = CGAffineTransformMakeScale(_scale, _scale);
    [self updateCorners];
    CGSize scene = [self sceneSize];
    _clip.frame = CGRectMake(0, 0, s.width, s.height);
    _content.center = CGPointMake(s.width / 2, (scene.height / 2 - _topInset) * _scale);
}

static BOOL XRSPanEnded(UIPanGestureRecognizer *pan) {
    return pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled;
}

- (void)resize:(UIPanGestureRecognizer *)pan {
    BOOL left = pan.view == _leftHandle;
    if (pan.state == UIGestureRecognizerStateBegan) _scaleAtStart = _scale;
    CGFloat dx = [pan translationInView:_window.rootViewController.view].x * (left ? -1 : 1);
    _scale = XRSClampScale(_scaleAtStart + dx / _contentSize.width, kXRSScaleMin, kXRSScaleMax);
    _card.frame = XRSResizedFrame(_card.frame, [self cardSize], left);
    [self layoutCard];
    [self layoutKeyboard];
    if (!XRSPanEnded(pan)) return;
    XRSDebugLog(@"[window] scale=%.3f", _scale);
    NSDictionary *scales = [XRSPrefs.shared scalesBySettingScale:_scale forBundleID:_bundleID];
    if (scales) {
        XRSWritePref(kXRSScales, scales, NO);
        [XRSPrefs.shared reload];
    }
    [self moveCardTo:XRSSettledFrame(_card.frame, [self bounds])];      // 只改了大小，键盘收起后仍回原处
}

- (void)reloadScale {
    CGFloat scale = [XRSPrefs.shared scaleForBundleID:_bundleID];
    if (!_card || scale == _scale) return;
    _scale = scale;
    if ([self typing]) [self avoidKeyboard];
    else [self moveCardTo:[self homeFrame]];
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    UIView *root = _window.rootViewController.view;
    CGPoint t = [pan translationInView:root];
    [pan setTranslation:CGPointZero inView:root];
    CGRect f = XRSDraggedFrame(CGRectOffset(_card.frame, t.x, t.y), [self bounds]);
    if (XRSPanEnded(pan)) [self settle:f];
    else {
        _card.frame = f;
        [self layoutKeyboard];
    }
}

- (void)settle:(CGRect)f {
    _movedForKeyboard = NO;     // 用户自己挪过，键盘收起时不再放回原处
    _arranged = YES;
    [self moveCardTo:XRSSettledFrame(f, [self bounds])];
}

- (void)moveCardTo:(CGRect)f {
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_card.frame = f;
        [self layoutCard];
        [self layoutKeyboard];
    } completion:nil];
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
    if (!_card) return;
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
// App 就会在底部多留一截空白，所以键盘在时把画面缩短到键盘上沿
- (void)setContentHeight:(CGFloat)height {
#if XRS_DEBUG
    if (_debugKeepHeight) height = _openHeight;
#endif
    if (height == _contentSize.height) return;
    XRSDebugLog(@"[keyboard] content height %.0f -> %.0f", _contentSize.height, height);
    _contentSize.height = height;
    [self applySettings];
    CGSize scene = [self sceneSize];
    _content.bounds = CGRectMake(0, 0, scene.width, scene.height);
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

- (void)handOffToSystem {
    if (!_bundleID || _launching) return;
    XRSDebugLog(@"[window] hand off %@", _bundleID);
    FBScene *scene = _scene;
    [self animateSnapshotAway];
    // 键盘的归属留给这个 App：先撤掉的话，全屏后系统不一定会重新交给它
    [self tearDownKeepingFocus:YES];
    [self restoreScene:scene background:NO];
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
- (void)animateSnapshotAway {
    UIView *shot = [_card snapshotViewAfterScreenUpdates:NO];
    if (!shot || !_window.windowScene) return;
    XRSWindow *w = [[XRSWindow alloc] initWithWindowScene:_window.windowScene];
    w.windowLevel = _window.windowLevel;
    w.userInteractionEnabled = NO;
    w.rootViewController = [XRSRootViewController new];
    shot.frame = _card.frame;
    shot.layer.cornerRadius = _card.layer.cornerRadius;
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
    _clip = _content = _card = _grabArea = _grabber = _leftHandle = _rightHandle = nil;
    _controls = nil;
    _scene = nil;
    _bundleID = nil;
    _covered = NO;
    [self callReady];
}
@end
