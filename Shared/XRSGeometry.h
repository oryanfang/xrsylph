// 小窗位置和大小的计算。不依赖 UIKit，Mac 上可以跑单元测试。
#pragma once
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef struct {
    CGSize screen;
    CGFloat top;        // 小窗最高能到的位置，在灵动岛下方
    CGFloat edge;       // 和屏幕边缘的距离
} XRSBounds;

CGFloat XRSClampScale(CGFloat scale, CGFloat min, CGFloat max);
CGSize XRSCardSize(CGSize content, CGFloat scale);
// 拖底部的角缩放：对面的上角不动
CGRect XRSResizedFrame(CGRect old, CGSize size, BOOL leftHandle);
// 只限制上下，左右跟手
CGRect XRSDraggedFrame(CGRect f, XRSBounds b);
// 松手后靠到较近的一边
CGRect XRSSettledFrame(CGRect f, XRSBounds b);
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
// 从横幅拖出来的小球在哪个放下区域里。横幅横跨整个屏幕宽度，太靠上时一律不算，避免刚按下就触发
typedef NS_ENUM(NSInteger, XRSDropSide) { XRSDropNone, XRSDropLeft, XRSDropRight };
XRSDropSide XRSDropSideForPoint(CGPoint p, XRSBounds b);
CGRect XRSDropZoneFrame(XRSDropSide side, XRSBounds b);
