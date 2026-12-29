#import "XRSBootGuard.h"
#import "XRSGeometry.h"
#import "XRSPrefs.h"
#import "XRSPush.h"

static int gFailed, gTotal;
#define CHECK(cond) do { gTotal++; if (!(cond)) { gFailed++; printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); } } while (0)

int XRSTestReport(int *count);

int main(void) {
    gFailed += XRSTestReport(&gTotal);
    XRSBounds b = {{430, 932}, 67, 8};
    CHECK(XRSClampScale(0.1, 0.36, 0.62) == 0.36);
    CHECK(XRSClampScale(0.9, 0.36, 0.62) == 0.62);
    CHECK(XRSClampScale(0.5, 0.36, 0.62) == 0.5);
    CHECK(CGSizeEqualToSize(XRSCardSize(CGSizeMake(430, 634), 0.5), CGSizeMake(215, 317)));

    CGRect f = CGRectMake(224, 67, 198, 292);
    // 左角缩放时右边不动，右角缩放时左边不动
    CHECK(CGRectGetMaxX(XRSResizedFrame(f, CGSizeMake(160, 236), YES)) == CGRectGetMaxX(f));
    CHECK(XRSResizedFrame(f, CGSizeMake(160, 236), NO).origin.x == f.origin.x);
    CHECK(XRSResizedFrame(f, CGSizeMake(160, 236), YES).origin.y == f.origin.y);

    // 不能盖住灵动岛，也不能拖出底部
    CHECK(XRSDraggedFrame(CGRectOffset(f, 0, -500), b).origin.y == 67);
    CHECK(CGRectGetMaxY(XRSDraggedFrame(CGRectOffset(f, 0, 5000), b)) == 924);
    CHECK(XRSDraggedFrame(CGRectOffset(f, -50, 0), b).origin.x == 174);

    // 靠到较近的一边
    CHECK(XRSSettledFrame(CGRectMake(20, 300, 198, 292), b).origin.x == 8);
    CHECK(CGRectGetMaxX(XRSSettledFrame(CGRectMake(200, 300, 198, 292), b)) == 422);
    CHECK(XRSSettledFrame(CGRectMake(-150, 300, 198, 292), b).origin.x == 8);
    CHECK(CGRectGetMaxX(XRSSettledFrame(CGRectMake(400, 300, 198, 292), b)) == 422);
    // 比屏幕还高时贴着顶部，不会跑到灵动岛上
    CHECK(XRSSettledFrame(CGRectMake(20, 300, 198, 1200), b).origin.y == 67);

    // 悬浮键盘：默认底部居中，拖出边界会停在边上，换算回来是同一个位置
    XRSBounds kb = {{430, 916}, 67, 8};
    CGSize ps = CGSizeMake(300, 264);
    CGRect kf = XRSPanelFrame(ps, CGPointMake(0.5, 1), kb);
    CHECK(CGRectGetMidX(kf) == 215 && CGRectGetMaxY(kf) == 908);
    CHECK(XRSPanelFrame(ps, CGPointMake(0, 0), kb).origin.x == 8 && XRSPanelFrame(ps, CGPointMake(0, 0), kb).origin.y == 67);
    CGPoint out = XRSPanelPlace(CGRectMake(-90, 2000, 300, 264), kb);
    CHECK(out.x == 0 && out.y == 1);
    CGRect placed = XRSPanelFrame(ps, XRSPanelPlace(CGRectMake(50, 300, 300, 264), kb), kb);
    CHECK(fabs(placed.origin.x - 50) < 0.01 && fabs(placed.origin.y - 300) < 0.01);
    CHECK(XRSPanelPlace(CGRectMake(8, 67, 414, 841), kb).x == 0.5);

    // 小窗让开键盘
    CHECK(CGRectEqualToRect(XRSFrameAvoidingPanel(f, b, kf), f));
    CHECK(CGRectGetMaxY(XRSFrameAvoidingPanel(CGRectMake(8, 600, 198, 242), b, kf)) == 636);
    CHECK(XRSFrameAvoidingPanel(f, b, CGRectMake(65, 80, 300, 264)).origin.y == 352);
    CHECK(XRSFrameAvoidingPanel(CGRectMake(8, 300, 198, 500), b, CGRectMake(65, 500, 300, 264)).origin.y == 67);

    // 键盘接在小窗下沿：靠边时对齐同一边，中间时小窗仍在键盘宽度以内
    CGSize ks = CGSizeMake(301, 260);
    CGRect under = XRSFrameUnderCard(CGRectMake(8, 300, 198, 242), ks, b);
    CHECK(under.origin.x == 8 && under.origin.y == 542);
    CHECK(CGRectGetMaxX(XRSFrameUnderCard(CGRectMake(224, 300, 198, 242), ks, b)) == 422);
    under = XRSFrameUnderCard(CGRectMake(116, 300, 198, 242), ks, b);
    CHECK(CGRectGetMidX(under) == 215 && under.origin.x < 116 && CGRectGetMaxX(under) > 314);
    CHECK(XRSFrameUnderCard(CGRectMake(-60, 300, 198, 242), ks, b).origin.x == 8);
    CHECK(XRSFrameUnderCard(CGRectMake(8, 300, 414, 242), ks, b).origin.x == 64.5);

    // 键盘在时可放的区域到键盘上沿为止
    XRSBounds k = b;
    k.screen.height = 586;
    CHECK(CGRectGetMaxY(XRSSettledFrame(CGRectMake(20, 700, 198, 292), k)) == 578);
    CHECK(XRSContentHeightAboveKeyboard(634, 59, 586, 300) == 527);
    CHECK(XRSContentHeightAboveKeyboard(480, 59, 586, 300) == 480);
    // 按键盘上沿定好高度后，键盘弹出时不再变
    CHECK(XRSContentHeightAboveKeyboard(527, 59, 586, 300) == 527);
    CHECK(XRSContentHeightAboveKeyboard(634, 59, 320, 300) == 300);
    CHECK(XRSContentHeightAboveKeyboard(280, 59, 320, 300) == 280);

    // 连续崩溃保护
    BOOL off = YES;
    NSDictionary *boot = XRSBootStateStarting(nil, 1000, &off);
    CHECK(!off);
    boot = XRSBootStateStarting(XRSBootStateSettingWindowOpen(boot, YES), 1020, &off);
    CHECK(!off && ![boot[@"windowOpen"] boolValue]);
    NSDictionary *third = XRSBootStateStarting(XRSBootStateSettingWindowOpen(boot, YES), 1040, &off);
    CHECK(off && XRSBootStateIsDisabled(third) && [third[@"disabledWithWindow"] boolValue]);
    // 停用后一直保持，过多久、稳定运行都不会自己恢复
    XRSBootStateStarting(XRSBootStateStable(third), 99999, &off);
    CHECK(off);
    // 稳定运行过就重新计数
    XRSBootStateStarting(XRSBootStateStable(boot), 1040, &off);
    CHECK(!off);
    // 间隔太久的不算，系统时间被改过也不误判
    XRSBootStateStarting(boot, 1020 + 301, &off);
    CHECK(!off);
    XRSBootStateStarting(boot, 10, &off);
    CHECK(!off);
    // 状态被改坏
    XRSBootStateStarting((id)@"x", 5, &off);
    CHECK(!off);
    XRSBootStateStarting(@{@"starts": @5, @"disabledAt": @"y", @"windowOpen": @[]}, 5, &off);
    CHECK(!off);

    // 键盘大小的偏好：没设过、越界、类型不对
    XRSPrefs *kp = [XRSPrefs new];
    [kp setValuesForTesting:@{}];
    CHECK(kp.keyboardScale == kXRSKeyboardScaleDefault && kp.keyboardStyle == XRSKeyboardFloating);
    CHECK(kp.keyboardPlace.x == 0.5 && kp.keyboardPlace.y == 1);
    [kp setValuesForTesting:@{kXRSKeyboardScale: @3, kXRSKeyboardStyle: @2, kXRSKeyboardX: @-1, kXRSKeyboardY: @0.25}];
    CHECK(kp.keyboardScale == kXRSKeyboardScaleMax && kp.keyboardStyle == XRSKeyboardNative);
    CHECK(kp.keyboardPlace.x == 0 && kp.keyboardPlace.y == 0.25);
    [kp setValuesForTesting:@{kXRSKeyboardStyle: @9}];
    CHECK(kp.keyboardStyle == XRSKeyboardFloating);
    [kp setValuesForTesting:@{kXRSKeyboardScale: @"a"}];
    CHECK(kp.keyboardScale == kXRSKeyboardScaleDefault);

    // 往屏幕外推：靠边时不算，推出四成多或用力往外甩才关，往里甩不关
    CGRect rest = CGRectMake(267, 300, 155, 228);
    CHECK(XRSPushedOut(rest, b) == 0 && !XRSPushCloses(rest, 3000, b));
    CHECK(XRSPushedOut(CGRectOffset(rest, 30, 0), b) == 0);
    CHECK(!XRSPushCloses(CGRectOffset(rest, 60, 0), 0, b) && XRSPushCloses(CGRectOffset(rest, 76, 0), 0, b));
    CHECK(!XRSPushCloses(CGRectOffset(rest, 20, 0), 1200, b) && XRSPushCloses(CGRectOffset(rest, 20, 0), 1800, b));
    CHECK(!XRSPushCloses(CGRectOffset(rest, 20, 0), -1800, b) && !XRSPushCloses(CGRectOffset(rest, 10, 0), 1800, b));
    CHECK(XRSPushCloses(CGRectMake(-68, 300, 155, 228), 0, b) && XRSPushCloses(CGRectMake(-12, 300, 155, 228), -1800, b));

    // 放大：上边和靠着的一边不动，下面放不下就往上移
    CGRect high = CGRectMake(267, 67, 155, 236), low2 = CGRectMake(8, 680, 155, 236);
    CGPoint same = XRSGrownCenter(high, 0, b), grown = XRSGrownCenter(high, 0.3, b), lowGrown = XRSGrownCenter(low2, 0.3, b);
    CGFloat big = XRSGrownScale(high, 0.3, b);
    CHECK(fabs(same.x - 344.5) < 0.01 && fabs(same.y - 185) < 0.01 && XRSGrownScale(high, 0, b) == 1);
    CHECK(fabs(grown.x + 155 * big / 2 - 422) < 0.01 && fabs(grown.y - 236 * big / 2 - 67) < 0.01);
    CHECK(fabs(lowGrown.x - 155 * big / 2 - 8) < 0.01 && lowGrown.y + 236 * big / 2 <= b.screen.height - b.edge + 0.01);
    // 拉边：边跟着手指；往里推不变
    CGFloat pull = XRSGrowForPull(high, 60, NO, b), down = XRSGrowForPull(high, 60, YES, b);
    CHECK(fabs(155 * XRSGrownScale(high, pull, b) - 215) < 0.01 && fabs(236 * XRSGrownScale(high, down, b) - 296) < 0.01);
    CHECK(XRSGrowForPull(high, -30, NO, b) == 0);
    CHECK(XRSGrowForHold(0) == 0 && XRSGrowForHold(0.25) < kXRSGrowFull && XRSGrowForHold(0.4) > kXRSGrowFull);

    // 从横幅拖出来：刚按下不算，靠边才算，到了一侧后范围放宽
    CGPoint from = CGPointMake(40, 100);
    CHECK(XRSDropSideForPoint(from, from, XRSDropNone, b) == XRSDropNone);
    CHECK(XRSDropSideForPoint(CGPointMake(40, 300), from, XRSDropNone, b) == XRSDropLeft);
    CHECK(XRSDropSideForPoint(CGPointMake(400, 300), from, XRSDropNone, b) == XRSDropRight);
    CHECK(XRSDropSideForPoint(CGPointMake(215, 300), from, XRSDropNone, b) == XRSDropNone);
    CHECK(XRSDropSideForPoint(CGPointMake(130, 300), from, XRSDropNone, b) == XRSDropNone);
    CHECK(XRSDropSideForPoint(CGPointMake(130, 300), from, XRSDropLeft, b) == XRSDropLeft);
    // 平着拖到边上也算；按在边上没拖开、往上推都不算
    CGPoint low = CGPointMake(300, 98);
    CHECK(XRSDropSideForPoint(CGPointMake(380, 100), low, XRSDropNone, b) == XRSDropRight);
    CHECK(XRSDropSideForPoint(CGPointMake(400, 110), CGPointMake(390, 98), XRSDropNone, b) == XRSDropNone);
    CHECK(XRSDropSideForPoint(CGPointMake(390, 40), CGPointMake(390, 98), XRSDropNone, b) == XRSDropNone);
    // 往边上甩，没到边就松手也算；慢慢停在中间不算；已经在边上往回甩也不算
    CHECK(XRSDropSideForRelease(CGPointMake(260, 200), CGPointMake(900, 200), from, XRSDropNone, b) == XRSDropRight);
    CHECK(XRSDropSideForRelease(CGPointMake(170, 200), CGPointMake(-900, 200), from, XRSDropNone, b) == XRSDropLeft);
    CHECK(XRSDropSideForRelease(CGPointMake(260, 200), CGPointMake(100, 0), from, XRSDropNone, b) == XRSDropNone);
    CHECK(XRSDropSideForRelease(CGPointMake(350, 200), CGPointMake(-900, 0), from, XRSDropRight, b) == XRSDropNone);
    CHECK(XRSCollapseForDrag(from, from) == 0 && XRSCollapseForDrag(CGPointMake(40, 400), from) == 1);
    CGSize ws = CGSizeMake(155, 228);
    CHECK(CGRectEqualToRect(XRSDropWindowFrame(XRSDropLeft, 400, ws, b), CGRectMake(8, 286, 155, 228)));
    CHECK(CGRectGetMaxX(XRSDropWindowFrame(XRSDropRight, 400, ws, b)) == 422);
    CHECK(XRSDropWindowFrame(XRSDropRight, 80, ws, b).origin.y == b.top);
    CHECK(CGRectGetMaxY(XRSDropWindowFrame(XRSDropRight, 930, ws, b)) == 924);

    // 偏好：空、越界、类型不对时都有可用的值
    XRSPrefs *p = [XRSPrefs new];
    [p setValuesForTesting:@{}];
    CHECK(p.enabled && !p.dragResize);
    CHECK(p.bannerBall && p.prelaunch && p.apps.count == 0);
    CHECK(XRSVersionNewer(@"v0.2.0", @"0.0.1") && XRSVersionNewer(@"0.10", @"0.9.9") && XRSVersionNewer(@"1.0.1", @"1.0"));
    CHECK(!XRSVersionNewer(@"v0.2.0", @"0.2") && !XRSVersionNewer(@"0.2.0", @"0.2.0-1+debug") && !XRSVersionNewer(@"0.1.9", @"0.2"));
    CHECK(p.frameRate == 0);
    // 手势默认单选，关闭和全屏各一种；打开多选后按各自的开关
    CHECK(!p.multiGestures && p.pushClose && !p.doubleTapClose && p.pullFull && !p.holdFull);
    [p setValuesForTesting:@{kXRSCloseGesture: @1, kXRSFullGesture: @1, kXRSPullFull: @YES}];
    CHECK(!p.pushClose && p.doubleTapClose && !p.pullFull && p.holdFull);
    [p setValuesForTesting:@{kXRSMultiGestures: @YES, kXRSFullGesture: @1, kXRSDoubleTapClose: @NO}];
    CHECK(p.pushClose && !p.doubleTapClose && p.pullFull && p.holdFull);
    [p setValuesForTesting:@{kXRSFrameRate: @60}];
    CHECK(p.frameRate == 60);
    [p setValuesForTesting:@{kXRSFrameRate: @120}];
    CHECK(p.frameRate == 120);
    [p setValuesForTesting:@{kXRSFrameRate: @90}];
    CHECK(p.frameRate == 0);
    [p setValuesForTesting:@{}];
    [p setValuesForTesting:@{kXRSEnabled: @NO, kXRSBannerBall: @YES, kXRSApps: @"x"}];
    CHECK(!p.bannerBall && p.apps.count == 0);      // 总开关关掉时，横幅功能也关
    [p setValuesForTesting:@{}];
    CHECK(p.defaultScale == kXRSScaleDefault && p.heightRatio == kXRSHeightDefault);
    CHECK([p scaleForBundleID:@"a"] == kXRSScaleDefault);
    [p setValuesForTesting:@{kXRSEnabled: @NO, kXRSDefaultScale: @9, kXRSHeightRatio: @"x", kXRSCustomSize: @YES, kXRSDragResize: @YES, kXRSScales: @{@"a": @0.5, @"b": @0.01, @"c": @"x"}}];
    CHECK(!p.enabled);
    CHECK(p.defaultScale == kXRSScaleMax && p.heightRatio == kXRSHeightDefault);
    CHECK([p scaleForBundleID:@"a"] == 0.5);
    CHECK([p scaleForBundleID:@"b"] == kXRSScaleMin);
    CHECK([p scaleForBundleID:@"c"] == kXRSScaleMax);
    CHECK([[p scalesBySettingScale:0.4 forBundleID:@"d"] count] == 4);
    // 关掉拖角缩放后，旧记录不再生效，也不再写新的
    [p setValuesForTesting:@{kXRSCustomSize: @YES, kXRSDragResize: @NO, kXRSScales: @{@"a": @0.5}}];
    CHECK([p scaleForBundleID:@"a"] == kXRSScaleDefault);
    CHECK([p scalesBySettingScale:0.4 forBundleID:@"a"] == nil);
    // 没开自定义时只有固定档位，拖角、高度和滑块留下的数值都不生效
    [p setValuesForTesting:@{kXRSDragResize: @YES, kXRSDefaultScale: @0.43, kXRSHeightRatio: @0.9, kXRSScales: @{@"a": @0.5}}];
    CHECK(!p.dragResize && p.heightRatio == kXRSHeightDefault);
    CHECK(p.defaultScale == 0.46 && [p scaleForBundleID:@"a"] == 0.46);
    [p setValuesForTesting:@{kXRSCustomSize: @YES, kXRSDefaultScale: @0.43, kXRSHeightRatio: @0.9}];
    CHECK(p.defaultScale == 0.43 && p.heightRatio == 0.9);
    // 固定比例是整屏的形状，高度的设置只对「随大小变化」有用
    CHECK(!p.customHeight && fabs(p.shownRatio - 0.937) < 0.001);
    [p setValuesForTesting:@{kXRSCustomSize: @YES, kXRSFitContent: @1, kXRSHeightRatio: @0.9}];
    CHECK(p.customHeight && p.shownRatio == 0.9);

    [p setValuesForTesting:@{kXRSCloseGesture: @2, kXRSFullGesture: @2}];
    CHECK(p.pushClose && !p.doubleTapClose && p.pullFull && !p.holdFull);
    // 主动打开：默认只有按住底部，允许多个手势后各自开关
    [p setValuesForTesting:@{}];
    CHECK(p.holdBottom && !p.holdTime && p.iconMenu && p.recentApps.count == 0 && p.pickStyle == XRSPickPanel && p.pickTheme == 0 && p.timeRow);
    [p setValuesForTesting:@{kXRSOpenGesture: @1, kXRSTimeLayout: @0, kXRSRecentApps: @"x"}];
    CHECK(!p.holdBottom && p.holdTime && p.iconMenu && !p.timeRow && p.recentApps.count == 0);
    [p setValuesForTesting:@{kXRSIconMenu: @NO, kXRSPickStyle: @1, kXRSPickTheme: @2}];
    CHECK(p.holdBottom && !p.holdTime && !p.iconMenu && p.pickStyle == XRSPickSingle && p.pickTheme == 2);
    [p setValuesForTesting:@{kXRSOpenGesture: @7, kXRSPickStyle: @9, kXRSPickTheme: @4}];
    CHECK(p.holdBottom && p.pickStyle == XRSPickPanel && p.pickTheme == 0);
    [p setValuesForTesting:@{kXRSMultiGestures: @YES, kXRSHoldBottom: @NO}];
    CHECK(!p.holdBottom && p.holdTime && p.iconMenu);
    [p setValuesForTesting:@{kXRSEnabled: @NO, kXRSMultiGestures: @YES}];
    CHECK(!p.holdBottom && !p.holdTime && !p.iconMenu);
    NSArray *apps = @[@"a", @"b", @"c"];
    CHECK([XRSAppsRecentFirst(apps, @[]) isEqual:apps]);
    CHECK([XRSAppsRecentFirst(apps, @[@"x", @"c", @"b"]) isEqual:(@[@"c", @"a", @"b"])]);
    // 四档：迷你和小已经到最窄，中间一档多一些，大是整屏宽度
    CHECK(XRSLayoutWidth(0.30, 430) == 320 && XRSLayoutWidth(0.36, 430) == 320 && XRSLayoutWidth(0.46, 430) == 353 && XRSLayoutWidth(0.56, 430) == 430 && XRSLayoutWidth(0.62, 430) == 430);
    [p setValuesForTesting:@{}];
    CHECK(!p.fitContent);
    [p setValuesForTesting:@{kXRSFitContent: @1}];
    CHECK(p.fitContent);
    CHECK(XRSLayoutWidth(0.36, 375) == 320 && XRSLayoutWidth(0.36, 320) == 320);
    // 图标排列：第一个在手指处，其余由近到远
    CHECK(XRSPickHome(5, 215, 430, 46) == 2 && [XRSPickOrder(@[@0, @1, @2, @3, @4], 2) isEqual:(@[@4, @2, @0, @1, @3])]);
    CHECK(XRSPickHome(2, 215, 430, 46) == 0 && [XRSPickOrder(@[@0, @1], 0) isEqual:(@[@0, @1])]);
    CHECK(XRSPickHome(4, 75, 430, 46) == 0 && [XRSPickOrder(@[@0, @1, @2, @3], 0) isEqual:(@[@0, @1, @2, @3])]);
    // 底部横排，任意按下的位置、数量和手指位置，图标都在屏幕里、不重叠、顺序不乱
    BOOL good = YES;
    for (int x = 138; x <= 292; x++) for (int n = 1; n <= 8; n++) {
        NSInteger count = XRSPickCount(n, x, 430);
        CGFloat step = XRSPickStep(count, x, 430);
        NSInteger home = XRSPickHome(count, x, 430, step);
        if (count < 1 || count > n || home < 0 || home >= count) good = NO;
        // 每一格手指都够得到，整排连同底板都在屏幕里
        if (x - home * step < 0 && home > 0) good = NO;
        if (x + (count - 1 - home) * step > 430) good = NO;
        if (count < MIN(n, kXRSPickMax)) good = NO;
        if (XRSPickWidth(count) * XRSPickFit(count, 430) > 430 - kXRSPickEdge * 2 + 0.01) good = NO;
    }
    CHECK(good);
    // 时间那边：不管按在哪，按下时是第一格，往前不倒退、不跳，追上后手指在哪格就是哪格
    good = YES;
    for (int start = 10; start <= 147; start++) {
        if (XRSPickPointed(start, start, 48.5, 64.5) > 0.001) good = NO;
        CGFloat last = -1;
        for (int x = start; x <= 420; x++) {
            CGFloat f = MAX(0, XRSPickPointed(x, start, 48.5, 64.5));
            if (f < last || (last >= 0 && f - last > 0.05)) good = NO;
            if (x > 48.5 + 64.5 * 4 && fabs(f - (x - 48.5) / 64.5) > 0.001) good = NO;
            last = f;
        }
    }
    CHECK(good);
    // 平时手指和图标走得一样远
    CHECK(XRSPickStep(2, 215, 430) == XRSPickLook.icon + XRSPickLook.gap && XRSPickStep(4, 215, 430) == XRSPickLook.icon + XRSPickLook.gap);
    CHECK(XRSPickFit(1, 430) == 1 && XRSPickFit(4, 430) == 1 && XRSPickFit(5, 430) > 0.9 && XRSPickFit(7, 430) > 0.65);
    CHECK(XRSPickIndex(0.52, 0) == 0 && XRSPickIndex(0.58, 0) == 1 && XRSPickIndex(0.48, 1) == 1 && XRSPickIndex(1.3, -1) == 1);
    // 吸力：停在图标上时不动，过中线时连续，靠近图标时比手指更靠近
    CHECK(XRSPickMagnet(2, 1.6) == 2 && fabs(XRSPickMagnet(0.4999, 1.6) - XRSPickMagnet(0.5001, 1.6)) < 0.001);
    CHECK(XRSPickMagnet(1.2, 1.6) > 1 && XRSPickMagnet(1.2, 1.6) < 1.2 && fabs(XRSPickMagnet(0.8, 1.6) - 1) < 0.2 && fabs(XRSPickMagnet(1.3, 1) - 1.3) < 1e-9);
    CGSize screen = {430, 932};
    CGRect bar = {{138.5, 919}, {153, 5}};
#define SPOT(x, y) XRSHoldSpotAt(CGPointMake(x, y), screen, bar)
    CHECK(SPOT(215, 925) == XRSHoldBottom && SPOT(215, 896) == XRSHoldBottom && SPOT(120, 921) == XRSHoldBottom && SPOT(310, 921) == XRSHoldBottom);
    CHECK(SPOT(215, 890) == XRSHoldNowhere && SPOT(60, 925) == XRSHoldNowhere && SPOT(370, 925) == XRSHoldNowhere);
    CHECK(SPOT(75, 32) == XRSHoldTime);
    CHECK(SPOT(215, 32) == XRSHoldNowhere && SPOT(360, 32) == XRSHoldNowhere && SPOT(75, 70) == XRSHoldNowhere);

    // 内容被顶走
    uint8_t px[4 * 3 * 4] = {0};        // 3 点宽、4 行，只有第 2 行有明暗
    px[1 * 12 + 1] = 200;
    px[2 * 12 + 1] = 20;                // 差得不够多
    CHECK(XRSBusyRows(px, 3, 4, 12) == 1);
    CHECK(XRSJudgePush(200, 195, 400) == XRSPushKept && XRSJudgePush(200, 20, 400) == XRSPushLost && XRSJudgePush(200, 100, 400) == XRSPushUnsure);
    CHECK(XRSJudgePush(30, 0, 400) == XRSPushUnsure && XRSJudgePush(-1, 5, 400) == XRSPushUnsure && XRSJudgePush(200, -1, 400) == XRSPushUnsure && XRSJudgePush(0, 0, 0) == XRSPushUnsure);
    CHECK(XRSNextPlace(XRSPlaceNew, XRSPushKept) == XRSPlaceBelow && XRSNextPlace(XRSPlaceNew, XRSPushLost) == XRSPlaceTryAbove && XRSNextPlace(XRSPlaceNew, XRSPushUnsure) == XRSPlaceNew);
    CHECK(XRSNextPlace(XRSPlaceTryAbove, XRSPushKept) == XRSPlaceAbove && XRSNextPlace(XRSPlaceTryAbove, XRSPushLost) == XRSPlaceBelow);
    CHECK(XRSNextPlace(XRSPlaceBelow, XRSPushLost) == XRSPlaceBelow && XRSNextPlace(XRSPlaceAbove, XRSPushLost) == XRSPlaceAbove);
    [XRSPrefs.shared setValuesForTesting:@{kXRSPlaces: @{@"a": @3, @"b": @"x", @"c": @9}}];
    CHECK([XRSPrefs.shared placeForBundleID:@"a"] == XRSPlaceAbove && [XRSPrefs.shared placeForBundleID:@"b"] == XRSPlaceNew && [XRSPrefs.shared placeForBundleID:@"c"] == XRSPlaceNew);
    CHECK([XRSPrefs.shared placeForBundleID:@"com.tencent.mqq"] == XRSPlaceBelow && [XRSPrefs.shared placeForBundleID:nil] == XRSPlaceNew);

    printf("%d checks, %d failed\n", gTotal, gFailed);
    return gFailed ? 1 : 0;
}
