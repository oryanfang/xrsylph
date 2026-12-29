// 偏好读取。只用 CoreFoundation / Foundation，Mac 上可以跑单元测试。
// reload 时整体换一份不可变字典，读的时候不加锁。
#pragma once
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#define XRS_DOMAIN @"com.xyrith.xrsylph"
#define XRS_PREFS_CHANGED "com.xyrith.xrsylph/prefschanged"
#define XRS_TRY_BANNER "com.xyrith.xrsylph/try"        // 设置页点了「试一试」

// 键名和 Prefs/make_plists.py 保持一致
#define kXRSEnabled @"enabled"
#define kXRSDefaultScale @"defaultScale"
#define kXRSHeightRatio @"heightRatio"
#define kXRSCustomSize @"customSize"        // 关闭时只能用固定档位，滑块、高度和拖角缩放都不生效
#define kXRSDragResize @"dragResize"        // 拖角缩放，打开后每个应用分别记住大小
#define kXRSScales @"scales"                // { 包名: 大小 }，拖角缩放后记下的
#define kXRSKeyboardStyle @"keyboardStyle"  // XRSKeyboardStyle
#define kXRSKeyboardScale @"keyboardScale"  // 悬浮和拼接共用
#define kXRSKeyboardX @"keyboardX"          // 悬浮键盘的位置，见 XRSPanelFrame
#define kXRSKeyboardY @"keyboardY"
#define kXRSBoot @"boot"                    // 连续崩溃保护的状态，见 XRSBootGuard
#define kXRSBannerBall @"bannerBall"        // 长按横幅拖出小窗，默认开；只对名单里的应用生效，名单默认为空
#define kXRSPrelaunch @"prelaunch"          // 来消息时提前在后台启动，默认开；只在长按横幅功能打开时生效
#define kXRSMultiGestures @"multiGestures"  // 默认每类手势只选一种，打开后可以同时用几种
#define kXRSCloseGesture @"closeGesture"    // 单选：0 推出屏幕侧边，1 双击标题栏
#define kXRSFullGesture @"fullGesture"      // 单选：0 拉动边缘，1 按住标题栏
#define kXRSOpenGesture @"openGesture"      // 单选：0 按住屏幕底部，1 按住时间
#define kXRSPushClose @"pushClose"          // 以下是多选时各自的开关
#define kXRSDoubleTapClose @"doubleTapClose"
#define kXRSPullFull @"pullFull"
#define kXRSHoldFull @"holdFull"
#define kXRSHoldBottom @"holdBottom"        // 按住屏幕底部选应用打开
#define kXRSHoldTime @"holdTime"            // 按住时间，同上
#define kXRSPickStyle @"pickStyle"          // XRSPickStyle
#define kXRSPickTheme @"pickTheme"          // 0 跟随系统，1 浅色，2 深色，数值和 UIUserInterfaceStyle 一致
#define kXRSTimeLayout @"timeLayout"        // 时间那边的排列：0 竖排，1 横排
#define kXRSFitContent @"fitContent"        // 默认始终按屏幕宽度排版，只缩放；打开后小窗越大内容越多
#define kXRSRecentApps @"recentApps"        // 开过小窗的应用，新的在前
#define kXRSIconMenu @"iconMenu"            // 长按图标的菜单里加「小窗打开」
#define kXRSPlaces @"places"                // { 包名: XRSPlace }，打字时试出来的位置
#define kXRSFrameRate @"frameRate"          // 拖动和动画的刷新率，60 或 120；没选过时看屏幕支持多少
#define kXRSApps @"apps"                    // 白名单，包名数组
#define kXRSLanguage @"prefsLanguage"       // 0 跟随系统，1 中文，2 英文

static const CGFloat kXRSScaleMin = 0.30, kXRSScaleMax = 0.62, kXRSScaleDefault = 0.36;
static const CGFloat kXRSHeightMin = 0.5, kXRSHeightMax = 0.9, kXRSHeightDefault = 0.68;
static const CGFloat kXRSKeyboardScaleMin = 0.55, kXRSKeyboardScaleMax = 0.95, kXRSKeyboardScaleDefault = 0.7;

