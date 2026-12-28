#pragma once
#import <UIKit/UIKit.h>

// 按住后出现的一排应用图标，手指横着滑到哪个，哪个就鼓起来，像桌面的 Dock。
// 只负责显示和算出选中了谁，不处理触摸
@interface XRSAppPicker : NSObject
// 第一个应用就在手指的位置，其余排在两边；below 为 YES 时图标排在手指下面
- (instancetype)initWithApps:(NSArray<NSString *> *)apps from:(CGPoint)point below:(BOOL)below windowScene:(UIWindowScene *)scene;
- (void)moveTo:(CGPoint)point;
// 选中的包名；手指移开太远时为 nil，表示取消
@property (nonatomic, readonly) NSString *chosen;
// 选中的图标在屏幕上的位置，给小窗当作长出来的起点
@property (nonatomic, readonly) CGRect chosenFrame;
// 收走。opening 为 YES 时选中的那个立刻消失，由小窗的动画接着
- (void)finishOpening:(BOOL)opening;
@end

#if XRS_DEBUG
extern int XRSDebugPickerStyle;     // 对比用：0 只有图标，1 垫一层磨砂玻璃
#endif
