#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, XRSGrabZone) {
    XRSGrabNone,        // 不归小窗管
    XRSGrabDirect,      // 标题栏：一拖就走
    XRSGrabHold,        // 内容：按住一小会儿再拖，直接滑仍是滑 App 里的内容
    // 边线里外各一条，往外拉放大。其他方向：外侧横着推是移动小窗，内侧归 App
    XRSGrabLeftEdge,
    XRSGrabRightEdge,
    XRSGrabBottomEdge,
};
typedef NS_ENUM(NSInteger, XRSGrabKind) {
    XRSGrabMove,
    XRSGrabPull,        // 拉边
    XRSGrabGrow,        // 按住标题栏不动；中途拖走会变成 XRSGrabMove
};

// 拖动小窗。小窗里的触摸由系统直接送给 App，SpringBoard 的普通手势收不到，所以挂在系统手势的窗口上。
// 真的拖动了才识别，系统随后替 App 取消这次触摸；在那之前点击、滑动、长按都照常归 App
@interface XRSGrabRecognizer : UIGestureRecognizer
// 坐标都是屏幕坐标
@property (nonatomic, copy) XRSGrabZone (^zone)(CGPoint point);
@property (nonatomic, copy) BOOL (^acceptsDoubleTap)(CGPoint point);
@property (nonatomic, copy) void (^doubleTapped)(void);
@property (nonatomic) BOOL startsOutside;   // 按在小窗外侧，由 zone 回调设置
@property (nonatomic) BOOL growsOnHold;     // 按住标题栏不动时放大
@property (nonatomic, copy) void (^held)(BOOL held);        // 按够时间、可以拖了；没拖就松手时再传 NO
@property (nonatomic, readonly) XRSGrabKind kind;
@property (nonatomic, readonly) XRSGrabZone startZone;
@property (nonatomic, readonly) CGPoint point, start;
@property (nonatomic, readonly) CGFloat velocityX;
- (BOOL)attach;     // 接口不在时返回 NO
- (void)detach;
@end
