// 调试日志：只在调试版（XRS_DEBUG=1）写文件，正式版为空操作。
// 手机上的路径：/var/mobile/Library/Caches/com.xyrith.xrsylph.log（roothide 下 SSH 查看要加 /rootfs 前缀）
#pragma once
#import <Foundation/Foundation.h>

#if XRS_DEBUG
#define XRS_DEBUG_FILE @"/var/mobile/Library/Caches/com.xyrith.xrsylph.log"
void XRSDebugLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
// 分段计时，只在主线程用：Begin 开始，之后每个 Mark 记下和上一个点相隔多久，1 秒后合成一行写进日志
void XRSDebugTimeBegin(NSString *name);
void XRSDebugTimeMark(NSString *step);
#else
// 参数照样参与编译检查，但永远不执行，编译器会整段删掉
#define XRSDebugLog(...) do { if (0) NSLog(__VA_ARGS__); } while (0)
#define XRSDebugTimeBegin(name) do { } while (0)
#define XRSDebugTimeMark(step) do { } while (0)
#endif
