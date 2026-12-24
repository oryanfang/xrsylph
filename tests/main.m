#import "XRSGeometry.h"
#import "XRSPrefs.h"

static int gFailed, gTotal;
#define CHECK(cond) do { gTotal++; if (!(cond)) { gFailed++; printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); } } while (0)

int main(void) {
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

    // 键盘
    CHECK(CGRectEqualToRect(XRSFrameAvoidingKeyboard(f, b, 596), f));
    CHECK(CGRectGetMaxY(XRSFrameAvoidingKeyboard(CGRectMake(8, 600, 198, 292), b, 596)) == 588);
    CHECK(XRSFrameAvoidingKeyboard(CGRectMake(8, 600, 198, 700), b, 596).origin.y == 67);

    // 放下区域：横幅那一带不算，中间不算
    CHECK(XRSDropSideForPoint(CGPointMake(30, 120), b) == XRSDropNone);
    CHECK(XRSDropSideForPoint(CGPointMake(30, 400), b) == XRSDropLeft);
    CHECK(XRSDropSideForPoint(CGPointMake(400, 400), b) == XRSDropRight);
    CHECK(XRSDropSideForPoint(CGPointMake(215, 400), b) == XRSDropNone);
    CHECK(CGRectContainsPoint(XRSDropZoneFrame(XRSDropLeft, b), CGPointMake(30, 400)));
    CHECK(CGRectGetMaxX(XRSDropZoneFrame(XRSDropRight, b)) == 422);
    CHECK(CGRectIsNull(XRSDropZoneFrame(XRSDropNone, b)));

    // 偏好：空、越界、类型不对时都有可用的值
    XRSPrefs *p = [XRSPrefs new];
    [p setValuesForTesting:@{}];
    CHECK(p.enabled && p.rememberScale);
    CHECK(!p.bannerBall && p.prelaunch && p.apps.count == 0);
    [p setValuesForTesting:@{kXRSEnabled: @NO, kXRSBannerBall: @YES, kXRSApps: @"x"}];
    CHECK(!p.bannerBall && p.apps.count == 0);      // 总开关关掉时，横幅功能也关
    [p setValuesForTesting:@{}];
    CHECK(p.defaultScale == kXRSScaleDefault && p.heightRatio == kXRSHeightDefault);
    CHECK([p scaleForBundleID:@"a"] == kXRSScaleDefault);
    [p setValuesForTesting:@{kXRSEnabled: @NO, kXRSDefaultScale: @9, kXRSHeightRatio: @"x", kXRSScales: @{@"a": @0.5, @"b": @0.01, @"c": @"x"}}];
    CHECK(!p.enabled);
    CHECK(p.defaultScale == kXRSScaleMax && p.heightRatio == kXRSHeightDefault);
    CHECK([p scaleForBundleID:@"a"] == 0.5);
    CHECK([p scaleForBundleID:@"b"] == kXRSScaleMin);
    CHECK([p scaleForBundleID:@"c"] == kXRSScaleMax);
    CHECK([[p scalesBySettingScale:0.4 forBundleID:@"d"] count] == 4);
    // 关掉「记住大小」后，旧记录不再生效，也不再写新的
    [p setValuesForTesting:@{kXRSRememberScale: @NO, kXRSScales: @{@"a": @0.5}}];
    CHECK([p scaleForBundleID:@"a"] == kXRSScaleDefault);
    CHECK([p scalesBySettingScale:0.4 forBundleID:@"a"] == nil);

    printf("%d checks, %d failed\n", gTotal, gFailed);
    return gFailed ? 1 : 0;
}
