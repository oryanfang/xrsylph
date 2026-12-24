#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import "XRSBall.h"
#import "XRSBanner.h"
#import "XRSDebug.h"
#import "XRSPrefs.h"
#import "XRSPrelaunch.h"
#import "XRSPressRecognizer.h"
#import "XRSPrivate.h"
#import "XRSWindowController.h"

@interface NCNotificationRequest : NSObject
- (NSString *)sectionIdentifier;
- (id)userNotification;
- (id)bulletin;
@end
@interface BBBulletin : NSObject
- (NSDictionary *)context;
@end
@interface UNNotification (XRSPrivate)
+ (instancetype)notificationWithRequest:(UNNotificationRequest *)request date:(NSDate *)date;
@end
@interface UNPushNotificationTrigger (XRSPrivate)
+ (instancetype)triggerWithContentAvailable:(BOOL)available mutableContent:(BOOL)mutableContent;
@end
@interface NCNotificationShortLookViewController : UIViewController
- (NCNotificationRequest *)notificationRequest;
@end
@interface SBNotificationBannerDestination : NSObject
- (NCNotificationShortLookViewController *)_notificationViewControllerFromPresentable:(id)presentable;
- (void)_cancelReplaceAndDismissTimers;
- (void)_dismissPresentedBannerAnimated:(BOOL)animated reason:(NSString *)reason forceIfSticky:(BOOL)force;
@end
@interface UNNotificationResponse (XRSPrivate)
+ (instancetype)responseWithNotification:(id)notification actionIdentifier:(NSString *)identifier;
@end

@interface XRSBannerController : NSObject
@property (nonatomic, weak) SBNotificationBannerDestination *destination;
@property (nonatomic, weak) id presentable;
@property (nonatomic, weak) NCNotificationShortLookViewController *viewController;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, weak) XRSPressRecognizer *pressGesture;
@property (nonatomic) BOOL expanding;       // 系统正在展开这条通知
@property (nonatomic, strong) XRSBall *ball;
@end

@implementation XRSBannerController

+ (XRSBannerController *)shared {
    static XRSBannerController *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (void)bannerWillAppear:(id)presentable destination:(SBNotificationBannerDestination *)destination {
    XRSPrefs *prefs = XRSPrefs.shared;
    if (!prefs.bannerBall || self.ball) return;
    NCNotificationShortLookViewController *vc = [destination _notificationViewControllerFromPresentable:presentable];
    if (![vc isKindOfClass:NSClassFromString(@"NCNotificationShortLookViewController")]) return;
    NSString *bundleID = vc.notificationRequest.sectionIdentifier;
    if (!bundleID || ![prefs.apps containsObject:bundleID]) return;
    XRSWindowController *window = XRSWindowController.shared;
    // 已经在小窗里或就是主 App 时，横幅保持系统原样
    NSString *reason = [window.bundleID isEqualToString:bundleID] ? @"already in window" : [window blockReasonFor:bundleID];
    if (reason) {
        XRSDebugLog(@"[banner] %@ left to system: %@", bundleID, reason);
        return;
    }
    if (self.bundleID && ![self.bundleID isEqualToString:bundleID]) [XRSPrelaunch finishBundleID:self.bundleID];
    self.destination = destination;
    self.presentable = presentable;
    BOOL sameView = vc == self.viewController;      // 内容更新时可能还是同一个视图，手势只加一次
    self.viewController = vc;
    self.bundleID = bundleID;
    // 每条新消息都要通知一次：上一条横幅排好的结束要作废，按最后一条算
    if (prefs.prelaunch) [XRSPrelaunch startBundleID:bundleID];
    if (sameView) return;
    // 横幅视图可能被系统重复使用，先去掉上次加的手势
    [self.pressGesture.view removeGestureRecognizer:self.pressGesture];
    XRSPressRecognizer *press = [XRSPressRecognizer new];
    __weak XRSBannerController *weakSelf = self;
    __weak NCNotificationShortLookViewController *weakVC = vc;
    press.shouldBegin = ^BOOL { return [weakSelf owns:weakVC]; };
    press.handler = ^(XRSPressPhase phase, CGPoint point) { [weakSelf press:phase at:point view:weakVC.viewIfLoaded]; };
    [vc.view addGestureRecognizer:press];
    self.pressGesture = press;
    XRSDebugLog(@"[banner] ready %@", bundleID);
}

- (void)bannerDidDisappear:(id)presentable {
    // 同一个 App 的新横幅会替换旧的，只有最后一条消失才算结束
    if (!presentable || presentable != self.presentable) return;
    if (self.ball) {
        [self.ball finishCancelled];
        self.ball = nil;
    }
    [XRSPrelaunch finishBundleID:self.bundleID];
    self.presentable = nil;
    self.viewController = nil;
    self.bundleID = nil;
}

// 这条横幅的长按归插件。打不开小窗、或系统正在展开通知时都还给系统
- (BOOL)owns:(id)viewController {
    return viewController && viewController == self.viewController && !self.expanding && ![XRSWindowController.shared blockReasonFor:self.bundleID];
}

- (void)press:(XRSPressPhase)phase at:(CGPoint)point view:(UIView *)view {
    switch (phase) {
        case XRSPressBegan:
            XRSDebugLog(@"[banner] ball %@", self.bundleID);
            self.ball = [[XRSBall alloc] initWithBundleID:self.bundleID windowScene:XRSWindowController.shared.windowScene
                                                   bounds:(XRSBounds){UIScreen.mainScreen.bounds.size, 67, 8} from:point];
            // 横幅只变透明、不移走：手势挂在它上面，移走后拖动会中断
            [self.destination _cancelReplaceAndDismissTimers];
            view.alpha = 0;
            break;
        case XRSPressMoved:
            [self.ball moveTo:point];
            break;
        case XRSPressEnded:
            if (!self.ball) return;
            [self.ball moveTo:point];
            [self endDragAt:point dropped:self.ball.side != XRSDropNone];
            break;
        case XRSPressCancelled:
            if (self.ball) [self endDragAt:point dropped:NO];
            break;
    }
}

// 下拉展开和长按共用系统的一个判断。展开期间放行，不然下拉也会被挡住
- (void)allowExpanding {
    self.expanding = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ self.expanding = NO; });
}

