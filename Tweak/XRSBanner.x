#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import "XRSDragCard.h"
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

static XRSBounds XRSCardBounds(void) { return (XRSBounds){UIScreen.mainScreen.bounds.size, kXRSWindowTop, kXRSWindowEdge}; }

// 卡片长成小窗的大小后才露出小窗，小窗搭好后卡片才淡掉，两边谁先好都不会闪
static void XRSOpenFromCard(XRSDragCard *card, NSString *bundleID, id response) {
    XRSWindowController *window = XRSWindowController.shared;
    CGRect frame = XRSDropWindowFrame(card.side, card.finger.y, [window openSizeForBundleID:bundleID], XRSCardBounds());
    [card growInto:frame then:^{ [window reveal]; }];
    [window openBundleID:bundleID frame:frame response:response ready:^{ [card windowReady]; }];
}

@interface XRSBannerController : NSObject
@property (nonatomic, weak) SBNotificationBannerDestination *destination;
@property (nonatomic, weak) id presentable;
@property (nonatomic, weak) NCNotificationShortLookViewController *viewController;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, weak) XRSPressRecognizer *pressGesture;
@property (nonatomic) BOOL expanding;       // 系统正在展开这条通知
@property (nonatomic, strong) XRSDragCard *card;
@property (nonatomic, strong) XRSDragCard *returning;   // 松手后正在变回横幅
@property (nonatomic) NSUInteger dragCount;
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
    if (!prefs.bannerBall || self.card) return;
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
    press.touching = ^(BOOL down) { [weakSelf touching:down view:weakVC.viewIfLoaded owned:[weakSelf owns:weakVC]]; };
    [vc.view addGestureRecognizer:press];
    self.pressGesture = press;
    XRSDebugLog(@"[banner] ready %@", bundleID);
}

- (void)bannerDidDisappear:(id)presentable {
    // 同一个 App 的新横幅会替换旧的，只有最后一条消失才算结束
    if (!presentable || presentable != self.presentable) return;
    if (self.card) {
        [self.card fadeAway];
        self.card = nil;
    }
    [self.returning fadeAway];
    self.returning = nil;
    [XRSPrelaunch finishBundleID:self.bundleID];
    self.presentable = nil;
    self.viewController = nil;
    self.bundleID = nil;
}

// 这条横幅的长按归插件。打不开小窗、或系统正在展开通知时都还给系统
- (BOOL)owns:(id)viewController {
    return viewController && viewController == self.viewController && !self.expanding && ![XRSWindowController.shared blockReasonFor:self.bundleID];
}

// 按住时横幅先轻轻压下去，长按成立后卡片从这个大小浮起来。稍等一下再开始，轻点和下拉时看不到
- (void)touching:(BOOL)down view:(UIView *)view owned:(BOOL)owned {
    if (down && !owned) return;
    [UIView animateWithDuration:down ? 0.25 : 0.2 delay:down ? 0.1 : 0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut animations:^{
        view.transform = down ? CGAffineTransformMakeScale(kXRSCardPressed, kXRSCardPressed) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)press:(XRSPressPhase)phase at:(CGPoint)point view:(UIView *)view {
    switch (phase) {
        case XRSPressBegan: {
            XRSDebugLog(@"[banner] card %@", self.bundleID);
            self.dragCount++;
            [self.returning fadeAway];      // 上一次还在弹回来的途中又按下了
            self.returning = nil;
            view.alpha = 1;                 // 截图要用正常显示的横幅
            self.card = [[XRSDragCard alloc] initWithBundleID:self.bundleID windowScene:XRSWindowController.shared.windowScene
                                                       bounds:XRSCardBounds() banner:view from:point];
            // 横幅只变透明、不移走：手势挂在它上面，移走后拖动会中断
            [self.destination _cancelReplaceAndDismissTimers];
            [view.layer removeAllAnimations];
            view.transform = CGAffineTransformIdentity;
            view.alpha = 0;                 // 卡片这时和横幅一模一样，直接换上
            break;
        }
        case XRSPressMoved:
            [self.card moveTo:point];
            break;
        case XRSPressEnded:
            if (!self.card) return;
            [self.card moveTo:point];
            [self endDragDropped:self.card.side != XRSDropNone];
            break;
        case XRSPressCancelled:
            if (self.card) [self endDragDropped:NO];
            break;
    }
}

// 下拉展开和长按共用系统的一个判断。展开期间放行，不然下拉也会被挡住
- (void)allowExpanding {
    self.expanding = YES;
    self.dragCount++;       // 取消拖动后排好的收起作废，不然会把正在回复的展开通知关掉
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ self.expanding = NO; });
}

- (void)endDragDropped:(BOOL)dropped {
    XRSDragCard *card = self.card;
    self.card = nil;
    XRSDebugLog(@"[banner] drop %@ side=%ld", self.bundleID, (long)(dropped ? card.side : XRSDropNone));
    UIView *view = self.viewController.viewIfLoaded;
    if (dropped) {
        [XRSPrelaunch keepBundleID:self.bundleID];
        XRSOpenFromCard(card, self.bundleID, [self responseForMessage]);
        // 横幅照常收起，通知留在通知中心
        [self dismissBannerAnimated:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ view.alpha = 1; });
        return;
    }
    // 取消后变回横幅，停一会儿再收起，这期间还能再按一次
    self.returning = card;
    [card returnThen:^{
        view.alpha = 1;
        self.returning = nil;
    }];
    NSUInteger count = self.dragCount;
    id presentable = self.presentable;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (count == self.dragCount && !self.expanding && presentable && presentable == self.presentable) [self dismissBannerAnimated:YES];
    });
}

- (void)dismissBannerAnimated:(BOOL)animated { [self.destination _dismissPresentedBannerAnimated:animated reason:@"xrsylph" forceIfSticky:YES]; }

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

// 白名单 App 的横幅长按让给拖出小窗，下拉展开不受影响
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

#if XRS_DEBUG
// 不用真的来消息，按固定路线拖一次：left / right 拖到那一侧，out 在中间松手
void XRSBannerDebugDrag(NSString *bundleID, NSString *where) {
    XRSWindowController *window = XRSWindowController.shared;
    CGFloat width = UIScreen.mainScreen.bounds.size.width;
    CGPoint from = CGPointMake(width / 2, 98), to = CGPointMake([where isEqualToString:@"left"] ? 40 : [where isEqualToString:@"right"] ? width - 40 : width / 2, 360);
    XRSDragCard *card = [[XRSDragCard alloc] initWithBundleID:bundleID windowScene:window.windowScene bounds:XRSCardBounds() banner:nil from:from];
    for (int i = 0; i <= 100; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.3 + i * 0.008) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [card moveTo:CGPointMake(from.x + (to.x - from.x) * i / 100, from.y + (to.y - from.y) * i / 100)];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XRSDebugLog(@"[banner] debug drop side=%ld", (long)card.side);
        if (card.side != XRSDropNone) XRSOpenFromCard(card, bundleID, nil);
        else [card returnThen:^{ XRSDebugLog(@"[banner] debug returned %d", card != nil); }];
    });
}
#endif
