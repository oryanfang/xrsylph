#pragma once
#import "XRSPrefs.h"
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, XRSPickPlace) { XRSPickBottom, XRSPickTimeColumn, XRSPickTimeRow };

// 按住后出现的应用图标：底部的横着一排，时间的竖着一列或小一号的一排，手指沿着它滑来换，两种样子见 XRSPickStyle。
// 从屏幕底边或时间那里展开，松手沿原路收回。开头是透明的，不借用横条：有人把它隐藏了。
// 只负责显示和算出选中了谁，不处理触摸
@interface XRSAppPicker : NSObject
// 按下时选中第一个应用。底部的其余排在它两边，时间的从它开始往下或往右排
- (instancetype)initWithApps:(NSArray<NSString *> *)apps from:(CGPoint)point place:(XRSPickPlace)place style:(XRSPickStyle)style theme:(UIUserInterfaceStyle)theme windowScene:(UIWindowScene *)scene;
- (void)moveTo:(CGPoint)point;
// 选中的包名；手指越过图标移开后为 nil，表示取消
@property (nonatomic, readonly) NSString *chosen;
// 选中的图标在屏幕上的位置，给小窗当作长出来的起点
@property (nonatomic, readonly) CGRect chosenFrame;
// 收走。opening 为 YES 时选中的那个立刻消失，由小窗的动画接着
- (void)finishOpening:(BOOL)opening;
@end
