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

static SBApplicationProcessState *XRSState(NSString *bundleID) {
    return [[[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID] processState];
}

// 正在通话或播放时不能结束。接口缺失时当作正在用，宁可多耗一点电
static BOOL XRSMayBeInUse(NSString *bundleID) {
    Class phone = NSClassFromString(@"SBTelephonyManager"), media = NSClassFromString(@"SBMediaController");
    if (![phone respondsToSelector:@selector(sharedTelephonyManager)] || ![phone instancesRespondToSelector:@selector(activeCallExists)]) return YES;
    if (![media respondsToSelector:@selector(sharedInstance)] || ![media instancesRespondToSelector:@selector(nowPlayingApplication)]) return YES;
    if ([[phone sharedTelephonyManager] activeCallExists]) return YES;
    return [[[media sharedInstance] nowPlayingApplication].bundleIdentifier isEqualToString:bundleID];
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
    if (XRSState(bundleID).pid > 0) return;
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
        RBSProcessIdentity *identity = [NSClassFromString(@"RBSProcessIdentity") identityForEmbeddedApplicationIdentifier:bundleID];
        RBSTerminateContext *context = [NSClassFromString(@"RBSTerminateContext") defaultContextWithExplanation:@"xrsylph prelaunch unused"];
        RBSTerminateRequest *request = [[NSClassFromString(@"RBSTerminateRequest") alloc] initWithProcessIdentity:identity context:context];
        if (!identity || !context || !request) return;
        // 结束进程要等系统回应，不占用主线程
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSError *error = nil;
            BOOL ok = [request execute:&error];
            XRSDebugLog(@"[prelaunch] end %@ pid=%d ok=%d %@", bundleID, record.pid, ok, error.localizedDescription ?: @"");
        });
    });
}
@end
