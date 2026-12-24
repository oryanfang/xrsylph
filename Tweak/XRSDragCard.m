#import "XRSDragCard.h"
#import "XRSDebug.h"

@interface UIImage (XRSPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end

UIImage *XRSAppIcon(NSString *bundleID) {
    if (![UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) return nil;
    return [UIImage _applicationIconImageForBundleIdentifier:bundleID format:2 scale:UIScreen.mainScreen.scale];
}

@interface CADisplayLink (XRSPrivate)
- (void)setHighFrameRateReason:(uint32_t)reason;
@end

#if XRS_DEBUG
int XRSDebugFrameRateMode = 2;      // 对比用：0 系统默认，1 只申请 120，2 再附上理由
#endif

static const CGSize kCard = {108, 146};
static const CGFloat kBannerCorner = 24, kCardCorner = 22, kWindowCorner = 14;
static const CGFloat kBannerIcon = 38, kBannerIconInset = 14;       // 横幅里图标的大小和左边距

static const CGFloat kLifted = 1.03, kReady = 1.07;     // 浮起时、可以松手时的大小
// 松手后位置和大小用同一个频率的弹簧，同时到位；临界阻尼，不来回晃
static const CGFloat kSettle = 18;
static const CGFloat kMaxFling = 1000;

typedef NS_ENUM(NSInteger, XRSCardState) { XRSCardDragging, XRSCardGrowing, XRSCardReturning, XRSCardDone };

static CGFloat XRSMix(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }
static CGFloat XRSSmooth(CGFloat t) { t = XRSClampScale(t, 0, 1); return t * t * (3 - 2 * t); }
// 和帧率无关的逼近：rate 越大越快
static CGFloat XRSApproach(CGFloat value, CGFloat target, CGFloat rate, CGFloat dt) { return value + (target - value) * (1 - exp(-dt * rate)); }

static void XRSSpring(CGFloat *value, CGFloat *velocity, CGFloat target, CGFloat dt) {
    for (int i = 0; i < 4; i++) {
        CGFloat h = dt / 4;
        *velocity += ((target - *value) * kSettle * kSettle - *velocity * 2 * kSettle) * h;
        *value += *velocity * h;
    }
}

@interface XRSDragCard ()
- (void)step:(CADisplayLink *)link;
#if XRS_DEBUG
- (void)countFrame:(CADisplayLink *)link cost:(CFTimeInterval)cost;
- (void)logFrames:(NSString *)name;
#endif
@end

// CADisplayLink 会强引用 target，中间隔一层，卡片才能正常释放
@interface XRSDragCardTicker : NSObject
@property (nonatomic, weak) XRSDragCard *card;
@end
@implementation XRSDragCardTicker
- (void)tick:(CADisplayLink *)link {
    XRSDragCard *card = self.card;
#if XRS_DEBUG
    CFTimeInterval start = CACurrentMediaTime();
#endif
    if (card) [card step:link];
#if XRS_DEBUG
    [card countFrame:link cost:CACurrentMediaTime() - start];
#endif
    if (card) return;
    [link invalidate];
}
@end

@implementation XRSDragCard {
    UIWindow *_window;
    UIView *_shadow, *_body, *_cover, *_shot;
    UIImageView *_icon;
    CADisplayLink *_link;
    XRSBounds _bounds;
    CGRect _banner, _target;
    CGPoint _start, _grab, _center, _velocity;      // _grab 是手指相对横幅中心的位置
    CGPoint _lastFinger;
    CGFloat _collapse, _lift, _grow;                // 收成卡片、浮起、长成小窗的程度，都是 0 到 1
    CGFloat _collapseSpeed, _growSpeed, _pop;       // _pop 是整体放大的倍数
    XRSCardState _state;
    BOOL _grown, _ready;
    void (^_done)(void);
    XRSDragCard *_alive;        // 松手后调用方可能不再持有，动画播完前留住自己
    UISelectionFeedbackGenerator *_feedback;
#if XRS_DEBUG
    CFTimeInterval _lastFrame, _frameTime, _worst, _cost;
    int _frames;
#endif
}

- (instancetype)initWithBundleID:(NSString *)bundleID windowScene:(UIWindowScene *)scene bounds:(XRSBounds)bounds banner:(UIView *)banner from:(CGPoint)point {
    if (!(self = [super init])) return nil;
    _bounds = bounds;
    _start = _finger = _lastFinger = point;
    _pop = kXRSCardPressed;
    _banner = banner ? [banner convertRect:banner.bounds toCoordinateSpace:UIScreen.mainScreen.coordinateSpace] : CGRectMake(8, 60, bounds.screen.width - 16, 76);
    _center = CGPointMake(CGRectGetMidX(_banner), CGRectGetMidY(_banner));
    // 横幅这时正被压小，记原本的大小
    if (banner) _banner = CGRectMake(_center.x - banner.bounds.size.width / 2, _center.y - banner.bounds.size.height / 2, banner.bounds.size.width, banner.bounds.size.height);
    _grab = CGPointMake(point.x - _center.x, point.y - _center.y);

    _window = [[UIWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = 1101;             // 在横幅和 xrhea 的提示条（1100）之上
    _window.userInteractionEnabled = NO;    // 触摸仍由横幅上的手势接收
    _window.rootViewController = [UIViewController new];
    // 跟随系统外观，不看背后的画面
    BOOL dark = scene.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    XRSDebugLog(@"[banner] style scene=%ld screen=%ld banner=%ld", (long)scene.traitCollection.userInterfaceStyle, (long)UIScreen.mainScreen.traitCollection.userInterfaceStyle, (long)banner.traitCollection.userInterfaceStyle);
    _window.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIView *root = _window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;

    _shadow = [UIView new];
    _shadow.layer.shadowOpacity = dark ? 0.5 : 0.22;
    _shadow.layer.shadowRadius = 14;        // 不随动画变，免得每帧重算模糊
    [root addSubview:_shadow];
    // 用接近不透明的纯色，不用毛玻璃：每帧都在改大小，毛玻璃会把自己的影子也模糊进去，看着发脏
    _body = [UIView new];
    _body.backgroundColor = dark ? [UIColor colorWithRed:0.2 green:0.23 blue:0.27 alpha:0.97] : [UIColor colorWithWhite:0.985 alpha:0.97];
    _body.layer.cornerCurve = kCACornerCurveContinuous;
    _body.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
    _body.layer.borderWidth = dark ? 0.5 : 0;
    _body.clipsToBounds = YES;
    [_shadow addSubview:_body];
    _shot = [banner snapshotViewAfterScreenUpdates:NO];
    if (_shot) [_body addSubview:_shot];
    // 长成后和小窗的底色一样，淡掉时看不出换了一层
    _cover = [UIView new];
    _cover.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [_body addSubview:_cover];
    _icon = [[UIImageView alloc] initWithImage:XRSAppIcon(bundleID)];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    [_body addSubview:_icon];
    [self layout];
    _window.hidden = NO;

    XRSDragCardTicker *ticker = [XRSDragCardTicker new];
    ticker.card = self;
    _link = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
    [self requestHighFrameRate];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    _feedback = [UISelectionFeedbackGenerator new];
    [_feedback prepare];
    return self;
}

// 不申请的话，系统按省电的刷新率驱动，拖动时看着一顿一顿的
- (void)requestHighFrameRate {
#if XRS_DEBUG
    if (XRSDebugFrameRateMode == 0) return;
#endif
    _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
#if XRS_DEBUG
    if (XRSDebugFrameRateMode == 1) return;
#endif
    // 没有在 Info.plist 里声明高刷新率的进程，要附上理由才会给到 120
    if ([_link respondsToSelector:@selector(setHighFrameRateReason:)]) [_link setHighFrameRateReason:1];
}

#if XRS_DEBUG
// 拖动和松手后各记一行：平均每秒多少帧、最慢的一帧、每帧计算用了多久
- (void)countFrame:(CADisplayLink *)link cost:(CFTimeInterval)cost {
    if (_lastFrame > 0) {
        CFTimeInterval gap = link.timestamp - _lastFrame;
        _frames++;
        _frameTime += gap;
        _worst = MAX(_worst, gap);
        _cost = MAX(_cost, cost);
    }
    _lastFrame = link.timestamp;
}
- (void)logFrames:(NSString *)name {
    if (_frames) XRSDebugLog(@"[banner] frames %@ mode=%d fps=%.0f worst=%.1fms cost=%.2fms n=%d lowPower=%d", name, XRSDebugFrameRateMode, _frames / _frameTime, _worst * 1000, _cost * 1000, _frames, NSProcessInfo.processInfo.lowPowerModeEnabled);
    _frames = 0;
    _frameTime = _worst = _cost = 0;
}
#endif

- (void)dealloc { [_link invalidate]; }

- (void)moveTo:(CGPoint)point {
    if (_state != XRSCardDragging) return;
    _finger = point;
    XRSDropSide side = XRSDropSideForPoint(point, _start, _side, _bounds);
    if (side == _side) return;
    _side = side;
    [_feedback selectionChanged];       // 画面上没有别的提示，用轻震表示可以松手了
}

- (XRSDropSide)sideOnRelease {
    // 松手前停住的话，下一帧才会把速度降下来，差别很小
    _side = XRSDropSideForRelease(_finger, _velocity, _start, _side, _bounds);
    XRSDebugLog(@"[banner] release from=%@ at=%@ v=%.0f,%.0f side=%ld", NSStringFromCGPoint(_start), NSStringFromCGPoint(_finger), _velocity.x, _velocity.y, (long)_side);
    return _side;
}

// 拖动时位置直接跟手指，只有大小变化稍作平滑。松手后从当时的位置、大小和速度接着走，不停顿也不换动画
- (void)step:(CADisplayLink *)link {
    CGFloat dt = MIN(1.0 / 30, link.targetTimestamp - link.timestamp);
    BOOL dragging = _state == XRSCardDragging, growing = _state == XRSCardGrowing;
    _lift = XRSApproach(_lift, dragging ? 1 : 0, 14, dt);
    _pop = XRSApproach(_pop, !dragging ? 1 : _side == XRSDropNone ? kLifted : kReady, 14, dt);
    if (dragging) {
        _collapse = XRSApproach(_collapse, XRSCollapseForDrag(_finger, _start), 26, dt);
        // 横幅很宽，收起时手指按住的点逐渐移到卡片中间
        CGFloat keep = 1 - [self narrowing];
        _center = CGPointMake(_finger.x - _grab.x * keep, _finger.y - _grab.y * keep);
        _velocity.x = XRSApproach(_velocity.x, (_finger.x - _lastFinger.x) / dt, 30, dt);
        _velocity.y = XRSApproach(_velocity.y, (_finger.y - _lastFinger.y) / dt, 30, dt);
        _lastFinger = _finger;
        [self layout];
        return;
    }
    CGPoint goal = growing ? CGPointMake(CGRectGetMidX(_target), CGRectGetMidY(_target)) : CGPointMake(CGRectGetMidX(_banner), CGRectGetMidY(_banner));
    XRSSpring(&_center.x, &_velocity.x, goal.x, dt);
    XRSSpring(&_center.y, &_velocity.y, goal.y, dt);
    XRSSpring(&_collapse, &_collapseSpeed, growing ? 1 : 0, dt);
    XRSSpring(&_grow, &_growSpeed, growing ? 1 : 0, dt);
    CGFloat left = growing ? 1 - _grow : _collapse;
    BOOL there = left < 0.004 && fabs(_pop - 1) < 0.004 && hypot(goal.x - _center.x, goal.y - _center.y) < 0.5;
    if (there) {
        _center = goal;
        _collapse = _grow = growing ? 1 : 0;
        _lift = 0;
        _pop = 1;
    }
    [self layout];
    if (there) [self arrive:growing];
}

// 先收窄再长高。两个方向同时变的话，中途会是一大块，挡住画面
- (CGFloat)narrowing { return XRSSmooth(_collapse * 1.25); }

// 松手时把手指的速度交给弹簧。限制上限，避免甩得太快时冲出屏幕
- (void)letGo {
    CGFloat speed = hypot(_velocity.x, _velocity.y);
    if (speed <= kMaxFling) return;
    _velocity.x *= kMaxFling / speed;
    _velocity.y *= kMaxFling / speed;
}

- (void)layout {
    CGFloat c = [self narrowing], tall = XRSSmooth((_collapse - 0.2) / 0.8), pop = _pop;
    CGFloat w = XRSMix(XRSMix(_banner.size.width, kCard.width, c), _target.size.width, _grow) * pop;
    CGFloat h = XRSMix(XRSMix(_banner.size.height, kCard.height, tall), _target.size.height, _grow) * pop;
    CGFloat corner = MIN(XRSMix(XRSMix(kBannerCorner, kCardCorner, c), kWindowCorner, _grow), h / 2);
    CGRect f = CGRectMake(0, 0, w, h);
    _shadow.bounds = f;
    _shadow.center = _center;
    _shadow.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:f cornerRadius:corner].CGPath;
    _shadow.layer.shadowOffset = CGSizeMake(0, 2 + 6 * _lift);
    _body.frame = f;
    _body.layer.cornerRadius = corner;
    // 横幅的内容不跟着变形，贴住左边，在图标离开原位之前淡掉
    CGFloat content = 1 - XRSClampScale(_collapse * 3.4, 0, 1);
    _shot.alpha = content;
    _shot.transform = CGAffineTransformMakeScale(pop, pop);     // 和卡片一起放大缩小，换上的那一刻才对得齐
    _shot.center = CGPointMake(_shot.bounds.size.width * pop / 2, h / 2);
    CGFloat side = XRSMix(kBannerIcon, kXRSCardIcon, c) * pop;
    _icon.bounds = CGRectMake(0, 0, side, side);
    _icon.center = CGPointMake(XRSMix((kBannerIconInset + kBannerIcon / 2) * pop, w / 2, c), h / 2);
    _icon.alpha = 1 - content;
    _cover.frame = f;
    _cover.alpha = _grow;
}

- (void)arrive:(BOOL)grown {
    __strong XRSDragCard *strongSelf = self;    // remove 会放掉 _alive
    (void)strongSelf;
#if XRS_DEBUG
    [self logFrames:grown ? @"grow" : @"return"];
#endif
    _state = XRSCardDone;
    [_link invalidate];
    _link = nil;
    void (^done)(void) = _done;
    _done = nil;
    if (done) done();
    if (!grown) {
        [self remove];
        return;
    }
    _grown = YES;
    [self uncoverIfPossible];
}

- (void)growInto:(CGRect)window then:(void (^)(void))grown {
    _target = window;
#if XRS_DEBUG
    [self logFrames:@"drag"];
#endif
    _done = [grown copy];
    _alive = self;
    _state = XRSCardGrowing;
    [self letGo];
}

- (void)windowReady {
    _ready = YES;
    [self uncoverIfPossible];
}

- (void)uncoverIfPossible {
    if (!_grown || !_ready) return;
    [self fadeAway];
}

- (void)returnThen:(void (^)(void))done {
#if XRS_DEBUG
    [self logFrames:@"drag"];
#endif
    _done = [done copy];
    _alive = self;
    _state = XRSCardReturning;
    [self letGo];
}

- (void)fadeAway {
    _state = XRSCardDone;
    _done = nil;
    [_link invalidate];
    _link = nil;
    [UIView animateWithDuration:0.2 animations:^{ self->_shadow.alpha = 0; } completion:^(BOOL finished) { [self remove]; }];
}

- (void)remove {
    _window.hidden = YES;
    _window.windowScene = nil;
    _alive = nil;
}
@end
