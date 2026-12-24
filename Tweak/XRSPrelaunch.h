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
@end
