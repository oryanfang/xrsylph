#pragma once
#import <Foundation/Foundation.h>

// 按住屏幕底部中间（主屏幕横条的位置）或左上角的时间，出现一排允许的应用，已经选中上次用过的那个：
// 直接松手就打开，横着滑到别的再松手就打开别的。
// 一直挂在系统手势上，按得不够久或移动了就放弃，点按、上滑、下拉都照常。只在主线程调用
@interface XRSHoldOpen : NSObject
+ (void)start;
// 刚开过小窗
+ (void)noteBundleID:(NSString *)bundleID;
#if XRS_DEBUG
+ (void)debugHold:(NSTimeInterval)seconds;      // 按多久才算
#endif
@end
