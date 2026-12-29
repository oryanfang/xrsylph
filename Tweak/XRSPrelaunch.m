#import "XRSPrelaunch.h"
#import "XRSDebug.h"
#import "XRSPrivate.h"
#import "XRSWindowController.h"

@interface RBSProcessIdentity : NSObject
+ (instancetype)identityForEmbeddedApplicationIdentifier:(NSString *)identifier;
@end
@interface RBSTerminateContext : NSObject
+ (instancetype)defaultContextWithExplanation:(NSString *)explanation;
@end
@interface RBSTerminateRequest : NSObject
- (instancetype)initWithProcessIdentity:(RBSProcessIdentity *)identity context:(RBSTerminateContext *)context;
- (BOOL)execute:(NSError **)error;
@end

@interface SBMainSwitcherControllerCoordinator : NSObject
+ (instancetype)sharedInstance;
- (NSArray *)recentAppLayouts;
@end
@interface NSObject (XRSSwitcher)
- (NSArray *)allItems;              // SBAppLayout
- (NSString *)bundleIdentifier;     // SBDisplayItem
@end

@interface NSObject (XRSPictureInPicture)
- (id)pipCoordinator;                       // SBMainWorkspace
- (BOOL)isAnyPictureInPictureWindowVisible; // SBPIPControllerCoordinator
@end

@interface SBTelephonyManager : NSObject
+ (instancetype)sharedTelephonyManager;
- (BOOL)activeCallExists;
@end
@interface SBMediaController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)nowPlayingApplication;
@end

// 横幅消失后等这么久再结束：连着来的消息共用一次启动，不用反复启动又结束。
// 点横幅全屏打开时，横幅先消失、App 后进前台，也靠这段时间错开
static const double kXRSFinishDelay = 10;
// 划走小窗后等这么久再结束：刚发出去的消息和图片要时间送到
static const double kXRSCloseDelay = 10;
// 横幅消失前后各有一段时间，用户可能打开看一眼就切走。只在结束前查一次会漏掉，所以隔一会儿查一次
static const double kXRSUseInterval = 1;
// App 启动要多久不一定，每隔一会儿查一次进程号
static const double kXRSPidInterval = 0.5;
static const int kXRSPidTries = 10;

// 由插件启动的一个 App
@interface XRSLaunchRecord : NSObject
@property (nonatomic) int pid;              // 0 表示还没查到
@property (nonatomic) NSUInteger finishes;  // 每次安排或作废结束都加一，旧的安排对不上就不执行
@end
@implementation XRSLaunchRecord
@end

@implementation XRSPrelaunch

