#import "XRSAppPicker.h"
#import "XRSDragCard.h"
#import "XRSFrameTicker.h"
#import "XRSGeometry.h"

static const CGFloat kIcon = 46, kIconCorner = 0.225;
static const CGFloat kEdge = 54;
static const CGFloat kPad = 12;                 // 玻璃比图标宽出来的部分
static const CGFloat kAway = 92, kAwayBelow = 84;       // 图标离手指这么远，不被拇指挡住
static const CGFloat kCancel = 150;             // 手指往图标那边移开这么远就是取消
static const CGFloat kStagger = 0.03, kAppear = 24;     // 从手指处往两边依次出现
static const CGFloat kFollow = 32;              // 放大的位置追手指的快慢

#if XRS_DEBUG
int XRSDebugPickerStyle = 1;
#define XRS_GLASS (XRSDebugPickerStyle == 1)
#else
#define XRS_GLASS YES
#endif

@implementation XRSAppPicker {
    UIWindow *_window;
    UIVisualEffectView *_glass;
    UIView *_glassShadow;
    NSArray<NSString *> *_apps;         // 从左到右
    NSArray<UIView *> *_icons;
    NSInteger _home, _index;            // _home 是手指按下时所在的那一格；_index 是选中的格，-1 表示取消
    CGPoint _start, _point;
    CGFloat _anchorX;                   // 手指所在那一格的位置，按在屏幕最边上时往里收，图标不出屏幕
    BOOL _below;
    CGFloat _focus, _dim;               // 当前放大的位置，和取消时变淡的程度
    CFTimeInterval _time;
    XRSFrameTicker *_ticker;
    UISelectionFeedbackGenerator *_feedback;
}

- (instancetype)initWithApps:(NSArray<NSString *> *)apps from:(CGPoint)point below:(BOOL)below windowScene:(UIWindowScene *)scene {
    if (!(self = [super init])) return nil;
    CGFloat width = UIScreen.mainScreen.bounds.size.width;
    NSInteger count = XRSPickCount(apps.count, point.x, width);
    _home = XRSPickHome(count, point.x, width);
    _apps = XRSPickOrder([apps subarrayWithRange:NSMakeRange(0, count)], _home);
    _start = _point = point;
    _anchorX = XRSClampScale(point.x, kEdge, width - kEdge);
    _below = below;
    _index = _home;
    _focus = _home;

    _window = [[UIWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = UIWindowLevelNormal + 60;     // 在小窗之上
    _window.userInteractionEnabled = NO;
    _window.rootViewController = [UIViewController new];
    UIView *root = _window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;
    if (XRS_GLASS) {
        _glassShadow = [UIView new];
        _glassShadow.layer.shadowOpacity = 0.18;
        _glassShadow.layer.shadowRadius = 18;
        _glassShadow.layer.shadowOffset = CGSizeMake(0, 6);
        _glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _glass.layer.cornerRadius = kIcon * kIconCorner + kPad;     // 和图标的圆角同心
        _glass.layer.cornerCurve = kCACornerCurveContinuous;
        _glass.clipsToBounds = YES;
        [root addSubview:_glassShadow];
        [root addSubview:_glass];
    }
    NSMutableArray *icons = [NSMutableArray array];
    for (NSString *bundleID in _apps) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:XRSAppIcon(bundleID)];
        icon.bounds = CGRectMake(0, 0, kIcon, kIcon);
        icon.layer.shadowOpacity = XRS_GLASS ? 0.12 : 0.3;
        icon.layer.shadowRadius = XRS_GLASS ? 4 : 9;
        icon.layer.shadowOffset = CGSizeMake(0, 3);
        icon.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:icon.bounds cornerRadius:kIcon * kIconCorner].CGPath;
        [root addSubview:icon];
        [icons addObject:icon];
    }
    _icons = icons;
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
- (CGRect)chosenFrame { return _index >= 0 ? _icons[_index].frame : CGRectNull; }

// 手指对应第几格，带小数
- (CGFloat)fingerFocus { return XRSClampScale(_home + (_point.x - _start.x) / kXRSPickSpacing, 0, (CGFloat)_apps.count - 1); }

- (void)moveTo:(CGPoint)point {
    _point = point;
    CGFloat away = _below ? point.y - _start.y : _start.y - point.y;
    NSInteger index = away > kCancel ? -1 : XRSPickIndex([self fingerFocus], _index);
    if (index == _index) return;
    _index = index;
    if (index >= 0) [_feedback selectionChanged];
}

- (void)step:(CFTimeInterval)dt {
    _time += dt;
    // 取消时停在原处变淡；选中时放大的位置跟着手指，松手前看到的就是会打开的
    if (_index >= 0) _focus += ([self fingerFocus] - _focus) * (1 - exp(-dt * kFollow));
    _dim += ((_index < 0 ? 1 : 0) - _dim) * (1 - exp(-dt * 20));
    [self layout];
}

- (void)layout {
    CGFloat side = _below ? 1 : -1, row = _start.y + (_below ? kAwayBelow : -kAway);
    CGFloat fingerX = _anchorX + (_focus - _home) * kXRSPickSpacing;
    CGFloat left = CGFLOAT_MAX, right = -CGFLOAT_MAX, shown = 0;
    for (NSInteger i = 0; i < (NSInteger)_icons.count; i++) {
        CGFloat t = MAX(0, _time - kStagger * labs(i - _home)) * kAppear;
        CGFloat p = 1 - (1 + t) * exp(-t);          // 临界阻尼的弹簧，不来回晃
        XRSPickItem item = XRSPickItemAt(i, _focus, fingerX);
        CGFloat scale = 1 + (item.scale - 1) * (1 - _dim);
        UIView *icon = _icons[i];
        CGFloat x = _anchorX + (item.x - _anchorX) * p;
        // 放大时贴着玻璃的一边不动，往外鼓
        CGFloat y = row + side * (scale - 1) * kIcon / 2 - side * 34 * (1 - p);
        CGFloat s = scale * (0.55 + 0.45 * p);
        icon.transform = CGAffineTransformMakeScale(s, s);
        icon.center = CGPointMake(x, y);
        icon.alpha = p * (1 - 0.6 * _dim);
        left = MIN(left, x - kIcon * scale / 2);
        right = MAX(right, x + kIcon * scale / 2);
        shown = MAX(shown, p);
    }
    if (!_glass) return;
    CGRect f = CGRectMake(left - kPad, row - kIcon / 2 - kPad - side * 34 * (1 - shown), right - left + kPad * 2, kIcon + kPad * 2);
    _glass.frame = _glassShadow.frame = f;
    _glass.alpha = shown * (1 - 0.5 * _dim);
    _glassShadow.alpha = _glass.alpha;
    _glassShadow.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, f.size} cornerRadius:_glass.layer.cornerRadius].CGPath;
}

- (void)finishOpening:(BOOL)opening {
    [_ticker stop];
    _ticker = nil;
    if (opening && _index >= 0) _icons[_index].hidden = YES;
    UIWindow *window = _window;
    CGFloat away = _below ? -14 : 14;
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self->_glass.alpha = self->_glassShadow.alpha = 0;
        for (UIView *icon in self->_icons) {
            icon.alpha = 0;
            icon.center = CGPointMake(icon.center.x, icon.center.y + away);
        }
    } completion:^(BOOL finished) {
        window.hidden = YES;
        window.windowScene = nil;
    }];
}
@end
