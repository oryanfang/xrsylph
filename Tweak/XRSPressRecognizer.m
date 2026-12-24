#import "XRSPressRecognizer.h"
#import "XRSDebug.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

static const double kXRSPressSeconds = 0.35;
static const CGFloat kXRSPressSlop = 10;        // 计时期间手指移动超过这么多就不算长按，留给下拉和上滑

@implementation XRSPressRecognizer {
    UITouch *_touch;
    CGPoint _start, _last;
    NSUInteger _press;      // 每次触摸加一，让上一次的计时失效
    BOOL _active;
    BOOL _down;             // 按下了，长按还没成立
}

- (instancetype)init { return [super initWithTarget:nil action:NULL]; }

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }

- (CGPoint)pointOf:(UITouch *)touch {
    UIWindow *window = touch.window ?: self.view.window;
    return window ? [window convertPoint:[touch locationInView:window] toCoordinateSpace:UIScreen.mainScreen.coordinateSpace] : _last;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_touch) {
        for (UITouch *t in touches) if (t != _touch) [self ignoreTouch:t forEvent:event];
        return;
    }
    _touch = touches.anyObject;
    _start = _last = [self pointOf:_touch];
    NSUInteger press = ++_press;
    XRSDebugLog(@"[press] touch down");
    [self setTouching];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSPressSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (press == self->_press && self->_touch && !self->_active) [self activate];
    });
}

- (void)setTouching {
    _down = YES;
    if (self.touching) self.touching(YES);
}
- (void)endTouching {
    if (!_down) return;
    _down = NO;
    if (self.touching) self.touching(NO);
}

- (void)activate {
    if (self.shouldBegin && !self.shouldBegin()) {
        [self endTouching];
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _active = YES;
    _down = NO;
    // 取消横幅上其他正在进行的手势，否则松手时会被当成点按，移动时横幅会跟着手指走
    for (UIView *v = _touch.view ?: self.view; v; v = v.superview) {
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            if (g == self || !g.enabled) continue;
            g.enabled = NO;
            g.enabled = YES;
        }
    }
    if (!_active) return;
    self.state = UIGestureRecognizerStateBegan;
    XRSDebugLog(@"[press] began state=%ld", (long)self.state);
    if (self.handler) self.handler(XRSPressBegan, _last);
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    _last = [self pointOf:_touch];
    if (_active) {
        self.state = UIGestureRecognizerStateChanged;
        if (self.handler) self.handler(XRSPressMoved, _last);
    } else if (hypot(_last.x - _start.x, _last.y - _start.y) > kXRSPressSlop) {
        XRSDebugLog(@"[press] moved too early");
        [self endTouching];
        self.state = UIGestureRecognizerStateFailed;
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    _last = [self pointOf:_touch];
    [self finish:XRSPressEnded state:UIGestureRecognizerStateEnded];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    XRSDebugLog(@"[press] touch cancelled active=%d", _active);
    [self finish:XRSPressCancelled state:UIGestureRecognizerStateCancelled];
}

- (void)finish:(XRSPressPhase)phase state:(UIGestureRecognizerState)state {
    BOOL active = _active;
    _active = NO;
    _touch = nil;
    _press++;
    [self endTouching];
    self.state = active ? state : UIGestureRecognizerStateFailed;
    if (active && self.handler) self.handler(phase, _last);
}

// 手势被系统重置（横幅移走、被停用）时不一定收到触摸结束，要在这里收尾
- (void)reset {
    [super reset];
    BOOL active = _active;
    _active = NO;
    _touch = nil;
    _press++;
    [self endTouching];
    if (active && self.handler) self.handler(XRSPressCancelled, _last);
}
@end