- (void)endDragAt:(CGPoint)point dropped:(BOOL)dropped {
    XRSBall *ball = self.ball;
    self.ball = nil;
    XRSDebugLog(@"[banner] drop %@ side=%ld", self.bundleID, (long)(dropped ? ball.side : 0));
    if (dropped) {
        [ball finishDropped];
        [XRSPrelaunch keepBundleID:self.bundleID];
        [XRSWindowController.shared openBundleID:self.bundleID onLeft:ball.side == XRSDropLeft centerY:point.y response:[self responseForMessage]];
    } else {
        [ball finishCancelled];
    }
    // 横幅照常收起，通知留在通知中心
    [self.destination _dismissPresentedBannerAnimated:NO reason:@"xrsylph" forceIfSticky:YES];
    UIView *view = self.viewController.viewIfLoaded;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ view.alpha = 1; });
}

// 横幅手里的通知可能是给界面用的，不一定带触发来源和附带数据，App 要靠这些判断跳到哪里。
// 系统点通知时用的是通知服务里的原件，它也存在 bulletin 的 context 里，优先用它
- (UNNotification *)originalNotification {
    NCNotificationRequest *request = self.viewController.notificationRequest;
    UNNotification *shown = request.userNotification, *best = nil;
    Class notificationClass = NSClassFromString(@"UNNotification");
    id bulletin = [request respondsToSelector:@selector(bulletin)] ? request.bulletin : nil;
    NSDictionary *context = [bulletin respondsToSelector:@selector(context)] ? [bulletin context] : nil;
    if ([context isKindOfClass:NSDictionary.class]) {
        for (id value in context.allValues) {
            if (![value isKindOfClass:NSData.class]) continue;
            UNNotification *n = [NSKeyedUnarchiver unarchivedObjectOfClass:notificationClass fromData:value error:nil];
            if (n) best = n;
        }
    }
    XRSDebugLog(@"[jump] shown=%d trigger=%@ info=%lu original=%d trigger=%@ info=%lu", shown != nil, [shown.request.trigger class], (unsigned long)shown.request.content.userInfo.count,
                best != nil, [best.request.trigger class], (unsigned long)best.request.content.userInfo.count);
    if (!best) best = shown;
    // 没有触发来源、但带着推送数据的，就是远程推送
    Class push = NSClassFromString(@"UNPushNotificationTrigger");
    if (best && !best.request.trigger && best.request.content.userInfo[@"aps"] && [push respondsToSelector:@selector(triggerWithContentAvailable:mutableContent:)]
        && [notificationClass respondsToSelector:@selector(notificationWithRequest:date:)]) {
        UNNotificationRequest *r = [NSClassFromString(@"UNNotificationRequest") requestWithIdentifier:best.request.identifier content:best.request.content
                                                                                              trigger:[push triggerWithContentAvailable:NO mutableContent:NO]];
        best = [notificationClass notificationWithRequest:r date:best.date] ?: best;
    }
    return best;
}

