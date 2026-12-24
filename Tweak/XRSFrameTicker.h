#pragma once
#import <UIKit/UIKit.h>

// 按设置里的刷新率每帧回调一次。120Hz 要专门申请，否则系统按省电的刷新率驱动，跟手的画面会一顿一顿的
@interface XRSFrameTicker : NSObject
+ (instancetype)startWithName:(NSString *)name step:(void (^)(CFTimeInterval dt))step;
// 自己不画东西，只让这段时间里的 UIView 动画也按 120Hz 播放。设成 60Hz 时不申请
+ (void)keepHighFor:(NSTimeInterval)seconds name:(NSString *)name;
- (void)stop;
@end

// 按设置里的刷新率申请
void XRSRequestFrameRate(CADisplayLink *link);
