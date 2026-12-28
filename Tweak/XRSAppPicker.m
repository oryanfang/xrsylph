#import "XRSAppPicker.h"
#import "XRSDebug.h"
#import "XRSDragCard.h"
#import "XRSFrameTicker.h"
#import "XRSGeometry.h"

@interface NSObject (XRSFilter)
+ (id)filterWithType:(NSString *)type;      // CAFilter
@end

// 应用多、整排放不下时，下面这些一起按比例缩小，见 XRSPickFit
static const CGFloat kPanelCorner = 41.0 / 64;  // 底板圆角和图标大小的比例，同系统 Dock
static const CGFloat kIconCorner = 0.225;        // 图标和整排的大小见 XRSPickLook
static const CGFloat kTimeTop = 56;             // 时间那边底板的顶边，在状态栏下面一点
static const CGFloat kTimeFit = 0.75;           // 时间那边比底部小
static const CGFloat kTimeCancel = 44, kTimeCancelMin = 70;       // 时间那边移出底板这么远算取消；至少要移这么远，不会一动就取消
static const CGFloat kSingleIcon = 68, kSinglePanel = 96, kSingleStep = 48;
static const CGFloat kBeyond = 12, kReturn = 18;        // 横排：越过整排再移开这么远算取消，往回一点就恢复
static const CGFloat kEdge = 10.5, kTimeX = 75, kTimeY = 32;     // 从哪里展开：系统横条的位置，或时间的位置
static const CGFloat kSeedWidth = 153, kSeedHeight = 5;     // 刚出现时的一条，底边那条最宽和系统横条一样；应用少、底板窄时更短，不然看不出拉开
static const CGFloat kSpotlightRise = 64;
static const CGFloat kVanish = 20, kSlide = 26, kFollow = 130;   // 弹簧快慢
static const CGFloat kBlur = 16;

// 临界阻尼的弹簧：中途改目标也连贯，不来回晃
typedef struct { CGFloat value, speed, target; } XRSSpring;
static void XRSSpringStep(XRSSpring *s, CGFloat stiffness, CFTimeInterval dt) {
    CGFloat e = s->value - s->target, c = s->speed + stiffness * e, k = exp(-stiffness * dt);
    s->value = s->target + (e + c * dt) * k;
    s->speed = (s->speed - stiffness * c * dt) * k;
}

static void XRSSetBlur(UIView *view, CGFloat radius) {
    if (radius < 0.1) {
        if (view.layer.filters) view.layer.filters = nil;      // 清晰时不留滤镜，省一次离屏绘制
        return;
    }
    if (!view.layer.filters) {
        Class filterClass = NSClassFromString(@"CAFilter");
        id filter = [filterClass respondsToSelector:@selector(filterWithType:)] ? [filterClass filterWithType:@"gaussianBlur"] : nil;
        if (!filter) return;
        [filter setValue:@"gaussianBlur" forKey:@"name"];
        view.layer.filters = @[filter];
    }
    [view.layer setValue:@(radius) forKeyPath:@"filters.gaussianBlur.inputRadius"];
}

@implementation XRSAppPicker {
    UIWindow *_window;
    XRSPickStyle _style;
    UIView *_shade;                     // 聚光：盖住画面的一层暗色
    UIView *_panel, *_panelShadow;      // 底板和它的影子
    UIView *_content, *_mark;           // 图标单独一层：出现时要整层模糊，底板不能跟着糊
    NSArray<NSString *> *_apps;         // 从左到右，或从上到下
    NSArray<UIView *> *_icons;
    NSInteger _home, _index;            // _home 是手指按下时所在的那一格；_index 是选中的格，-1 表示取消
    CGPoint _start;
    BOOL _time, _vertical;              // 在时间那边；竖着一列，往下滑着选
    CGFloat _first;                     // 时间那边第一格在屏幕上的位置，横排是 x，竖排是 y
    CGSize _size;                       // 展开后底板的大小
    CGFloat _corner, _fit;              // _fit 是整排缩小的比例
    CGFloat _step;                      // 手指移动多远换一格
    CGFloat _cancel;                    // 往图标那边移开多远算取消
    CGPoint _seed, _rest;               // 展开前后的中心
    XRSSpring _shown, _focus;           // 出现的程度；选中的位置，单位是格
    XRSFrameTicker *_ticker;
    UISelectionFeedbackGenerator *_feedback;
}

