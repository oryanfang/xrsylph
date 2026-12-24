#import <objc/runtime.h>
#import <notify.h>
#import "XRSDebug.h"
#import "XRSPrefs.h"
#import "XRSPrivate.h"
#import "XRSWindowController.h"

@interface SBWorkspaceApplicationSceneTransitionContext : NSObject
- (id)applicationSceneEntityForBundleID:(NSString *)bundleID;
@end
@interface SBWorkspaceTransitionRequest : NSObject
- (SBWorkspaceApplicationSceneTransitionContext *)applicationContext;
@end

// 主屏幕要全屏打开小窗里的 App：先交还画面，再让系统继续。点图标会经过这里，其他途径待确认
%group HandOff
%hook SBMainWorkspace
- (BOOL)_executeApplicationTransitionRequest:(SBWorkspaceTransitionRequest *)request {
    XRSWindowController *c = XRSWindowController.shared;
    if (c.bundleID && [request.applicationContext applicationSceneEntityForBundleID:c.bundleID]) [c handOffToSystem];
    return %orig;
}
%end
%end

// 系统修改画面设置的两个入口，其他几个方法都会转到这里
%group KeepForeground
%hook FBScene
- (void)updateSettings:(id)settings withTransitionContext:(id)context completion:(id)completion {
    %orig([XRSWindowController.shared settingsForScene:self replacing:settings], context, completion);
}
- (void)performUpdate:(void (^)(id settings, id context))update withCompletion:(id)completion {
    if (!update || ![XRSWindowController.shared hostsScene:self]) {
        %orig;
        return;
    }
    // 传进来的 settings 可以直接改，返回值就是它自己
    %orig(^(id settings, id context) {
        update(settings, context);
        [XRSWindowController.shared settingsForScene:self replacing:settings];
    }, completion);
}
%end
%end

// 缺任何一个接口就整个停用，不冒让 SpringBoard 崩溃的风险
static BOOL XRSInterfacesAvailable(void) {
    NSArray<NSArray<NSString *> *> *needed = @[
        @[@"-", @"SBMainWorkspace", @"_executeApplicationTransitionRequest:"],
        @[@"-", @"SBWorkspaceTransitionRequest", @"applicationContext"],
        @[@"-", @"SBWorkspaceApplicationSceneTransitionContext", @"applicationSceneEntityForBundleID:"],
        @[@"+", @"SBSceneManagerCoordinator", @"mainDisplaySceneManager"],
        @[@"-", @"SBSceneManager", @"sceneIdentityForApplication:"],
        @[@"-", @"SBSceneManager", @"existingSceneHandleForSceneIdentity:"],
        @[@"-", @"SBSceneHandle", @"sceneIfExists"],
        @[@"+", @"SBApplicationController", @"sharedInstance"],
        @[@"-", @"SBApplicationController", @"applicationWithBundleIdentifier:"],
        @[@"+", @"SBLockScreenManager", @"sharedInstance"],
        @[@"-", @"SBLockScreenManager", @"isUILocked"],
        @[@"-", @"SpringBoard", @"launchApplicationWithIdentifier:suspended:"],
        @[@"-", @"SpringBoard", @"_accessibilityFrontMostApplication"],
        @[@"-", @"FBScene", @"updateSettingsWithBlock:"],
        @[@"-", @"FBScene", @"isValid"],
        @[@"-", @"FBScene", @"identifier"],
        @[@"-", @"FBScene", @"uiPresentationManager"],
        @[@"-", @"UIScenePresentationManager", @"createPresenterWithIdentifier:priority:"],
        @[@"-", @"_UIScenePresenter", @"activate"],
        @[@"-", @"_UIScenePresenter", @"deactivate"],
        @[@"-", @"_UIScenePresenter", @"invalidate"],
        @[@"-", @"_UIScenePresenter", @"presentationView"],
        @[@"-", @"UIMutableApplicationSceneSettings", @"setDeactivationReasons:"],
        @[@"-", @"_UIScenePresenter", @"modifyPresentationContext:"],
        @[@"-", @"UIMutableScenePresentationContext", @"setPresentedLayerTypes:"],
        @[@"+", @"FBSceneManager", @"keyboardScene"],
        @[@"-", @"FBScene", @"layerManager"],
        @[@"-", @"FBSceneLayerManager", @"layers"],
        @[@"-", @"FBSceneLayerManager", @"addObserver:"],
        @[@"-", @"FBSceneLayerManager", @"removeObserver:"],
        @[@"-", @"FBSceneLayer", @"type"],
    ];
    BOOL ok = YES;
    for (NSArray<NSString *> *n in needed) {
        Class cls = NSClassFromString(n[1]);
        SEL sel = NSSelectorFromString(n[2]);
        BOOL found = cls && ([n[0] isEqualToString:@"+"] ? class_getClassMethod(cls, sel) : class_getInstanceMethod(cls, sel)) != NULL;
        if (!found) XRSDebugLog(@"missing %@[%@ %@]", n[0], n[1], n[2]);
        ok = ok && found;
    }
    return ok;
}

