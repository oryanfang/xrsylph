#pragma once
#import <Foundation/Foundation.h>

// 长按横幅拖出小窗。缺接口时整组不启用，不影响小窗本身
void XRSBannerInit(void);
#if XRS_DEBUG
extern int XRSDebugFrameRateMode;
void XRSBannerDebugDrag(NSString *bundleID, NSString *where);
#endif
