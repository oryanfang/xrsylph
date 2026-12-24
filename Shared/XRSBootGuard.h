// 连续崩溃时自动停用。只依赖 Foundation，Mac 上可以跑单元测试。
// 状态是一个字典：{ starts: 最近几次启动的时间, windowOpen: 小窗是否开着, disabledAt: 自动停用的时间, disabledWithWindow }
#pragma once
#import <Foundation/Foundation.h>

static const NSTimeInterval kXRSBootWindow = 300;       // 只数这段时间内的启动
static const NSTimeInterval kXRSBootStable = 60;        // 运行满这么久就算正常，重新计数
static const NSUInteger kXRSBootLimit = 3;              // 数到这么多次就停用

// SpringBoard 启动时调用。返回新的状态，disabled 表示这次不能启用插件
NSDictionary *XRSBootStateStarting(NSDictionary *old, NSTimeInterval now, BOOL *disabled);
// 稳定运行后调用：清掉启动次数，保留停用标记
NSDictionary *XRSBootStateStable(NSDictionary *old);
NSDictionary *XRSBootStateSettingWindowOpen(NSDictionary *old, BOOL open);
BOOL XRSBootStateIsDisabled(NSDictionary *state);
