#pragma once
#import <Foundation/Foundation.h>

// 长按横幅拖出小窗。缺接口时整组不启用，不影响小窗本身
void XRSBannerInit(void);
@class XRSDragCard;
// 松手后卡片长成小窗。response 是「点了这条通知」，没有时只打开 App
void XRSOpenFromCard(XRSDragCard *card, NSString *bundleID, id response);
#if XRS_DEBUG
extern int XRSDebugFrameRateMode;
void XRSBannerDebugDrag(NSString *bundleID, NSString *where);
#endif
