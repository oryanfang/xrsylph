#pragma once
#import <UIKit/UIKit.h>

// 悬浮小窗。同一时间只有一个。只在主线程调用。
@interface XRSWindowController : NSObject
@property (class, nonatomic, readonly) XRSWindowController *shared;
@property (nonatomic, readonly) NSString *bundleID;     // 没有打开时为 nil
@property (nonatomic, readonly) BOOL goingFull;          // 用户正把小窗放大成全屏

- (void)openBundleID:(NSString *)bundleID;
// 设置里的大小变了，正开着的小窗跟着变
- (void)reloadScale;
// 这个 App 的小窗打开时有多大
- (CGSize)openSizeForBundleID:(NSString *)bundleID;
// 从横幅拖出来：开在 frame。response 是「点了这条通知」，随画面一起交给 App，由它自己进入那条消息。
// 小窗先不显示，等 reveal；ready 在小窗搭好或打不开时调用一次
- (void)openBundleID:(NSString *)bundleID frame:(CGRect)frame response:(id)response ready:(void (^)(void))ready;
- (void)reveal;
// 现在不能打开的原因，nil 表示可以
- (NSString *)blockReasonFor:(NSString *)bundleID;
- (UIWindowScene *)windowScene;
// 关闭小窗，App 回到后台
- (void)close;
// 同上，带收走的动画，用户自己关闭时用
- (void)closeSliding;
// 系统要全屏打开小窗里的 App：只交还画面，前后台状态留给系统改，避免两边同时改
// quiet 表示系统这次不放自己的打开动画
- (void)handOffToSystemQuietly:(BOOL)quiet;
- (BOOL)hostsScene:(id)scene;
// 横幅、控制中心、通知中心盖在这个位置上时返回盖住的视图。gestureWindow 是系统手势所在的窗口，它总在最上面，不算
- (UIView *)viewCoveringPoint:(CGPoint)point except:(UIWindow *)gestureWindow;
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
- (void)debugZones;
- (void)debugGrab:(NSString *)kind amount:(CGFloat)amount;
- (void)debugKeepHeight:(BOOL)keep;
- (void)debugLift:(CGFloat)lift shift:(CGFloat)shift;     // NAN 表示不改
- (void)debugPush;
- (void)debugKeyboardStyle:(NSString *)name;
#endif
@end