// 等同于用户点了这条通知，交给 App 后由它自己跳到对应的聊天
- (id)responseForMessage {
    UNNotification *notification = [self originalNotification];
    if (!notification) return nil;
    return [NSClassFromString(@"UNNotificationResponse") responseWithNotification:notification actionIdentifier:@"com.apple.UNNotificationDefaultActionIdentifier"];
}
@end

%group Banner
%hook SBNotificationBannerDestination
- (void)presentableWillAppearAsBanner:(id)presentable {
    %orig;
    [XRSBannerController.shared bannerWillAppear:presentable destination:self];
}
- (void)presentableDidDisappearAsBanner:(id)presentable withReason:(id)reason {
    %orig;
    [XRSBannerController.shared bannerDidDisappear:presentable];
}
- (void)longLookWillPresentForNotificationViewController:(id)viewController {
    %orig;
    // 展开后可能正在用快捷回复，这时结束 App 会丢掉回复
    if (XRSBannerController.shared.bundleID) [XRSPrelaunch keepBundleID:XRSBannerController.shared.bundleID];
}
%end

// 白名单 App 的横幅长按让给小球，下拉展开不受影响
%hook NCNotificationShortLookViewController
- (BOOL)presentLongLookAnimated:(BOOL)animated trigger:(NSInteger)trigger completion:(id)completion {
    if ([XRSBannerController.shared owns:self]) {
        XRSDebugLog(@"[banner] expanding trigger=%ld", (long)trigger);
        [XRSBannerController.shared allowExpanding];
    }
    return %orig;
}
- (BOOL)clickPresentationInteractionManagerShouldAllowLongPressGesture:(id)manager {
    return [XRSBannerController.shared owns:self] ? NO : %orig;
}
- (BOOL)clickPresentationInteractionManager:(id)manager shouldBeginInteractionWithTouchAtLocation:(CGPoint)location {
    return [XRSBannerController.shared owns:self] ? NO : %orig;
}
%end
%end

void XRSBannerInit(void) {
    NSArray<NSArray<NSString *> *> *needed = @[
        @[@"SBNotificationBannerDestination", @"presentableWillAppearAsBanner:"],
        @[@"SBNotificationBannerDestination", @"presentableDidDisappearAsBanner:withReason:"],
        @[@"SBNotificationBannerDestination", @"longLookWillPresentForNotificationViewController:"],
        @[@"SBNotificationBannerDestination", @"_notificationViewControllerFromPresentable:"],
        @[@"SBNotificationBannerDestination", @"_cancelReplaceAndDismissTimers"],
        @[@"SBNotificationBannerDestination", @"_dismissPresentedBannerAnimated:reason:forceIfSticky:"],
        @[@"NCNotificationShortLookViewController", @"notificationRequest"],
        @[@"NCNotificationShortLookViewController", @"clickPresentationInteractionManagerShouldAllowLongPressGesture:"],
        @[@"NCNotificationShortLookViewController", @"clickPresentationInteractionManager:shouldBeginInteractionWithTouchAtLocation:"],
        @[@"NCNotificationShortLookViewController", @"presentLongLookAnimated:trigger:completion:"],
        @[@"NCNotificationRequest", @"sectionIdentifier"],
        @[@"NCNotificationRequest", @"userNotification"],
        @[@"UISNotificationResponseAction", @"initWithResponse:withHandler:"],
        @[@"SBApplication", @"processState"],
        @[@"FBScene", @"updateSettings:withTransitionContext:completion:"],
    ];
    for (NSArray<NSString *> *n in needed) {
        if (class_getInstanceMethod(NSClassFromString(n[0]), NSSelectorFromString(n[1]))) continue;
        XRSDebugLog(@"[banner] disabled, missing %@ %@", n[0], n[1]);
        return;
    }
    if (!class_getClassMethod(NSClassFromString(@"UNNotificationResponse"), @selector(responseWithNotification:actionIdentifier:))) return;
    %init(Banner);
}
