// 认出「一打字，内容就被顶出画面」的 App，并决定下次把它放在哪。
// App 按自己在屏幕上的位置算键盘挡住多少，各家算法不同。放在屏幕下方时微信和 QQ 都正常，所以先放下方，不行再试上方
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, XRSPlace) {
    XRSPlaceNew,            // 放在屏幕下方，还没确认合不合适
    XRSPlaceBelow,          // 下方，已确认，不再检查
    XRSPlaceTryAbove,       // 下方不行，正在试上方
    XRSPlaceAbove,          // 上方，已确认
};
typedef NS_ENUM(NSInteger, XRSPushResult) { XRSPushUnsure, XRSPushKept, XRSPushLost };

BOOL XRSPlaceIsAbove(XRSPlace place);
BOOL XRSPlaceIsSettled(XRSPlace place);
// 有内容的行数：一行里最亮和最暗差得够多才算，纯色背景不算。pixels 每个点 4 字节，只看绿色
int XRSBusyRows(const uint8_t *pixels, int width, int height, int bytesPerRow);
// 键盘弹出前后的行数比一比。原来就很空、或者变化不上不下时不下结论
XRSPushResult XRSJudgePush(int before, int after, int rows);
// 上方也不行时回到下方，之后不再试：多半是页面自己换了（比如点搜索框），不是被顶走
XRSPlace XRSNextPlace(XRSPlace place, XRSPushResult result);