- (instancetype)initWithApps:(NSArray<NSString *> *)apps from:(CGPoint)point place:(XRSPickPlace)place style:(XRSPickStyle)style dark:(BOOL)dark windowScene:(UIWindowScene *)scene {
    if (!(self = [super init])) return nil;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    BOOL vertical = place == XRSPickTimeColumn, time = place != XRSPickBottom;
    NSInteger count;
    if (time) {
        // 图标就在手指下面，手指在哪个上就选哪个
        CGFloat edge = (XRSPickLook.pad + XRSPickLook.icon / 2) * kTimeFit;
        _step = (XRSPickLook.icon + XRSPickLook.gap) * kTimeFit;
        _first = vertical ? kTimeTop + edge : kXRSPickEdge + edge;
        count = MIN((NSInteger)apps.count, kXRSPickMax);
        if (!vertical) count = MIN(count, 1 + (NSInteger)floor((screen.width - kXRSPickEdge - edge - _first) / _step));
        _home = _index = 0;
        _apps = [apps subarrayWithRange:NSMakeRange(0, count)];
    } else {
        count = XRSPickCount(apps.count, point.x, screen.width);
        _step = XRSPickStep(count, point.x, screen.width);
        _home = _index = XRSPickHome(count, point.x, screen.width, _step);
        _apps = XRSPickOrder([apps subarrayWithRange:NSMakeRange(0, count)], _home);
    }
    _start = point;
    _time = time;
    _vertical = vertical;
    _style = style;
    _shown = (XRSSpring){0, 0, 1};
    _focus = (XRSSpring){_home, 0, _home};

    _window = [[UIWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = UIWindowLevelNormal + 60;     // 在小窗之上
    _window.userInteractionEnabled = NO;
    _window.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;    // 下面的系统颜色跟着它变
    _window.rootViewController = [UIViewController new];
    UIView *root = _window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;

    BOOL single = style == XRSPickSingle;
    _fit = single ? 1 : time ? kTimeFit : XRSPickFit(count, screen.width);
    CGSize size = single ? CGSizeMake(kSinglePanel, kSinglePanel) : CGSizeMake(XRSPickWidth(count) * _fit, (XRSPickWidth(1) + XRSPickLook.tall * 2) * _fit);
    if (vertical) size = CGSizeMake(size.height, size.width);
    // 底部的在正中；时间那边横竖都贴着左边
    CGFloat centerX = screen.width / 2;
    if (vertical) centerX = kXRSPickEdge + size.width / 2;
    else if (time) centerX = _first + size.width / 2 - (XRSPickLook.pad + XRSPickLook.icon / 2) * kTimeFit;
    _size = size;
    _rest = CGPointMake(centerX, time ? kTimeTop + size.height / 2 : screen.height - XRSPickLook.away);
    if (vertical) _cancel = MAX(kTimeCancelMin, _rest.x + size.width / 2 + kTimeCancel - point.x);
    else if (time) _cancel = MAX(kTimeCancelMin, _rest.y + size.height / 2 + kTimeCancel - point.y);
    else _cancel = fabs(_rest.y - point.y) + size.height / 2 + kBeyond;
    if (style == XRSPickSpotlight) _seed = CGPointMake(centerX, _rest.y + (time ? -kSpotlightRise : kSpotlightRise));
    else _seed = time ? CGPointMake(vertical ? kTimeX : _first, kTimeY) : CGPointMake(screen.width / 2, screen.height - kEdge);
    if (style == XRSPickSpotlight) {
        _shade = [[UIView alloc] initWithFrame:root.bounds];
        _shade.backgroundColor = UIColor.blackColor;
        [root addSubview:_shade];
    } else {
        // 「单个」的圆角和里面的图标同心，整排的照系统 Dock
        _corner = single ? kSingleIcon * kIconCorner + (kSinglePanel - kSingleIcon) / 2 : XRSPickLook.icon * kPanelCorner * _fit;
        _panelShadow = [UIView new];
        _panelShadow.layer.shadowOpacity = 0.2;
        _panelShadow.layer.shadowRadius = 26;
        _panelShadow.layer.shadowOffset = CGSizeMake(0, 10);
        _panel = [UIView new];
        _panel.backgroundColor = UIColor.systemGray6Color;      // 用纯色：毛玻璃会混进后面画面的颜色，看着发脏
        XRSDebugLog(@"[hold] dark=%d panel=%@ mark=%@", dark, [UIColor.systemGray6Color resolvedColorWithTraitCollection:_window.traitCollection], [UIColor.systemGray4Color resolvedColorWithTraitCollection:_window.traitCollection]);
        _panel.layer.cornerCurve = kCACornerCurveContinuous;
        _panel.clipsToBounds = YES;
        [root addSubview:_panelShadow];
        [root addSubview:_panel];
    }
    _content = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    if (style == XRSPickPanel) {
        CGFloat mark = (XRSPickLook.icon + XRSPickLook.mark * 2) * _fit;
        _mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, mark, mark)];
        _mark.backgroundColor = UIColor.systemGray4Color;
        _mark.layer.cornerRadius = (XRSPickLook.icon * kIconCorner + XRSPickLook.mark) * _fit;
        _mark.layer.cornerCurve = kCACornerCurveContinuous;
        [_content addSubview:_mark];
    }
    CGFloat side = single ? kSingleIcon : XRSPickLook.icon * _fit;
    NSMutableArray *icons = [NSMutableArray array];
    for (NSString *bundleID in _apps) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:XRSAppIcon(bundleID)];
        icon.bounds = CGRectMake(0, 0, side, side);
        if (style == XRSPickSpotlight) {
            icon.layer.shadowOpacity = 0.25;
            icon.layer.shadowRadius = 14;
            icon.layer.shadowOffset = CGSizeMake(0, 6);
            icon.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:icon.bounds cornerRadius:side * kIconCorner].CGPath;
        }
        [_content addSubview:icon];
        [icons addObject:icon];
    }
    _icons = icons;
    [root addSubview:_content];
    [self layout];
    _window.hidden = NO;
    _feedback = [UISelectionFeedbackGenerator new];
    [_feedback prepare];
    __weak XRSAppPicker *weakSelf = self;
    _ticker = [XRSFrameTicker startWithName:@"picker" step:^(CFTimeInterval dt) { [weakSelf step:dt]; }];
    return self;
}

