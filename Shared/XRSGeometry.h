// 小窗位置和大小的计算。不依赖 UIKit，Mac 上可以跑单元测试。
#pragma once
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef struct {
    CGSize screen;
    CGFloat top;        // 小窗最高能到的位置，在灵动岛下方
    CGFloat edge;       // 和屏幕边缘的距离
} XRSBounds;

// 小窗能放的范围：上面让开灵动岛，四周和屏幕边缘留一点距离
static const CGFloat kXRSWindowTop = 59 + 8, kXRSWindowEdge = 8;

CGFloat XRSClampScale(CGFloat scale, CGFloat min, CGFloat max);
CGSize XRSCardSize(CGSize content, CGFloat scale);
// 小窗占屏幕宽度的 scale 时，App 按多宽排版：缩小的程度固定，宽度随小窗变。
// iPhone App 最窄适配到 320，再小就只能继续缩小；最宽到屏幕宽度
CGFloat XRSLayoutWidth(CGFloat scale, CGFloat screenWidth);
// 拖底部的角缩放：对面的上角不动
CGRect XRSResizedFrame(CGRect old, CGSize size, BOOL leftHandle);
// 只限制上下，左右跟手
CGRect XRSDraggedFrame(CGRect f, XRSBounds b);
// 松手后靠到较近的一边
CGRect XRSSettledFrame(CGRect f, XRSBounds b);
// 小窗往屏幕外推了多少：0 还没推，1 推到底。推一点点不算，平时靠边时难免会超出一些
CGFloat XRSPushedOut(CGRect f, XRSBounds b);
// 松手时要不要关闭：推得够远，或者已经有一部分出了屏幕并且用力往外甩
BOOL XRSPushCloses(CGRect f, CGFloat velocityX, XRSBounds b);
// 小窗放大的程度：0 是原来的大小，1 是整屏宽。到 kXRSGrowFull 松手就全屏
static const CGFloat kXRSGrowFull = 0.22;
CGFloat XRSGrownScale(CGRect f, CGFloat grow, XRSBounds b);
// 放大后的中心：上边不动，靠着的那一边不动；下面放不下时往上移
CGPoint XRSGrownCenter(CGRect f, CGFloat grow, XRSBounds b);
// 按住边往外拉了多少，换算成放大的程度，边正好跟着手指
CGFloat XRSGrowForPull(CGRect f, CGFloat distance, BOOL bottom, XRSBounds b);
// 按住不动时放大的程度，seconds 从开始变大算起
CGFloat XRSGrowForHold(CGFloat seconds);
// 接在小窗下沿的键盘。小窗靠左时两者左边对齐，靠右时右边对齐，中间按比例过渡，
// 这样键盘不出屏幕，小窗也始终在键盘的宽度以内
CGRect XRSFrameUnderCard(CGRect card, CGSize size, XRSBounds b);
// 可拖动面板（悬浮键盘）的位置。place 是在可放范围里的比例：x 0 靠左、1 靠右，y 0 最高、1 最低，
// 这样键盘高度或大小变了，仍然贴着原来的那一边
CGRect XRSPanelFrame(CGSize size, CGPoint place, XRSBounds b);
CGPoint XRSPanelPlace(CGRect f, XRSBounds b);
// 小窗让开面板：不重叠就不动，否则移到上方或下方，都放不下时选挡得少的一边
CGRect XRSFrameAvoidingPanel(CGRect f, XRSBounds b, CGRect panel);
// 键盘在时 App 画面可见部分的高度：整个画面（含顶部 topInset）不低于键盘上沿，且不小于 min
CGFloat XRSContentHeightAboveKeyboard(CGFloat height, CGFloat topInset, CGFloat keyboardTop, CGFloat min);
// 从横幅拖出来的卡片。start 是按下的位置：拖离横幅一段之后才算数，横幅本身就横跨整个屏幕宽度，不能刚按下就触发
typedef NS_ENUM(NSInteger, XRSDropSide) { XRSDropNone, XRSDropLeft, XRSDropRight };
// 手指靠近左右边缘时可以松手开窗；已经在一侧时范围放宽一些，避免在边界上来回跳
XRSDropSide XRSDropSideForPoint(CGPoint p, CGPoint start, XRSDropSide current, XRSBounds b);
// 松手时按手指的速度往前推一段再判断：往边上甩，手指还没到边就松开了也算
XRSDropSide XRSDropSideForRelease(CGPoint p, CGPoint velocity, CGPoint start, XRSDropSide current, XRSBounds b);
// 横幅收成卡片的程度，0 是横幅，1 是卡片。只由拖开的距离决定，往回拖会原样变回横幅
CGFloat XRSCollapseForDrag(CGPoint p, CGPoint start);
// 小窗开在松手的一侧，竖直方向对准手指
CGRect XRSDropWindowFrame(XRSDropSide side, CGFloat centerY, CGSize size, XRSBounds b);

