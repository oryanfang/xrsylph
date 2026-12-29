#import <objc/runtime.h>
#import <notify.h>
#import "XRSBootGuard.h"
#import "XRSBanner.h"
#import "XRSDebug.h"
#import "XRSGeometry.h"
#import "XRSHoldOpen.h"
#import "XRSIconMenu.h"
#import "XRSPrefs.h"
#import "XRSPrivate.h"
#import "XRSTryBanner.h"
#import "XRSWindowController.h"

@interface SBWorkspaceApplicationSceneTransitionContext : NSObject
- (id)applicationSceneEntityForBundleID:(NSString *)bundleID;
- (BOOL)isBackground;
- (void)setAnimationDisabled:(BOOL)disabled;
@end
@interface SBWorkspaceTransitionRequest : NSObject
- (SBWorkspaceApplicationSceneTransitionContext *)applicationContext;
- (NSString *)eventLabel;
@end

// 主屏幕要全屏打开小窗里的 App：先交还画面，再让系统继续。点图标会经过这里，其他途径待确认
%group HandOff
%hook SBMainWorkspace
- (BOOL)_executeApplicationTransitionRequest:(SBWorkspaceTransitionRequest *)request {
    XRSWindowController *c = XRSWindowController.shared;
    SBWorkspaceApplicationSceneTransitionContext *context = c.bundleID ? request.applicationContext : nil;
    if ([context applicationSceneEntityForBundleID:c.bundleID]) {
        // 后台启动（包括打开小窗时自己发起的）也会经过这里，不是要全屏打开
        BOOL background = [context respondsToSelector:@selector(isBackground)] && [context isBackground];
        XRSDebugLog(@"[window] transition background=%d label=%@", background, [request respondsToSelector:@selector(eventLabel)] ? request.eventLabel : nil);
        if (!background) {
            // 从小窗放大过去时已经有自己的展开动画，系统再放一套的话，淡掉时会露出它还没停稳的画面
            BOOL quiet = c.goingFull && [context respondsToSelector:@selector(setAnimationDisabled:)];
            if (quiet) [context setAnimationDisabled:YES];
            if (c.goingFull) XRSDebugLog(@"[window] system animation off=%d", quiet);
            [c handOffToSystemQuietly:quiet];
            BOOL done = %orig;
            XRSDebugTimeMark(@"system transition");
            return done;
        }
    }
    return %orig;
}
%end
%end