- (void)dealloc { [_ticker stop]; }

- (NSString *)chosen { return _index >= 0 ? _apps[_index] : nil; }
- (CGRect)chosenFrame { return _index >= 0 ? [_content convertRect:_icons[_index].frame toView:nil] : CGRectNull; }

- (void)moveTo:(CGPoint)point {
    // 时间那边手指在哪个图标上就选哪个；底部的离手指远，指不到，按手指移动了多少来算
    CGFloat moved = _time ? XRSPickPointed(_vertical ? point.y : point.x, _vertical ? _start.y : _start.x, _first, _step) : (point.x - _start.x) / _step;
    CGFloat away = _vertical ? point.x - _start.x : _time ? point.y - _start.y : _start.y - point.y;
    // 手指对应第几格，带小数
    CGFloat finger = XRSClampScale(_home + moved, 0, (CGFloat)_apps.count - 1);
    NSInteger index = away > (_index < 0 ? _cancel - kReturn : _cancel) ? -1 : XRSPickIndex(finger, _index);
    // 「单个」一次只显示一个，停在两格中间会两个都糊，所以只停整格；其余的跟着手指连续走
    if (index >= 0) _focus.target = _style == XRSPickSingle ? index : XRSPickMagnet(finger, _time ? 1 : XRSPickLook.magnet);
    if (index == _index) return;
    _index = index;
    _shown.target = index < 0 ? 0 : 1;
    if (index < 0) return;
    [_feedback selectionChanged];
}

