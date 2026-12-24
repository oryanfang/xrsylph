#pragma once
#import <UIKit/UIKit.h>

// 按 120Hz 每帧回调一次。不专门申请的话，系统按省电的刷新率驱动，跟手的画面会一顿一顿的
@interface XRSFrameTicker : NSObject
+ (instancetype)startWithName:(NSString *)name step:(void (^)(CFTimeInterval dt))step;
// 自己不画东西，只让这段时间里的 UIView 动画也按 120Hz 播放
+ (void)keepHighFor:(NSTimeInterval)seconds name:(NSString *)name;
- (void)stop;
@end
