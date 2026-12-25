#pragma once
#import <Foundation/Foundation.h>

// 设置页「试一试」：弹出一条自己画的横幅，按住拖到两侧就能打开真的小窗。
// 不经过系统通知，所以不会留在通知中心，也不受专注模式和 App 通知开关的影响
void XRSShowTryBanner(void);
