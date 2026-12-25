#import "XRSGrabRecognizer.h"
#import "XRSDebug.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

@interface _UISystemGestureManager : NSObject
+ (instancetype)sharedInstance;
- (void)addGestureRecognizer:(UIGestureRecognizer *)recognizer toDisplayWithIdentity:(id)identity;
- (void)removeGestureRecognizer:(UIGestureRecognizer *)recognizer fromDisplayWithIdentity:(id)identity;
@end
@interface UIScreen (XRSPrivate)
- (id)displayIdentity;
@end

static const NSTimeInterval kHold = 0.2, kGrowHold = 0.25;      // 后一个要比一次点击长，双击才不会先开始放大
static const CGFloat kStill = 8;            // 按住期间手指允许的抖动，超过就是在滑内容
static const CGFloat kStart = 5;            // 拖开这么远才算拖动，否则长按时手一抖就会打断 App
static const NSTimeInterval kTapLength = 0.22, kTapGap = 0.28;
static const CGFloat kTapDistance = 24;
static const NSTimeInterval kStopped = 0.09;        // 松手前停过这么久，就不算甩

@implementation XRSGrabRecognizer {
    UITouch *_touch;
    BOOL _isHeld;
    CGPoint _lastTap;
    NSTimeInterval _startTime, _lastTime, _movedAt;     // _lastTime 为 0 表示前面没有点过
    NSUInteger _count;          // 每次触摸加一，让上一次的计时失效
}

- (BOOL)attach {
    Class manager = NSClassFromString(@"_UISystemGestureManager");
    if (![manager respondsToSelector:@selector(sharedInstance)] || ![UIScreen.mainScreen respondsToSelector:@selector(displayIdentity)]
        || ![manager instancesRespondToSelector:@selector(addGestureRecognizer:toDisplayWithIdentity:)]
        || ![manager instancesRespondToSelector:@selector(removeGestureRecognizer:fromDisplayWithIdentity:)]) return NO;
    [[manager sharedInstance] addGestureRecognizer:self toDisplayWithIdentity:UIScreen.mainScreen.displayIdentity];
    return self.view != nil;
}

- (void)detach {
    _count++;
    self.zone = nil;
    self.acceptsDoubleTap = nil;
    self.doubleTapped = nil;
    self.held = nil;
    if (self.view) [[NSClassFromString(@"_UISystemGestureManager") sharedInstance] removeGestureRecognizer:self fromDisplayWithIdentity:UIScreen.mainScreen.displayIdentity];
}

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }

- (CGPoint)pointOf:(UITouch *)touch {
    UIWindow *window = touch.window ?: self.view.window;
    return [window convertPoint:[touch locationInView:window] toCoordinateSpace:UIScreen.mainScreen.coordinateSpace];
}

- (void)setIsHeld:(BOOL)held {
    if (_isHeld == held) return;
    _isHeld = held;
    if (self.held) self.held(held);
}

- (BOOL)onEdge { return _startZone == XRSGrabLeftEdge || _startZone == XRSGrabRightEdge || _startZone == XRSGrabBottomEdge; }

- (void)giveUp {
    [self setIsHeld:NO];
    self.state = UIGestureRecognizerStateFailed;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.state != UIGestureRecognizerStatePossible) {       // 已经在拖，多出来的手指不管
        for (UITouch *t in touches) [self ignoreTouch:t forEvent:event];
        return;
    }
    if (_touch || touches.count > 1) {
        [self giveUp];          // 两指操作归 App
        return;
    }
    UITouch *touch = touches.anyObject;
    CGPoint p = [self pointOf:touch];
    _startZone = self.zone ? self.zone(p) : XRSGrabNone;
    if (_startZone == XRSGrabNone) {
        [self giveUp];
        return;
    }
    _touch = touch;
    _start = _point = p;
    _startTime = _movedAt = touch.timestamp;
    _velocityX = 0;
    _kind = XRSGrabMove;
    if ([self onEdge] && self.startsOutside) return;        // 外侧停着不动时仍归主 App
    BOOL grows = _startZone == XRSGrabDirect;
    if (grows && !self.growsOnHold) return;
    NSUInteger count = ++_count;
    __weak XRSGrabRecognizer *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((grows ? kGrowHold : kHold) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XRSGrabRecognizer *g = weakSelf;
        if (!g || count != g->_count || !g->_touch || g.state != UIGestureRecognizerStatePossible) return;
        g->_start = g->_point;      // 从现在的位置起算，不把之前的抖动算进去
        if (grows) {
            g->_kind = XRSGrabGrow;
            g.state = UIGestureRecognizerStateBegan;
        } else [g setIsHeld:YES];
    });
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    CGPoint p = [self pointOf:_touch];
    NSTimeInterval now = _touch.timestamp;
    if (now > _movedAt) _velocityX += ((p.x - _point.x) / (now - _movedAt) - _velocityX) * 0.4;
    _point = p;
    _movedAt = now;
    if (self.state != UIGestureRecognizerStatePossible) {
        if (_kind == XRSGrabGrow && hypot(p.x - _start.x, p.y - _start.y) > kStill) _kind = XRSGrabMove;
        self.state = UIGestureRecognizerStateChanged;
        return;
    }
    CGFloat dx = p.x - _start.x, dy = p.y - _start.y, moved = hypot(dx, dy);
    if ([self onEdge]) {
        if (moved <= kStart) return;
        CGFloat out = _startZone == XRSGrabBottomEdge ? dy : _startZone == XRSGrabLeftEdge ? -dx : dx;
        CGFloat across = _startZone == XRSGrabBottomEdge ? fabs(dx) : fabs(dy);
        BOOL pushes = self.startsOutside && _startZone != XRSGrabBottomEdge && fabs(dx) > fabs(dy);
        if (out > across * 0.8) _kind = XRSGrabPull;
        else if (!pushes && !_isHeld) {
            XRSDebugLog(@"[window] edge zone=%ld outside=%d left to app, moved %.0f,%.0f", (long)_startZone, self.startsOutside, dx, dy);
            [self giveUp];
            return;
        }
        _count++;
        self.state = UIGestureRecognizerStateBegan;
        return;
    }
    if (_startZone == XRSGrabHold && !_isHeld) {
        if (moved > kStill) [self giveUp];
    } else if (moved > kStart) {
        _count++;
        self.state = UIGestureRecognizerStateBegan;
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    NSTimeInterval now = _touch.timestamp;
    if (self.state != UIGestureRecognizerStatePossible) {
        if (now - _movedAt > kStopped) _velocityX = 0;
        self.state = UIGestureRecognizerStateEnded;
        return;
    }
    BOOL tap = now - _startTime < kTapLength && self.acceptsDoubleTap && self.acceptsDoubleTap(_start);
    BOOL second = tap && _lastTime > 0 && _startTime - _lastTime < kTapGap && hypot(_start.x - _lastTap.x, _start.y - _lastTap.y) < kTapDistance;
    _lastTap = _start;
    _lastTime = tap && !second ? now : 0;
    [self giveUp];
    void (^handler)(void) = self.doubleTapped;
    if (second && handler) dispatch_async(dispatch_get_main_queue(), handler);      // 等这次触摸派发完，再拆小窗
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    if (self.state == UIGestureRecognizerStatePossible) [self giveUp];
    else self.state = UIGestureRecognizerStateCancelled;
}

- (void)reset {
    [super reset];
    _touch = nil;
    _isHeld = NO;
    _count++;
}
@end