- (void)step:(CFTimeInterval)dt {
    XRSSpringStep(&_shown, _shown.target > 0 ? XRSPickLook.speed : kVanish, dt);
    XRSSpringStep(&_focus, _style == XRSPickSingle ? kSlide : kFollow, dt);
    [self layout];
}

static CGFloat XRSMix(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }

- (void)layout {
    CGFloat p = XRSClampScale(_shown.value, 0, 1);
    CGFloat c = XRSClampScale(p * 1.6 - 0.6, 0, 1);     // 底板先展开一截，图标再在里面清晰起来
    CGPoint center = CGPointMake(XRSMix(_seed.x, _rest.x, p), XRSMix(_seed.y, _rest.y, p));
    CGSize size = CGSizeMake(XRSMix(_vertical ? _size.width * 0.6 : MIN(_time ? 60 : kSeedWidth, _size.width * 0.4), _size.width, p), XRSMix(kSeedHeight, _size.height, p));
    CGFloat first = (XRSPickLook.pad + XRSPickLook.icon / 2) * _fit, spacing = (XRSPickLook.icon + XRSPickLook.gap) * _fit;
    _shade.alpha = 0.38 * p;
    if (_panel) {
        CGRect frame = CGRectMake(center.x - size.width / 2, center.y - size.height / 2, size.width, size.height);
        CGFloat corner = MIN(size.height / 2, _corner);
        _panel.frame = _panelShadow.frame = frame;
        _panel.layer.cornerRadius = corner;
        _panelShadow.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:corner].CGPath;
        _panel.alpha = _panelShadow.alpha = MIN(1, p * 5);     // 起点没有横条，所以从透明里出来，很快就看得清
    }
    // 整排一起放大，图标边清晰边往两边让开
    _content.center = center;
    _content.transform = CGAffineTransformMakeScale(XRSMix(0.82, 1, c), XRSMix(0.82, 1, c));
    _content.alpha = c;
    XRSSetBlur(_content, (1 - c) * kBlur);
    CGFloat middle = (_vertical ? _size.width : _size.height) / 2, mark = first + _focus.value * spacing;
    _mark.center = _vertical ? CGPointMake(middle, mark) : CGPointMake(mark, middle);
    for (NSInteger i = 0; i < (NSInteger)_icons.count; i++) {
        UIView *icon = _icons[i];
        CGFloat near = MAX(0, 1 - fabs(i - _focus.value));      // 离选中的位置有多近
        CGFloat along = first + i * spacing, scale = 1, alpha = 1;
        if (_style == XRSPickSpotlight) {
            scale = 0.9 + 0.22 * near;
            alpha = 0.4 + 0.6 * near;
        } else if (_style == XRSPickSingle) {
            // 旧的往一边模糊着退开，新的从另一边清晰起来
            along = kSinglePanel / 2 + (i - _focus.value) * kSingleStep;
            scale = 0.66 + 0.34 * near;
            alpha = near * sqrt(near);
            XRSSetBlur(icon, alpha > 0 ? (1 - near) * 12 : 0);
        }
        icon.transform = CGAffineTransformMakeScale(scale, scale);
        icon.center = _vertical ? CGPointMake(middle, along) : CGPointMake(along, middle);
        icon.alpha = alpha;
    }
}

// 沿着展开的路收回去，收完才放掉窗口
- (void)finishOpening:(BOOL)opening {
    [_ticker stop];
    if (opening && _index >= 0) _icons[_index].hidden = YES;
    _shown.target = 0;
    // 外面这时已经不再持有选择条，由这个 block 留着它，收完断开
    __block XRSAppPicker *keep = self;
    _ticker = [XRSFrameTicker startWithName:@"picker close" step:^(CFTimeInterval dt) {
        XRSAppPicker *picker = keep;
        if (!picker) return;
        [picker step:dt];
        if (picker->_shown.value > 0.01) return;
        picker->_window.hidden = YES;
        picker->_window.windowScene = nil;
        dispatch_async(dispatch_get_main_queue(), ^{ keep = nil; });     // 不在自己的回调里释放
        [picker->_ticker stop];         // 会释放这个 block，之后不能再碰捕获的变量，所以放最后
    }];
}
@end
