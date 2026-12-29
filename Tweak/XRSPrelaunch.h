#pragma once
#import <Foundation/Foundation.h>

// 来消息时提前在后台启动消息 App，小窗打开时不用等。只在主线程调用。
@interface XRSPrelaunch : NSObject
// 已经在运行的 App 不碰，也不会在之后结束它
+ (void)startBundleID:(NSString *)bundleID;
// 用户已经在用这个 App（拖出小窗、展开通知快捷回复），之后不再由插件结束
+ (void)keepBundleID:(NSString *)bundleID;
// 横幅消失：结束由插件启动、又没被用上的 App
+ (void)finishBundleID:(NSString *)bundleID;
// 用户划走了小窗：过一会儿结束这个 App。小窗里的 App 不进多任务，用户没办法自己划掉。
// 多任务里有卡片的、正在通话、播放或画中画的、又打开了的不结束
+ (void)windowClosedForBundleID:(NSString *)bundleID;
@end
