#import "XRSWindowController.h"
#import "XRSPrivate.h"
#import "XRSDebug.h"
#import "XRSGeometry.h"
#import "XRSPrefs.h"

static const CGFloat kXRSGrabHeight = 22;       // 把手的触摸区，浮在 App 标题栏中间，两侧留给返回和右上角按钮
static const CGFloat kXRSGrabRatio = 0.4;
static const CGFloat kXRSTop = 59 + 8;          // 让开灵动岛
static const CGFloat kXRSHandle = 26;
static const CGFloat kXRSEdge = 8;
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

@interface XRSRootViewController : UIViewController
@end
@implementation XRSRootViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

@implementation XRSWindowController {
    XRSWindow *_window;
    UIView *_clip;              // 显示区域，裁掉 App 顶部给灵动岛留的空白
    UIView *_content;           // 缩放加在这一层：系统更新画面时会重置 presentationView 自己的 transform 和 frame
    UIView *_card, *_grabArea, *_grabber, *_leftHandle, *_rightHandle;
    UIVisualEffectView *_controls;      // 全屏和关闭，点把手才出现
    BOOL _movedForKeyboard;
    CGRect _frameBeforeKeyboard;
    CGSize _fullSize, _contentSize;     // _contentSize 是看得见的部分，scene 比它高出 _topInset
    CGFloat _topInset;
    CGFloat _scale, _scaleAtStart;
    UIEdgeInsets _savedSafeArea, _savedPeriphery;       // 打开小窗前的值，还给系统时恢复
    BOOL _savedStatusBarDisabled;
    FBScene *_scene;
    _UIScenePresenter *_presenter;
    BOOL _launching;            // 自己发起的后台启动也走系统的打开流程，期间不能当成「主屏幕要打开它」
    BOOL _openOnLeft;
    CGFloat _openCenterY;       // 0 表示放在最上面
    NSSet *_pendingActions;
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
    [self openBundleID:bundleID onLeft:NO centerY:0 actions:nil];
}

- (void)openBundleID:(NSString *)bundleID onLeft:(BOOL)left centerY:(CGFloat)centerY actions:(NSSet *)actions {
    if (_bundleID) [self close];
    NSString *reason = [self blockReasonFor:bundleID];
    if (reason) {
        XRSDebugLog(@"[window] open %@ refused: %@", bundleID, reason);
        return;
    }
    _bundleID = [bundleID copy];
    _openOnLeft = left;
    _openCenterY = centerY;
    _pendingActions = [actions copy];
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
    for (NSString *name in @[@"isForeground", @"frame", @"safeAreaInsetsPortrait", @"peripheryInsets", @"statusBarDisabled", @"deactivationReasons"]) {
        if ([scene.settings respondsToSelector:NSSelectorFromString(name)]) continue;
        XRSDebugLog(@"[window] settings has no %@, give up", name);
        [self tearDown];
        return;
    }
    _fullSize = ws.screen.bounds.size;
    // App 按整屏宽度、较短的高度运行，再整体缩小。只靠缩小的话，占地小了字也看不清
    _contentSize = CGSizeMake(_fullSize.width, round(_fullSize.height * XRSPrefs.shared.heightRatio));
    _scene = scene;
    _savedSafeArea = scene.settings.safeAreaInsetsPortrait;
    _topInset = _savedSafeArea.top > 0 ? _savedSafeArea.top : 59;
    _savedPeriphery = scene.settings.peripheryInsets;
    _savedStatusBarDisabled = scene.settings.statusBarDisabled;
    _presenter = [scene.uiPresentationManager createPresenterWithIdentifier:@"com.xyrith.xrsylph" priority:kXRSPriority];
    [self applySettings];
    [_presenter activate];
    [self buildWindowIn:ws];
    XRSDebugLog(@"[window] presented %@ view=%@", scene.identifier, NSStringFromClass(_presenter.presentationView.class));
    if (_pendingActions.count) [scene sendActions:_pendingActions];
    _pendingActions = nil;
    [self takeKeyboardFocus];
    [self watchSceneWithGeneration:_generation];
}

- (CGSize)sceneSize {
    return CGSizeMake(_contentSize.width, _contentSize.height + _topInset);
}

// 把顶部安全区设成 0 对 App 不起作用（「设置」实测仍留 59 点），所以照常保留，再由 _clip 裁掉
- (void)applySettings {
    CGRect frame = {CGPointZero, [self sceneSize]};
    UIEdgeInsets safe = UIEdgeInsetsMake(_topInset, 0, 0, 0);
    [_scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.frame = frame;
        settings.interfaceOrientation = UIInterfaceOrientationPortrait;
        settings.safeAreaInsetsPortrait = safe;
        settings.peripheryInsets = UIEdgeInsetsZero;
        settings.statusBarDisabled = YES;
        settings.deactivationReasons = 0;
        settings.foreground = YES;
    }];
}

// 恢复成整屏的设置，全屏打开时才不会露出缩短过的画面
- (void)restoreScene:(FBScene *)scene background:(BOOL)background {
    if (!scene.isValid) return;
    CGRect full = {CGPointZero, _fullSize};
    UIEdgeInsets safe = _savedSafeArea, periphery = _savedPeriphery;
    BOOL statusBarDisabled = _savedStatusBarDisabled;
    [scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.frame = full;
        settings.safeAreaInsetsPortrait = safe;
        settings.peripheryInsets = periphery;
        settings.statusBarDisabled = statusBarDisabled;
        if (background) settings.foreground = NO;
    }];
}

