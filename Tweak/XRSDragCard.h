#pragma once
#import <UIKit/UIKit.h>
#import "XRSGeometry.h"

static const CGFloat kXRSCardIcon = 56;           // 卡片和小窗等待时图标一样大，换过去看不出来
// App 图标，取不到时返回 nil
UIImage *XRSAppIcon(NSString *bundleID);
static const CGFloat kXRSCardPressed = 0.97;     // 长按成立前横幅压下去的程度，卡片从这里接着浮起

// 从横幅拖出来的卡片：一开始和横幅一模一样，拖离顶部后收成带 App 图标的小卡片，靠边松手长成小窗。
// 只负责显示，不处理触摸
@interface XRSDragCard : NSObject
// banner 是横幅的视图，用它的截图做卡片的起点；为 nil 时用空白横幅
- (instancetype)initWithBundleID:(NSString *)bundleID windowScene:(UIWindowScene *)scene bounds:(XRSBounds)bounds banner:(UIView *)banner from:(CGPoint)point;
- (void)moveTo:(CGPoint)point;
// 松手时调用一次，算出落在哪一侧，结果也写进 side
- (XRSDropSide)sideOnRelease;
@property (nonatomic, readonly) XRSDropSide side;
@property (nonatomic, readonly) CGPoint finger;
// 长成小窗并盖住它的位置，长好后调用 grown。
// 小窗的画面可能马上就有，也可能要等 App 启动，所以卡片一直盖着，直到 windowReady
- (void)growInto:(CGRect)window then:(void (^)(void))grown;
- (void)windowReady;
// 没靠边就松手：变回横幅，到位后调用 done，由调用方换回真正的横幅
- (void)returnThen:(void (^)(void))done;
// 横幅已经不在了，原地淡掉
- (void)fadeAway;
@end