// 按住打开小窗的两个位置
typedef NS_ENUM(NSInteger, XRSHoldSpot) {
    XRSHoldNowhere,
    XRSHoldBottom,      // 屏幕底部中间，主屏幕横条的位置
    XRSHoldTime,        // 灵动岛左边的时间
};
// bar 是系统横条在屏幕上的位置
XRSHoldSpot XRSHoldSpotAt(CGPoint p, CGSize screen, CGRect bar);

// 按住后出现的一排图标
static const CGFloat kXRSPickStepMin = 46;      // 手指换一格最少移动这么远
// 整排的样子。应用多、放不下时一起按比例缩小，见 XRSPickFit。不写成常量，调试命令可以不注销就改
typedef struct {
    CGFloat icon, gap, pad;     // 图标大小、图标之间的空隙、四周的留白
    CGFloat mark;               // 选中图标后面的底，每边比图标宽这么多。太宽会贴着旁边的图标，显得挤
    CGFloat magnet;             // 图标对选中底的吸力，见 XRSPickMagnet
    CGFloat tall;               // 底板上下比四周的留白再多出来的部分
    CGFloat away;               // 整排中心离屏幕底边多远，不被拇指挡住
    CGFloat speed;              // 展开的弹簧快慢，越大越快
} XRSPickLookValues;
extern XRSPickLookValues XRSPickLook;
static const CGFloat kXRSPickEdge = 14;         // 底板离屏幕边缘至少这么远
static const NSInteger kXRSPickMax = 7;         // 再多图标就太小了
// 不缩小时底板的宽度，一格时也就是高度
CGFloat XRSPickWidth(NSInteger count);
// 放得下时是 1，放不下时整排缩小到刚好放下
CGFloat XRSPickFit(NSInteger count, CGFloat width);
// 手指在 x 时最多够得到几个，不超过 count 和 kXRSPickMax
NSInteger XRSPickCount(NSInteger count, CGFloat x, CGFloat width);
// 手指所在的是左起第几格：尽量两边一样多，靠边时多出来的放到另一边
NSInteger XRSPickHome(NSInteger count, CGFloat x, CGFloat width, CGFloat step);
// 手指移动多远换一格：和图标的间距一样，手指走多少选中的就走多少；按得太靠边、够不到最后一格时才缩短
CGFloat XRSPickStep(NSInteger count, CGFloat x, CGFloat width);
// 换成从左到右的顺序：第一个放在 home，其余离手指由近到远，先右后左
NSArray *XRSPickOrder(NSArray *items, NSInteger home);
// 图标在手指下面时，手指指着第几格，带小数。first 是第一格的位置，start 是按下的位置。
// 按下时一定是第一格：start 已经越过第一格时，用接下来的一小段路追上，之后手指在哪格就是哪格
CGFloat XRSPickPointed(CGFloat finger, CGFloat start, CGFloat first, CGFloat step);
// 选中的底停在哪，单位是格。strength 为 1 时完全跟着手指，越大越靠向最近的图标；到两格中线时总是连续的，不跳
CGFloat XRSPickMagnet(CGFloat finger, CGFloat strength);
// 选中哪一格。过了中线再多走一点才换，停在两格中间时不来回跳
NSInteger XRSPickIndex(CGFloat focus, NSInteger current);