// App 自己退出或被系统清掉时，收走空窗口
- (void)watchSceneWithGeneration:(NSUInteger)generation {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation) return;
        if (!self->_scene.isValid) {
            XRSDebugLog(@"[window] scene gone");
            [self tearDown];
            return;
        }
        // 系统重新安排前台 App 时，会把不在主布局里的 App 放回后台，小窗就黑了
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
    _card.layer.cornerRadius = 14;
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
    _leftHandle = [self addHandle];
    _rightHandle = [self addHandle];

    CGSize size = [self cardSize];
    CGRect f = CGRectMake(_openOnLeft ? 0 : _fullSize.width - size.width, _openCenterY > 0 ? _openCenterY - size.height / 2 : 0, size.width, size.height);
    _card.frame = XRSSettledFrame(f, [self bounds]);
    [self layoutCard];
    [_window.rootViewController.view addSubview:_card];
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

- (void)buildControls {
    _controls = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
    _controls.layer.cornerRadius = 17;
    _controls.clipsToBounds = YES;
    _controls.hidden = YES;
    NSArray *items = @[@[@"arrow.up.left.and.arrow.down.right", NSStringFromSelector(@selector(goFullScreen))], @[@"xmark", NSStringFromSelector(@selector(close))]];
    for (NSUInteger i = 0; i < items.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setImage:[UIImage systemImageNamed:items[i][0] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        b.tintColor = UIColor.labelColor;
        b.frame = CGRectMake(i * 48, 0, 48, 34);
        [b addTarget:self action:NSSelectorFromString(items[i][1]) forControlEvents:UIControlEventTouchUpInside];
        [_controls.contentView addSubview:b];
    }
    [_card addSubview:_controls];
}

- (void)toggleControls {
    _controls.hidden = !_controls.hidden;
    if (_controls.hidden) return;
    UIView *controls = _controls;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ controls.hidden = YES; });
}

// 走系统正常的打开流程，会经过交还画面的拦截
- (void)goFullScreen {
    if (_bundleID) [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:_bundleID suspended:NO];
}

- (CGSize)cardSize { return XRSCardSize(_contentSize, _scale); }
- (XRSBounds)bounds { return (XRSBounds){_fullSize, kXRSTop, kXRSEdge}; }

- (void)layoutCard {
    CGSize s = _card.bounds.size;
    CGFloat grabWidth = round(s.width * kXRSGrabRatio);
    _grabArea.frame = CGRectMake((s.width - grabWidth) / 2, 0, grabWidth, kXRSGrabHeight);
    _grabber.frame = CGRectMake((grabWidth - 32) / 2, 4, 32, 4);
    _controls.frame = CGRectMake((s.width - 96) / 2, kXRSGrabHeight + 4, 96, 34);
    _leftHandle.frame = CGRectMake(0, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    _rightHandle.frame = CGRectMake(s.width - kXRSHandle, s.height - kXRSHandle, kXRSHandle, kXRSHandle);
    _content.transform = CGAffineTransformMakeScale(_scale, _scale);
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
    if (!XRSPanEnded(pan)) return;
    XRSDebugLog(@"[window] scale=%.3f", _scale);
    NSDictionary *scales = [XRSPrefs.shared scalesBySettingScale:_scale forBundleID:_bundleID];
    if (scales) {
        XRSWritePref(kXRSScales, scales, NO);
        [XRSPrefs.shared reload];
    }
    [self settle:_card.frame];
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    UIView *root = _window.rootViewController.view;
    CGPoint t = [pan translationInView:root];
    [pan setTranslation:CGPointZero inView:root];
    CGRect f = XRSDraggedFrame(CGRectOffset(_card.frame, t.x, t.y), [self bounds]);
    if (XRSPanEnded(pan)) [self settle:f];
    else _card.frame = f;
}

- (void)settle:(CGRect)f {
    _movedForKeyboard = NO;     // 用户自己挪过，键盘收起时不再放回原处
    [self moveCardTo:XRSSettledFrame(f, [self bounds])];
}

- (void)moveCardTo:(CGRect)f {
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_card.frame = f; } completion:nil];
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

- (void)keyboardWillChangeFrame:(NSNotification *)note {
    if (!_card) return;
    CGRect k = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    BOOL visible = k.size.height > 0 && k.origin.y < _fullSize.height;
    XRSDebugLog(@"[keyboard] frame=%@ visible=%d", NSStringFromCGRect(k), visible);
    if (visible) {
        CGRect base = _movedForKeyboard ? _frameBeforeKeyboard : _card.frame;
        CGRect f = XRSFrameAvoidingKeyboard(base, [self bounds], k.origin.y);
        if (CGRectEqualToRect(f, _card.frame)) return;
        _frameBeforeKeyboard = base;
        _movedForKeyboard = YES;
        [self moveCardTo:f];
    } else if (_movedForKeyboard) {
        _movedForKeyboard = NO;
        [self moveCardTo:_frameBeforeKeyboard];
    }
}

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
    [self tearDown];
    [self restoreScene:scene background:NO];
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

- (void)tearDown {
    _generation++;
    if (_scene.isValid) [[self focusController] removeKeyboardFocusFromScene:_scene];
    _movedForKeyboard = NO;
    _reapplyCount = 0;
    _pendingActions = nil;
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
}
@end