// 系统修改画面设置的两个入口，其他几个方法都会转到这里
%group KeepForeground
%hook FBScene
- (void)updateSettings:(id)settings withTransitionContext:(id)context completion:(id)completion {
#if XRS_DEBUG
    if (context) [XRSWindowController.shared debugSawSettings:settings context:context scene:self];
#endif
    %orig([XRSWindowController.shared settingsForScene:self replacing:settings], context, completion);
}
- (void)performUpdate:(void (^)(id settings, id context))update withCompletion:(id)completion {
#if XRS_DEBUG
    if (update && ![XRSWindowController.shared hostsScene:self]) {
        %orig(^(id settings, id context) {
            update(settings, context);
            if (context) [XRSWindowController.shared debugSawSettings:settings context:context scene:self];
        }, completion);
        return;
    }
#endif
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
        @[@"+", @"SBMainWorkspace", @"sharedInstanceIfExists"],
        @[@"-", @"SBMainWorkspace", @"keyboardFocusController"],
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
        @[@"-", @"FBScene", @"settings"],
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
// 调试入口：往这个文件写命令，多条用分号隔开，按顺序执行，「wait 毫秒」表示等一会儿。
// open 包名、drag left|right|out 包名、rate 0|1|2、slide、zones、grab drag|pull 点数、grab hold 秒数、close、full、launch 包名、check 包名、state、focus main|window、fit on|off、lift 点数、shift 点数、push、push forget、hold 按住秒数、look icon|gap|pad|mark|magnet|tall|away|speed 数值、kb float|attach|native、level 数值
#define XRS_COMMAND_FILE @"/var/mobile/Library/Caches/com.xyrith.xrsylph.command"
static void XRSRunCommands(NSArray<NSString *> *commands) {
    if (!commands.count) return;
    NSArray<NSString *> *rest = [commands subarrayWithRange:NSMakeRange(1, commands.count - 1)];
    NSArray<NSString *> *parts = [[commands[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@" "];
    NSString *name = parts[0], *arg = parts.count > 1 ? parts[1] : nil;
    XRSWindowController *c = XRSWindowController.shared;
    double delay = 0;
    if ([name isEqualToString:@"wait"]) delay = arg.doubleValue / 1000;
    else if ([name isEqualToString:@"open"] && arg) [c openBundleID:arg];
    else if ([name isEqualToString:@"drag"] && parts.count > 2) XRSBannerDebugDrag(parts[2], arg);
    else if ([name isEqualToString:@"rate"] && arg) XRSDebugFrameRateMode = arg.intValue;
    else if ([name isEqualToString:@"close"]) [c close];
    else if ([name isEqualToString:@"slide"]) [c closeSliding];
    else if ([name isEqualToString:@"zones"]) [c debugZones];
    else if ([name isEqualToString:@"grab"] && parts.count > 2) [c debugGrab:arg amount:parts[2].doubleValue];
    else if ([name isEqualToString:@"full"]) [c goFullScreen];
    else if ([name isEqualToString:@"launch"] && arg) [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:arg suspended:NO];
    else if ([name isEqualToString:@"check"] && arg) [c debugCheck:arg];
    else if ([name isEqualToString:@"state"]) [c logKeyboardState];
    else if ([name isEqualToString:@"replay"] && parts.count > 2) [c debugReplay:arg bundleID:parts[2] reasons:parts.count > 3 ? parts[3].integerValue : 0];
    else if ([name isEqualToString:@"focus"] && arg) [c debugFocusMainApp:[arg isEqualToString:@"main"]];
    else if ([name isEqualToString:@"kb"] && arg) [c debugKeyboardStyle:arg];
    else if ([name isEqualToString:@"hold"] && arg) [XRSHoldOpen debugHold:arg.doubleValue];
    else if ([name isEqualToString:@"look"] && parts.count > 2) {
        CGFloat v = parts[2].doubleValue;
        if (v >= 0 && [arg isEqualToString:@"tall"]) XRSPickLook.tall = v;
        else if (v > 0 && [arg isEqualToString:@"icon"]) XRSPickLook.icon = v;
        else if (v > 0 && [arg isEqualToString:@"gap"]) XRSPickLook.gap = v;
        else if (v > 0 && [arg isEqualToString:@"pad"]) XRSPickLook.pad = v;
        else if (v >= 0 && [arg isEqualToString:@"mark"]) XRSPickLook.mark = v;
        else if (v >= 1 && [arg isEqualToString:@"magnet"]) XRSPickLook.magnet = v;
        else if (v > 0 && [arg isEqualToString:@"away"]) XRSPickLook.away = v;
        else if (v > 0 && [arg isEqualToString:@"speed"]) XRSPickLook.speed = v;
        XRSDebugLog(@"[hold] look icon=%.0f gap=%.0f pad=%.0f mark=%.0f magnet=%.2f tall=%.0f away=%.0f speed=%.0f", XRSPickLook.icon, XRSPickLook.gap, XRSPickLook.pad, XRSPickLook.mark, XRSPickLook.magnet, XRSPickLook.tall, XRSPickLook.away, XRSPickLook.speed);
    } else if ([name isEqualToString:@"fit"] && arg) [c debugKeepHeight:[arg isEqualToString:@"off"]];
    else if ([name isEqualToString:@"push"]) {
        if ([arg isEqualToString:@"forget"]) {
            XRSWritePref(kXRSPlaces, nil, NO);
            [XRSPrefs.shared reload];
        }
        [c debugPush];
    } else if ([name isEqualToString:@"lift"] && arg) [c debugLift:arg.doubleValue shift:NAN];
    else if ([name isEqualToString:@"shift"] && arg) [c debugLift:NAN shift:arg.doubleValue];
    else if ([name isEqualToString:@"level"] && arg) [c debugWindowLevel:arg.doubleValue];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ XRSRunCommands(rest); });
}

static void XRSStartCommandWatcher(void) {
    static dispatch_source_t timer;
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(timer, ^{
        NSString *text = [NSString stringWithContentsOfFile:XRS_COMMAND_FILE encoding:NSUTF8StringEncoding error:nil];
        if (!text) return;
        // 先删再执行：万一执行时崩溃，注销后不会再跑一遍
        [NSFileManager.defaultManager removeItemAtPath:XRS_COMMAND_FILE error:nil];
        XRSRunCommands([text componentsSeparatedByString:@";"]);
    });
    dispatch_resume(timer);
}
#endif

static void XRSStart(void) {
    static BOOL started;
    if (started) return;
    started = YES;
    if (!XRSInterfacesAvailable()) {
        XRSDebugLog(@"xrsylph disabled");
        return;
    }
    %init(HandOff);
    // 没有这两个方法时，小窗仍能用，只是切换主 App 时会闪一下
    Class scene = NSClassFromString(@"FBScene");
    if (class_getInstanceMethod(scene, @selector(updateSettings:withTransitionContext:completion:)) && class_getInstanceMethod(scene, @selector(performUpdate:withCompletion:))) %init(KeepForeground);
    else XRSDebugLog(@"missing FBScene update methods");
    XRSBannerInit();
    XRSIconMenuInit();
    [XRSHoldOpen start];
    // 锁屏时关掉小窗，不在锁屏上露出聊天内容
    static int token;
    notify_register_dispatch("com.apple.springboard.lockcomplete", &token, dispatch_get_main_queue(), ^(int t) { [XRSWindowController.shared close]; });
    static int tryToken;
    notify_register_dispatch(XRS_TRY_BANNER, &tryToken, dispatch_get_main_queue(), ^(int t) { if (XRSPrefs.shared.enabled) XRSShowTryBanner(); });
#if XRS_DEBUG
    XRSStartCommandWatcher();
#endif
    XRSDebugLog(@"xrsylph loaded");
    dispatch_async(dispatch_get_main_queue(), ^{ XRSDebugLog(@"[window] screen max fps=%ld chosen=%ld", (long)UIScreen.mainScreen.maximumFramesPerSecond, (long)XRSPrefs.shared.frameRate); });
}

%ctor {
    BOOL disabled = NO;
    XRSWritePref(kXRSBoot, XRSBootStateStarting(XRSPrefs.shared.bootState, NSDate.date.timeIntervalSince1970, &disabled), NO);
    [XRSPrefs.shared reload];
    // 设置改动：大小立即生效，高度从下次打开小窗起生效；关掉总开关时，正开着的小窗立即关闭。
    // 自动停用后也要监听，设置页点「重新启用」时不用注销
    static int prefsToken;
    notify_register_dispatch(XRS_PREFS_CHANGED, &prefsToken, dispatch_get_main_queue(), ^(int t) {
        [XRSPrefs.shared reload];
        if (!XRSBootStateIsDisabled(XRSPrefs.shared.bootState)) XRSStart();
        if (!XRSPrefs.shared.enabled) [XRSWindowController.shared close];
        else [XRSWindowController.shared reloadScale];
    });
    if (disabled) {
        XRSDebugLog(@"xrsylph disabled after repeated crashes");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSBootStable * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XRSWritePref(kXRSBoot, XRSBootStateStable(XRSPrefs.shared.bootState), NO);
        [XRSPrefs.shared reload];
    });
    XRSStart();
}
