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

// 点横幅全屏打开时，横幅先消失、App 后进前台，等一会儿再判断要不要结束
static const double kXRSFinishDelay = 2;

@implementation XRSPrelaunch

// 包名 → 由插件启动的进程号
static NSMutableDictionary<NSString *, NSNumber *> *XRSStarted(void) {
    static NSMutableDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

static SBApplicationProcessState *XRSState(NSString *bundleID) {
    return [[[NSClassFromString(@"SBApplicationController") sharedInstance] applicationWithBundleIdentifier:bundleID] processState];
}

+ (void)startBundleID:(NSString *)bundleID {
    if (XRSStarted()[bundleID] || XRSState(bundleID).pid > 0) return;
    BOOL ok = [(SpringBoard *)UIApplication.sharedApplication launchApplicationWithIdentifier:bundleID suspended:YES];
    XRSStarted()[bundleID] = @0;
    XRSDebugLog(@"[prelaunch] start %@ ok=%d", bundleID, ok);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        int pid = XRSState(bundleID).pid;
        if (XRSStarted()[bundleID] && pid > 0) XRSStarted()[bundleID] = @(pid);
    });
}

+ (void)keepBundleID:(NSString *)bundleID {
    [XRSStarted() removeObjectForKey:bundleID];
}

+ (void)finishBundleID:(NSString *)bundleID {
    if (!XRSStarted()[bundleID]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kXRSFinishDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSNumber *pid = XRSStarted()[bundleID];
        if (!pid) return;
        [XRSStarted() removeObjectForKey:bundleID];
        SBApplicationProcessState *state = XRSState(bundleID);
        // 进程号变了说明是别人重新启动的；进了前台或在小窗里说明用户正在用
        if (state.pid <= 0 || state.pid != pid.intValue || state.isForeground || [XRSWindowController.shared.bundleID isEqualToString:bundleID]) return;
        RBSProcessIdentity *identity = [NSClassFromString(@"RBSProcessIdentity") identityForEmbeddedApplicationIdentifier:bundleID];
        RBSTerminateContext *context = [NSClassFromString(@"RBSTerminateContext") defaultContextWithExplanation:@"xrsylph prelaunch unused"];
        RBSTerminateRequest *request = [[NSClassFromString(@"RBSTerminateRequest") alloc] initWithProcessIdentity:identity context:context];
        if (!identity || !context || !request) return;
        // 结束进程要等系统回应，不占用主线程
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSError *error = nil;
            BOOL ok = [request execute:&error];
            XRSDebugLog(@"[prelaunch] end %@ pid=%@ ok=%d %@", bundleID, pid, ok, error.localizedDescription ?: @"");
        });
    });
}
@end