static NSMutableDictionary<NSString *, XRSLaunchRecord *> *XRSStarted(void) {
    static NSMutableDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

// 划走小窗后等着结束的，值用来认出是不是最近那一次划走
static NSMutableDictionary<NSString *, NSObject *> *XRSClosing(void) {
    static NSMutableDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

static SBApplicationProcessState *XRSState(NSString *bundleID) {
    return [[[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID] processState];
}

// 有画中画窗口时，不去分辨是哪个 App 的
static BOOL XRSHasPictureInPicture(void) {
    Class cls = NSClassFromString(@"SBMainWorkspace");
    if (![cls respondsToSelector:@selector(sharedInstanceIfExists)]) return YES;
    id workspace = [cls sharedInstanceIfExists];
    if (![workspace respondsToSelector:@selector(pipCoordinator)]) return YES;
    id pip = [workspace pipCoordinator];
    return ![pip respondsToSelector:@selector(isAnyPictureInPictureWindowVisible)] || [pip isAnyPictureInPictureWindowVisible];
}

// 正在通话、播放或画中画时不能结束。监控一类的画面没有声音，不算「正在播放」，要靠画中画认出来。
// 接口缺失时当作正在用，宁可多耗一点电
static BOOL XRSMayBeInUse(NSString *bundleID) {
    Class phone = NSClassFromString(@"SBTelephonyManager"), media = NSClassFromString(@"SBMediaController");
    if (![phone respondsToSelector:@selector(sharedTelephonyManager)] || ![phone instancesRespondToSelector:@selector(activeCallExists)]) return YES;
    if (![media respondsToSelector:@selector(sharedInstance)] || ![media instancesRespondToSelector:@selector(nowPlayingApplication)]) return YES;
    if ([[phone sharedTelephonyManager] activeCallExists] || XRSHasPictureInPicture()) return YES;
    return [[[media sharedInstance] nowPlayingApplication].bundleIdentifier isEqualToString:bundleID];
}

// 多任务里有没有它的卡片。有说明用户全屏用过，由用户自己划掉。接口缺失时当作有
static BOOL XRSInSwitcher(NSString *bundleID) {
    Class cls = NSClassFromString(@"SBMainSwitcherControllerCoordinator");
    if (![cls respondsToSelector:@selector(sharedInstance)] || ![cls instancesRespondToSelector:@selector(recentAppLayouts)]) return YES;
    for (id layout in [[cls sharedInstance] recentAppLayouts]) {
        if (![layout respondsToSelector:@selector(allItems)]) return YES;
        for (id item in [layout allItems])
            if ([item respondsToSelector:@selector(bundleIdentifier)] && [[item bundleIdentifier] isEqualToString:bundleID]) return YES;
    }
    return NO;
}

static void XRSEnd(NSString *bundleID, int pid) {
    RBSProcessIdentity *identity = [NSClassFromString(@"RBSProcessIdentity") identityForEmbeddedApplicationIdentifier:bundleID];
    RBSTerminateContext *context = [NSClassFromString(@"RBSTerminateContext") defaultContextWithExplanation:@"xrsylph unused"];
    RBSTerminateRequest *request = [[NSClassFromString(@"RBSTerminateRequest") alloc] initWithProcessIdentity:identity context:context];
    if (!identity || !context || !request) return;
    // 结束进程要等系统回应，不占用主线程
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSError *error = nil;
        BOOL ok = [request execute:&error];
        XRSDebugLog(@"[prelaunch] end %@ pid=%d ok=%d %@", bundleID, pid, ok, error.localizedDescription ?: @"");
    });
}

static void XRSAfter(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

+ (void)startBundleID:(NSString *)bundleID {
    XRSLaunchRecord *record = XRSStarted()[bundleID];
    if (record) {
        record.finishes++;
        XRSDebugLog(@"[prelaunch] still wanted %@", bundleID);
        return;
    }
    int pid = XRSState(bundleID).pid;
    if (pid > 0) {
        if (!XRSClosing()[bundleID]) return;
        // 刚划走小窗、正等着结束，又来了消息：先留着，改成横幅消失后没用上再结束
        [XRSClosing() removeObjectForKey:bundleID];
        record = [XRSLaunchRecord new];
        record.pid = pid;
        XRSStarted()[bundleID] = record;
        [self watchUseOf:bundleID record:record];
        XRSDebugLog(@"[prelaunch] wanted again %@", bundleID);
        return;
    }
    BOOL ok = [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:bundleID suspended:YES];
    XRSDebugLog(@"[prelaunch] start %@ ok=%d", bundleID, ok);
    if (!ok) return;
    record = [XRSLaunchRecord new];
    XRSStarted()[bundleID] = record;
    [self findPidOf:bundleID record:record tries:kXRSPidTries];
    [self watchUseOf:bundleID record:record];
}

// 进过前台就当作用户已经在用，之后不再由插件结束。记录还在时才查，最多查到横幅消失后 10 秒
+ (void)watchUseOf:(NSString *)bundleID record:(XRSLaunchRecord *)record {
    XRSAfter(kXRSUseInterval, ^{
        if (XRSStarted()[bundleID] != record) return;
        if (XRSState(bundleID).isForeground) {
            XRSDebugLog(@"[prelaunch] used %@", bundleID);
            [self keepBundleID:bundleID];
            return;
        }
        [self watchUseOf:bundleID record:record];
    });
}

+ (void)findPidOf:(NSString *)bundleID record:(XRSLaunchRecord *)record tries:(int)tries {
    XRSAfter(kXRSPidInterval, ^{
        if (XRSStarted()[bundleID] != record) return;
        int pid = XRSState(bundleID).pid;
        if (pid > 0) {
            record.pid = pid;
            XRSDebugLog(@"[prelaunch] running %@ pid=%d", bundleID, pid);
        } else if (tries > 1) {
            [self findPidOf:bundleID record:record tries:tries - 1];
        } else {
            [XRSStarted() removeObjectForKey:bundleID];
            XRSDebugLog(@"[prelaunch] never started %@", bundleID);
        }
    });
}

+ (void)keepBundleID:(NSString *)bundleID {
    [XRSStarted() removeObjectForKey:bundleID];
}

+ (void)finishBundleID:(NSString *)bundleID {
    XRSLaunchRecord *record = XRSStarted()[bundleID];
    if (!record) return;
    NSUInteger finish = ++record.finishes;
    XRSAfter(kXRSFinishDelay, ^{
        if (XRSStarted()[bundleID] != record || record.finishes != finish) return;
        // 还没启动好，等查到进程号再判断；一直查不到时记录会被删掉，不会无限等
        if (!record.pid) {
            [self finishBundleID:bundleID];
            return;
        }
        [XRSStarted() removeObjectForKey:bundleID];
        SBApplicationProcessState *state = XRSState(bundleID);
        // 进程号变了说明是别人重新启动的；进了前台或在小窗里说明用户正在用
        BOOL inWindow = [XRSWindowController.shared.bundleID isEqualToString:bundleID];
        if (state.pid <= 0 || state.pid != record.pid || state.isForeground || inWindow) {
            XRSDebugLog(@"[prelaunch] left alone %@ pid=%d/%d fg=%d window=%d", bundleID, state.pid, record.pid, state.isForeground, inWindow);
            return;
        }
        if (XRSMayBeInUse(bundleID)) {
            XRSDebugLog(@"[prelaunch] left running %@: call or media", bundleID);
            return;
        }
        XRSEnd(bundleID, record.pid);
    });
}

+ (void)windowClosedForBundleID:(NSString *)bundleID {
    int pid = XRSState(bundleID).pid;
    if (pid <= 0) return;
    NSObject *token = [NSObject new];
    XRSClosing()[bundleID] = token;
    XRSAfter(kXRSCloseDelay, ^{
        if (XRSClosing()[bundleID] != token) return;
        [XRSClosing() removeObjectForKey:bundleID];
        SBApplicationProcessState *state = XRSState(bundleID);
        BOOL inWindow = [XRSWindowController.shared.bundleID isEqualToString:bundleID];
        BOOL card = XRSInSwitcher(bundleID), busy = XRSMayBeInUse(bundleID);
        XRSDebugLog(@"[prelaunch] closed %@ pid=%d/%d fg=%d window=%d card=%d busy=%d", bundleID, state.pid, pid, state.isForeground, inWindow, card, busy);
        if (state.pid != pid || state.isForeground || inWindow || card || busy) return;
        XRSEnd(bundleID, pid);
    });
}
@end