typedef NS_ENUM(NSInteger, XRSKeyboardStyle) {
    XRSKeyboardFloating,    // 缩小，默认在屏幕底部居中，可以拖动
    XRSKeyboardAttached,    // 接在小窗下沿，跟着小窗移动
    XRSKeyboardNative,      // 系统大小，固定在屏幕底部
};

// 按住后图标出现的样子
typedef NS_ENUM(NSInteger, XRSPickStyle) {
    XRSPickPanel,           // 一块底板，选中的后面有浅色底跟着滑
    XRSPickSingle,          // 一次只显示一个，滑动时换成下一个
};

@interface XRSPrefs : NSObject
@property (class, nonatomic, readonly) XRSPrefs *shared;
@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) NSDictionary *bootState;
@property (nonatomic, readonly) BOOL customSize;
@property (nonatomic, readonly) BOOL dragResize;
@property (nonatomic, readonly) CGFloat defaultScale;
@property (nonatomic, readonly) CGFloat heightRatio;       // 只在 fitContent 时有用，固定比例总是整屏的形状
@property (nonatomic, readonly) CGFloat shownRatio;        // 示意图用：小窗的高度，缩小前占屏幕多少
@property (nonatomic, readonly) BOOL customHeight;         // 能不能自己调高度
@property (nonatomic, readonly) NSInteger language;
@property (nonatomic, readonly) BOOL chinese;       // 已经算上「跟随系统」
@property (nonatomic, readonly) BOOL holdBottom;
@property (nonatomic, readonly) BOOL holdTime;
@property (nonatomic, readonly) XRSPickStyle pickStyle;
@property (nonatomic, readonly) NSInteger pickTheme;
@property (nonatomic, readonly) BOOL timeRow;
@property (nonatomic, readonly) BOOL fitContent;
@property (nonatomic, readonly) NSArray<NSString *> *recentApps;
@property (nonatomic, readonly) BOOL iconMenu;
@property (nonatomic, readonly) XRSKeyboardStyle keyboardStyle;
@property (nonatomic, readonly) CGFloat keyboardScale;
@property (nonatomic, readonly) CGPoint keyboardPlace;
@property (nonatomic, readonly) BOOL bannerBall;
@property (nonatomic, readonly) BOOL prelaunch;
@property (nonatomic, readonly) NSInteger frameRate;       // 0 表示没选过
@property (nonatomic, readonly) BOOL multiGestures;
// 单选和多选都已经算进去，直接用
@property (nonatomic, readonly) BOOL pushClose;
@property (nonatomic, readonly) BOOL pullFull;
@property (nonatomic, readonly) BOOL holdFull;
@property (nonatomic, readonly) BOOL doubleTapClose;
@property (nonatomic, readonly) NSArray<NSString *> *apps;
- (void)reload;
// 打开拖角缩放时，记住过的大小优先；否则都用设置里的大小
- (CGFloat)scaleForBundleID:(NSString *)bundleID;
// 返回记下新大小之后的 scales；没开拖角缩放时返回 nil
- (NSDictionary *)scalesBySettingScale:(CGFloat)scale forBundleID:(NSString *)bundleID;
- (NSInteger)placeForBundleID:(NSString *)bundleID;        // XRSPlace
- (void)savePlace:(NSInteger)place forBundleID:(NSString *)bundleID;
- (void)setValuesForTesting:(NSDictionary *)values;
@end

// 写入并立即同步。value 为 nil 时删除。notify 为 YES 时通知 SpringBoard 重新读取
void XRSWritePref(NSString *key, id value, BOOL notify);
void XRSResetAllPrefs(void);

// 上次用过的一个排最前，其余保持原来的顺序：位置固定，用久了能凭手感滑到
NSArray<NSString *> *XRSAppsRecentFirst(NSArray<NSString *> *apps, NSArray<NSString *> *recent);

// latest 是否比 installed 新。按数字逐段比较，忽略开头的 v 和「-」「+」之后的后缀
BOOL XRSVersionNewer(NSString *latest, NSString *installed);
