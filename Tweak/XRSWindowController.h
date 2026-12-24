#pragma once
#import <UIKit/UIKit.h>

// 悬浮小窗。同一时间只有一个。只在主线程调用。
@interface XRSWindowController : NSObject
@property (class, nonatomic, readonly) XRSWindowController *shared;
@property (nonatomic, readonly) NSString *bundleID;     // 没有打开时为 nil

- (void)openBundleID:(NSString *)bundleID;
// 设置里的大小变了，正开着的小窗跟着变
- (void)reloadScale;
// 从横幅拖出来：开在指定的一边，竖直方向对准松手的位置。response 是「点了这条通知」，随画面一起交给 App，由它自己进入那条消息
- (void)openBundleID:(NSString *)bundleID onLeft:(BOOL)left centerY:(CGFloat)centerY response:(id)response;
// 现在不能打开的原因，nil 表示可以
- (NSString *)blockReasonFor:(NSString *)bundleID;
- (UIWindowScene *)windowScene;
// 关闭小窗，App 回到后台
- (void)close;
// 系统要全屏打开小窗里的 App：只交还画面，前后台状态留给系统改，避免两边同时改
- (void)handOffToSystem;
- (BOOL)hostsScene:(id)scene;
// scene 是小窗的画面时，返回保持在前台的设置；其他画面原样返回
- (id)settingsForScene:(id)scene replacing:(id)settings;
#if XRS_DEBUG
- (void)logKeyboardState;
- (void)debugSawSettings:(id)settings context:(id)context scene:(id)scene;
- (void)debugReplay:(NSString *)kind bundleID:(NSString *)bundleID reasons:(NSUInteger)reasons;
- (void)goFullScreen;
- (void)debugCheck:(NSString *)bundleID;      // 记录这个 App 是不是正常的全屏状态
- (void)debugWindowLevel:(CGFloat)level;
- (void)debugFocusMainApp:(BOOL)mainApp;
- (void)debugKeepHeight:(BOOL)keep;
- (void)debugKeyboardStyle:(NSString *)name;
#endif
@end
