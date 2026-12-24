#pragma once
#import <UIKit/UIKit.h>
#import "XRSGeometry.h"

// 拖动中的小球和两侧的放下区域。只负责显示，不处理触摸
@interface XRSBall : NSObject
- (instancetype)initWithBundleID:(NSString *)bundleID windowScene:(UIWindowScene *)scene bounds:(XRSBounds)bounds from:(CGPoint)point;
- (void)moveTo:(CGPoint)point;
@property (nonatomic, readonly) XRSDropSide side;
// 放进区域：小球放大淡出，接上小窗
- (void)finishDropped;
// 取消：小球回到横幅的位置
- (void)finishCancelled;
@end
