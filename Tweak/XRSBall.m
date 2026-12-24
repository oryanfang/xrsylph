#import "XRSBall.h"

@interface UIImage (XRSPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end

static const CGFloat kSize = 60;

@implementation XRSBall {
    UIWindow *_window;
    UIView *_ball;
    UIVisualEffectView *_left, *_right;
    CGPoint _origin;
    XRSBounds _bounds;
    UISelectionFeedbackGenerator *_feedback;
}

- (instancetype)initWithBundleID:(NSString *)bundleID windowScene:(UIWindowScene *)scene bounds:(XRSBounds)bounds from:(CGPoint)point {
    if (!(self = [super init])) return nil;
    _origin = point;
    _bounds = bounds;
    _window = [[UIWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = 1101;             // 在横幅和 xrhea 的提示条（1100）之上
    _window.userInteractionEnabled = NO;    // 触摸仍由横幅上的手势接收
    _window.rootViewController = [UIViewController new];
    UIView *root = _window.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;
    _left = [self addZone:XRSDropLeft to:root];
    _right = [self addZone:XRSDropRight to:root];

    _ball = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kSize, kSize)];
    _ball.center = point;
    _ball.layer.shadowOpacity = 0.3;
    _ball.layer.shadowRadius = 10;
    _ball.layer.shadowOffset = CGSizeMake(0, 4);
    _ball.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_ball.bounds].CGPath;
    UIImage *icon = [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]
        ? [UIImage _applicationIconImageForBundleIdentifier:bundleID format:2 scale:UIScreen.mainScreen.scale] : nil;
    UIImageView *image = [[UIImageView alloc] initWithImage:icon];
    image.frame = _ball.bounds;
    image.backgroundColor = UIColor.secondarySystemBackgroundColor;
    image.contentMode = UIViewContentModeScaleAspectFill;
    image.layer.cornerRadius = kSize / 2;
    image.clipsToBounds = YES;
    [_ball addSubview:image];
    [root addSubview:_ball];
    _window.hidden = NO;

    _ball.transform = CGAffineTransformMakeScale(2.2, 0.6);     // 从横幅的扁长形缩成球
    _ball.alpha = 0;
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_ball.transform = CGAffineTransformIdentity;
        self->_ball.alpha = 1;
        self->_left.alpha = self->_right.alpha = 0.55;
    } completion:nil];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    _feedback = [UISelectionFeedbackGenerator new];
    [_feedback prepare];
    return self;
}

- (UIVisualEffectView *)addZone:(XRSDropSide)side to:(UIView *)root {
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    v.frame = XRSDropZoneFrame(side, _bounds);
    v.layer.cornerRadius = 24;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
    v.alpha = 0;
    [root addSubview:v];
    return v;
}

- (void)moveTo:(CGPoint)point {
    _ball.center = point;
    XRSDropSide side = XRSDropSideForPoint(point, _bounds);
    if (side == _side) return;
    _side = side;
    [_feedback selectionChanged];
    [UIView animateWithDuration:0.18 animations:^{
        self->_left.alpha = side == XRSDropLeft ? 1 : 0.55;
        self->_right.alpha = side == XRSDropRight ? 1 : 0.55;
        self->_ball.transform = side == XRSDropNone ? CGAffineTransformIdentity : CGAffineTransformMakeScale(1.15, 1.15);
    }];
}

- (void)finishDropped {
    [self endWith:^{
        self->_ball.transform = CGAffineTransformMakeScale(2.5, 2.5);
        self->_ball.alpha = 0;
    }];
}

- (void)finishCancelled {
    [self endWith:^{
        self->_ball.center = self->_origin;
        self->_ball.transform = CGAffineTransformMakeScale(0.4, 0.4);
        self->_ball.alpha = 0;
    }];
}

- (void)endWith:(void (^)(void))changes {
    [UIView animateWithDuration:0.25 animations:^{
        self->_left.alpha = self->_right.alpha = 0;
        changes();
    } completion:^(BOOL finished) {
        self->_window.hidden = YES;
        self->_window.windowScene = nil;
    }];
}
@end
