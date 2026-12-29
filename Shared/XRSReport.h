// 反馈用的问题报告：从崩溃日志和已装软件包里只摘出排查要用的部分。
// 不放设备标识、文件路径（roothide 的路径带随机编号）
#pragma once
#import <Foundation/Foundation.h>

// 一份 .ips 崩溃日志的摘要：时间、系统、异常和原因、出错线程的调用栈（库名 + 偏移）。读不懂返回 nil
NSString *XRSCrashSummary(NSString *ips);
// 从一堆日志路径里挑出某个进程最新的几份，新的在前。系统会把旧日志挪进 Retired，两处可能有同一份，只留一份
NSArray<NSString *> *XRSNewestCrashes(NSArray<NSString *> *paths, NSString *process, NSUInteger most);
// 给摘要排先后：调用栈里有 xrsylph 的排最前，其余在后；各自新的在前
NSArray<NSString *> *XRSSortCrashes(NSArray<NSString *> *summaries);
// 几份摘要（排好先后的）合起来：崩在同一处的只留最前那份，后面补上另外几次的时间
NSArray<NSString *> *XRSMergeCrashes(NSArray<NSString *> *summaries);
// 报告压缩后写成一个二维码的内容：「XR1:」（各个 xr 软件通用的写法）加 Base45（二维码最省地方的写法），tools/read_report.py 读回来。
// 一个码装不下时从末尾截掉，所以报告里越要紧的越靠前
NSString *XRSReportCode(NSString *report);
// dpkg 的 status 文件里装着的插件，一行一个「包名 版本」，按名字排
NSArray<NSString *> *XRSTweakList(NSString *status);
