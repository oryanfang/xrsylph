#import "XRSBootGuard.h"

// 偏好文件可能被改坏，类型不对的都当作没有
static NSMutableDictionary *XRSBootCopy(NSDictionary *old) {
    return [old isKindOfClass:NSDictionary.class] ? [old mutableCopy] : [NSMutableDictionary dictionary];
}

BOOL XRSBootStateIsDisabled(NSDictionary *state) {
    return [state isKindOfClass:NSDictionary.class] && [state[@"disabledAt"] isKindOfClass:NSNumber.class];
}

NSDictionary *XRSBootStateStarting(NSDictionary *old, NSTimeInterval now, BOOL *disabled) {
    NSMutableDictionary *d = XRSBootCopy(old);
    if (XRSBootStateIsDisabled(d)) {
        *disabled = YES;
        return d;
    }
    NSMutableArray *starts = [NSMutableArray array];
    NSArray *recorded = [d[@"starts"] isKindOfClass:NSArray.class] ? d[@"starts"] : @[];
    for (id t in recorded) {
        // 用绝对值：改过系统时间后，记录可能在「未来」
        if ([t isKindOfClass:NSNumber.class] && fabs(now - [t doubleValue]) <= kXRSBootWindow) [starts addObject:t];
    }
    [starts addObject:@(now)];
    *disabled = starts.count >= kXRSBootLimit;
    if (*disabled) {
        d[@"disabledAt"] = @(now);
        d[@"disabledWithWindow"] = @([d[@"windowOpen"] isKindOfClass:NSNumber.class] && [d[@"windowOpen"] boolValue]);
        [starts removeAllObjects];
    }
    d[@"starts"] = starts;
    d[@"windowOpen"] = @NO;
    return d;
}

NSDictionary *XRSBootStateStable(NSDictionary *old) {
    NSMutableDictionary *d = XRSBootCopy(old);
    d[@"starts"] = @[];
    return d;
}

NSDictionary *XRSBootStateSettingWindowOpen(NSDictionary *old, BOOL open) {
    NSMutableDictionary *d = XRSBootCopy(old);
    d[@"windowOpen"] = @(open);
    return d;
}
