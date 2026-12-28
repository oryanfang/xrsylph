// 用到的私有接口。类型编码见作者本地的调研记录（17.3.1 真机导出）。
#pragma once
#import <UIKit/UIKit.h>

@interface UIMutableApplicationSceneSettings : NSObject
@property (nonatomic, getter=isForeground) BOOL foreground;
@property (nonatomic) CGRect frame;
@property (nonatomic) UIInterfaceOrientation interfaceOrientation;
@property (nonatomic) NSUInteger deactivationReasons;
@property (nonatomic) UIEdgeInsets safeAreaInsetsPortrait;
@property (nonatomic) UIEdgeInsets peripheryInsets;
@property (nonatomic) BOOL statusBarDisabled;
@end

@interface UIMutableScenePresentationContext : NSObject
@property (nonatomic) NSUInteger appearanceStyle;
@property (nonatomic) NSUInteger presentedLayerTypes;     // 每一类占一位：1 << type
@end

@interface _UIScenePresenter : NSObject
@property (nonatomic, readonly) UIView *presentationView;
- (void)modifyPresentationContext:(void (^)(UIMutableScenePresentationContext *context))block;
- (void)activate;
- (void)deactivate;
- (void)invalidate;
@end

@interface UIScenePresentationManager : NSObject
- (_UIScenePresenter *)createPresenterWithIdentifier:(NSString *)identifier priority:(NSInteger)priority;
@end

@interface FBSceneLayer : NSObject
@property (nonatomic, readonly) NSInteger type;      // 1 普通画面，3 键盘，4 转发的键盘
@end

@interface FBSceneLayerManager : NSObject
- (id)layers;
- (void)addObserver:(id)observer;       // 层有增减时回调 sceneLayerManagerDidUpdateLayers:
- (void)removeObserver:(id)observer;
@end

@interface UISNotificationResponseAction : NSObject
// handler 在 App 处理完、或没处理就丢掉时回调
- (instancetype)initWithResponse:(id)response withHandler:(void (^)(id result))handler;
@end

// 随画面设置一起交给 App 的附加内容
@interface UIApplicationSceneTransitionContext : NSObject
- (void)setActions:(NSSet *)actions;
@end

@interface FBScene : NSObject
@property (nonatomic, readonly) BOOL isValid;
@property (nonatomic, readonly) NSString *identifier;
- (UIMutableApplicationSceneSettings *)settings;     // 实际是不可变版本，只读
- (UIScenePresentationManager *)uiPresentationManager;
- (NSInteger)contentState;       // 2 是 App 已经画出内容，系统自己打开 App 时也等这个值
- (FBSceneLayerManager *)layerManager;
- (void)updateSettings:(id)settings withTransitionContext:(id)context completion:(id)completion;
- (void)updateSettingsWithBlock:(void (^)(UIMutableApplicationSceneSettings *settings))block;
@end

@interface FBSceneManager : NSObject
+ (FBScene *)keyboardScene;     // 所有 App 共用的键盘画面，整屏大小
@end

@interface NSObject (XRSKeyboardArbiter)
+ (id)automaticKeyboardArbiterClient;       // UIKeyboardSceneDelegate
- (BOOL)keyboardVisible;                    // 返回的对象有两种类，都有这个方法
@end

@interface SBApplicationProcessState : NSObject
@property (nonatomic, readonly) int pid;
@property (nonatomic, readonly, getter=isForeground) BOOL foreground;
@end

@interface SBApplication : NSObject
- (SBApplicationProcessState *)processState;
@property (nonatomic, readonly) NSString *bundleIdentifier;
@end

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)applicationWithBundleIdentifier:(NSString *)identifier;
@end

@interface SBDeviceApplicationSceneHandle : NSObject
- (FBScene *)sceneIfExists;
@end

@interface SBSceneManager : NSObject
- (id)sceneIdentityForApplication:(SBApplication *)app;
- (SBDeviceApplicationSceneHandle *)existingSceneHandleForSceneIdentity:(id)identity;
@end

@interface SBSceneManagerCoordinator : NSObject
+ (SBSceneManager *)mainDisplaySceneManager;
@end

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end

@interface SpringBoard : UIApplication
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
- (SBApplication *)_accessibilityFrontMostApplication;
- (UIInterfaceOrientation)activeInterfaceOrientation;
@end

@interface SBWorkspaceKeyboardFocusController : NSObject
- (void)userFocusRequestForScene:(FBScene *)scene reason:(NSString *)reason completion:(id)completion;
- (void)removeKeyboardFocusFromScene:(FBScene *)scene;
@end

@interface SBMainWorkspace : NSObject
+ (instancetype)sharedInstanceIfExists;
- (SBWorkspaceKeyboardFocusController *)keyboardFocusController;
@end
