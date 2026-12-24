#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, XRSPressPhase) { XRSPressBegan, XRSPressMoved, XRSPressEnded, XRSPressCancelled };

// 横幅上的长按。系统横幅自带的手势会和普通的 UILongPressGestureRecognizer 互斥，把它压掉，
// 所以这里自己计时，不允许被其他手势阻止，并直接回调，不等系统的手势仲裁。
@interface XRSPressRecognizer : UIGestureRecognizer
// 返回 NO 时这次触摸不算，照常交给系统
@property (nonatomic, copy) BOOL (^shouldBegin)(void);
// 坐标是屏幕坐标
@property (nonatomic, copy) void (^handler)(XRSPressPhase phase, CGPoint point);
// 手指按下时 YES；没等到长按成立就结束时 NO。长按成立后不再调用
@property (nonatomic, copy) void (^touching)(BOOL down);
@end
