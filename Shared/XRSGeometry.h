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
// 从横幅拖出来的小球在哪个放下区域里。横幅横跨整个屏幕宽度，太靠上时一律不算，避免刚按下就触发
typedef NS_ENUM(NSInteger, XRSDropSide) { XRSDropNone, XRSDropLeft, XRSDropRight };
XRSDropSide XRSDropSideForPoint(CGPoint p, XRSBounds b);
CGRect XRSDropZoneFrame(XRSDropSide side, XRSBounds b);
// 键盘弹出时上移到刚好不被挡住。最多移到 top，放不下时底部仍会被挡一部分
CGRect XRSFrameAvoidingKeyboard(CGRect f, XRSBounds b, CGFloat keyboardTop);
