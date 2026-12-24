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

@interface FBScene : NSObject
@property (nonatomic, readonly) BOOL isValid;
@property (nonatomic, readonly) NSString *identifier;
- (UIMutableApplicationSceneSettings *)settings;     // 实际是不可变版本，只读
- (UIScenePresentationManager *)uiPresentationManager;
- (void)sendActions:(NSSet *)actions;
- (void)updateSettingsWithBlock:(void (^)(UIMutableApplicationSceneSettings *settings))block;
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
@end

@interface SBWorkspaceKeyboardFocusController : NSObject
- (void)userFocusRequestForScene:(FBScene *)scene reason:(NSString *)reason completion:(id)completion;
- (void)removeKeyboardFocusFromScene:(FBScene *)scene;
@end

@interface SBMainWorkspace : NSObject
+ (instancetype)sharedInstanceIfExists;
- (SBWorkspaceKeyboardFocusController *)keyboardFocusController;
@end