#if XRS_DEBUG
// 调试入口：往这个文件写「open 包名」「close」「state」「focus main|window」「fit on|off」「kb float|attach|native」。做好通知横幅的入口后删掉
#define XRS_COMMAND_FILE @"/var/mobile/Library/Caches/com.xyrith.xrsylph.command"
static void XRSStartCommandWatcher(void) {
    static dispatch_source_t timer;
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(timer, ^{
        NSString *text = [NSString stringWithContentsOfFile:XRS_COMMAND_FILE encoding:NSUTF8StringEncoding error:nil];
        if (!text) return;
        // 先删再执行：万一执行时崩溃，注销后不会再跑一遍
        [NSFileManager.defaultManager removeItemAtPath:XRS_COMMAND_FILE error:nil];
        NSArray<NSString *> *parts = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@" "];
        if ([parts[0] isEqualToString:@"open"] && parts.count == 2) [XRSWindowController.shared openBundleID:parts[1]];
        else if ([parts[0] isEqualToString:@"close"]) [XRSWindowController.shared close];
        else if ([parts[0] isEqualToString:@"state"]) [XRSWindowController.shared logKeyboardState];
        else if ([parts[0] isEqualToString:@"focus"] && parts.count == 2) [XRSWindowController.shared debugFocusMainApp:[parts[1] isEqualToString:@"main"]];
        else if ([parts[0] isEqualToString:@"kb"] && parts.count == 2) [XRSWindowController.shared debugKeyboardStyle:parts[1]];
        else if ([parts[0] isEqualToString:@"fit"] && parts.count == 2) [XRSWindowController.shared debugKeepHeight:[parts[1] isEqualToString:@"off"]];
    });
    dispatch_resume(timer);
}
#endif

%ctor {
    if (!XRSInterfacesAvailable()) {
        XRSDebugLog(@"xrsylph disabled");
        return;
    }
    %init(HandOff);
    // 没有这两个方法时，小窗仍能用，只是切换主 App 时会闪一下
    Class scene = NSClassFromString(@"FBScene");
    if (class_getInstanceMethod(scene, @selector(updateSettings:withTransitionContext:completion:)) && class_getInstanceMethod(scene, @selector(performUpdate:withCompletion:))) %init(KeepForeground);
    else XRSDebugLog(@"missing FBScene update methods");
    // 锁屏时关掉小窗，不在锁屏上露出聊天内容
    static int token;
    notify_register_dispatch("com.apple.springboard.lockcomplete", &token, dispatch_get_main_queue(), ^(int t) { [XRSWindowController.shared close]; });
    // 大小和形状从下次打开小窗起生效；关掉总开关时，正开着的小窗立即关闭
    static int prefsToken;
    notify_register_dispatch(XRS_PREFS_CHANGED, &prefsToken, dispatch_get_main_queue(), ^(int t) {
        [XRSPrefs.shared reload];
        if (!XRSPrefs.shared.enabled) [XRSWindowController.shared close];
    });
#if XRS_DEBUG
    XRSStartCommandWatcher();
#endif
    XRSDebugLog(@"xrsylph loaded");
}
