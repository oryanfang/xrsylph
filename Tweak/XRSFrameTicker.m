#import "XRSFrameTicker.h"
#import "XRSDebug.h"
#import "XRSPrefs.h"

@interface CADisplayLink (XRSPrivate)
- (void)setHighFrameRateReason:(uint32_t)reason;
@end

void XRSRequestFrameRate(CADisplayLink *link) {
    NSInteger rate = XRSPrefs.shared.frameRate ?: UIScreen.mainScreen.maximumFramesPerSecond;
    if (rate < 120) {
        link.preferredFrameRateRange = CAFrameRateRangeMake(60, 60, 60);
        return;
    }
    link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    // 没有在 Info.plist 里声明高刷新率的进程，要附上理由才会给到 120
    if ([link respondsToSelector:@selector(setHighFrameRateReason:)]) [link setHighFrameRateReason:1];
}

@implementation XRSFrameTicker {
    CADisplayLink *_link;       // 会强引用自己，所以必须 stop
    void (^_step)(CFTimeInterval);
#if XRS_DEBUG
    NSString *_name;
    CFTimeInterval _last, _time, _worst, _worstAt;
    int _frames;
#endif
}

+ (instancetype)startWithName:(NSString *)name step:(void (^)(CFTimeInterval))step {
    XRSFrameTicker *t = [self new];
    t->_step = [step copy];
#if XRS_DEBUG
    t->_name = [name copy];
#endif
    t->_link = [CADisplayLink displayLinkWithTarget:t selector:@selector(tick:)];
    XRSRequestFrameRate(t->_link);
    [t->_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    return t;
}

+ (void)keepHighFor:(NSTimeInterval)seconds name:(NSString *)name {
    XRSFrameTicker *t = [self startWithName:name step:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [t stop]; });
}

- (void)tick:(CADisplayLink *)link {
#if XRS_DEBUG
    if (_last > 0) {
        CFTimeInterval gap = link.timestamp - _last;
        _frames++;
        _time += gap;
        if (gap > _worst) {
            _worst = gap;
            _worstAt = _time - gap;
        }
    }
    _last = link.timestamp;
#endif
    if (_step) _step(MIN(1.0 / 30, link.targetTimestamp - link.timestamp));
}

- (void)stop {
    if (!_link) return;
#if XRS_DEBUG
    if (_frames) XRSDebugLog(@"[window] frames %@ fps=%.0f worst=%.1fms at=%.0fms n=%d", _name, _frames / _time, _worst * 1000, _worstAt * 1000, _frames);
#endif
    [_link invalidate];
    _link = nil;
    _step = nil;
}
@end
