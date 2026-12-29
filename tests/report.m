#import "XRSReport.h"

#define XRSExpect(cond, ...) do { total++; if (!(cond)) { failed++; printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); } } while (0)

int XRSTestReport(int *count) {
    int total = 0, failed = 0;
    NSDictionary *body = @{ @"procName": @"SpringBoard", @"captureTime": @"2026-12-25 15:12:09.00 +0800", @"osVersion": @{ @"train": @"iPhone OS 17.0" },
        @"crashReporterKey": @"SECRETKEY", @"exception": @{ @"type": @"EXC_BAD_ACCESS", @"signal": @"SIGSEGV", @"subtype": @"KERN_INVALID_ADDRESS at 0x10" }, @"faultingThread": @1,
        @"usedImages": @[ @{ @"name": @"libobjc.A.dylib" }, @{ @"name": @"xrsylph.dylib", @"uuid": @"ab-cd", @"path": @"/private/var/.jbroot-SECRET/x" } ],
        @"threads": @[ @{ @"frames": @[] }, @{ @"frames": @[ @{ @"imageIndex": @0, @"imageOffset": @32, @"symbol": @"objc_msgSend", @"symbolLocation": @32 }, @{ @"imageIndex": @1, @"imageOffset": @4660 }, @{ @"imageIndex": @9, @"imageOffset": @1 }, @"坏的" ] } ] };
    NSString *json = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:body options:0 error:nil] encoding:NSUTF8StringEncoding];
    NSString *s = XRSCrashSummary([@"{\"app_name\":\"SpringBoard\"}\n" stringByAppendingString:json]);
    XRSExpect([s containsString:@"EXC_BAD_ACCESS  SIGSEGV  KERN_INVALID_ADDRESS at 0x10"], "异常 %@", s);
    XRSExpect([s containsString:@"0 libobjc.A.dylib+0x20 objc_msgSend+32"] && [s containsString:@"1 xrsylph.dylib+0x1234"], "调用栈 %@", s);
    XRSExpect([s containsString:@"xrsylph.dylib ab-cd"], "认得出是哪一版");
    XRSExpect(![s containsString:@"SECRET"], "不带设备标识和路径");
    XRSExpect(!XRSCrashSummary(@"") && !XRSCrashSummary(nil) && !XRSCrashSummary(@"{}\n[]") && !XRSCrashSummary(@"{}\n{\"threads\":3}") && !XRSCrashSummary(@"乱写\n乱写"), "读不懂的不崩");

    NSMutableDictionary *more = body.mutableCopy;
    more[@"exceptionReason"] = @{ @"name": @"NSRangeException", @"composed_message": @"index 3 beyond bounds in /private/var/.jbroot-SECRET/usr/lib/x.dylib" };
    more[@"termination"] = @{ @"namespace": @"FRONTBOARD", @"indicator": @"scene-update watchdog", @"reasons": @[ @"app<com.a(0A1B2C3D-0000-1111-2222-333344445555)>" ] };
    NSString *r = XRSCrashSummary([@"{}\n" stringByAppendingString:[[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:more options:0 error:nil] encoding:NSUTF8StringEncoding]]);
    XRSExpect([r containsString:@"NSRangeException: index 3 beyond bounds in x.dylib"] && [r containsString:@"FRONTBOARD: scene-update watchdog\napp<com.a(…)>"], "原因 %@", r);
    XRSExpect(![r containsString:@"SECRET"] && ![r containsString:@"0A1B2C3D"], "原因里不带路径和编号");
    more[@"exceptionReason"] = @"坏的"; more[@"termination"] = @{ @"reasons": @3, @"indicator": @4 };
    XRSExpect(XRSCrashSummary([@"{}\n" stringByAppendingString:[[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:more options:0 error:nil] encoding:NSUTF8StringEncoding]]) != nil, "原因格式不对也不崩");

    XRSExpect([s containsString:@"SpringBoard  2026-12-25 15:12:09  "] && ![s containsString:@"0800"], "时间不带时区 %@", s);
    NSString *other = @"SpringBoard  2026-12-26 09:00:00  x\nSEGV\nxrsylph.dylib ab\n-- thread 0\n0 other.dylib+0x1", *mine = @"SpringBoard  2026-12-24 09:00:00  x\nSEGV\n-- thread 0\n0 a+0x1\n1 xrsylph.dylib+0x2", *app = @"Preferences  2026-12-25 09:00:00  x\nSEGV\n-- thread 0\n0 xrsylphPrefs+0x3";
    XRSExpect([XRSSortCrashes(@[ other, @"SpringBoard-x.ips 读不到", mine, app ]) isEqual:(@[ app, mine, other, @"SpringBoard-x.ips 读不到" ])], "跟 xrsylph 有关的在前");

    NSArray *picked = XRSNewestCrashes(@[ @"/a/SpringBoard-2026-12-24-1.ips", @"/a/Retired/SpringBoard-2026-12-25-1.ips", @"/a/Retired/SpringBoard-2026-12-24-1.ips", @"/a/SpringBoard.cpu_resource-2026-12-26-1.ips", @"/a/SpringBoard-2026-12-23-1.ips.synced", @"/a/Preferences-2026-12-26-1.ips" ], @"SpringBoard", 2);
    XRSExpect(picked.count == 2 && [picked[0] hasSuffix:@"25-1.ips"] && [picked[1] hasSuffix:@"24-1.ips"], "两个文件夹合起来取最新，不重复 %@", picked);

    NSArray *m = XRSMergeCrashes(@[ @"三点\nSEGV 0x1\n栈A", @"两点\nSEGV 0x2\n栈A", @"一点\nSEGV\n栈B" ]);
    XRSExpect([m isEqual:(@[ @"三点\nSEGV 0x1\n栈A\n= 两点", @"一点\nSEGV\n栈B" ])], "崩在同一处的合成一份 %@", m);
    XRSExpect(XRSMergeCrashes(@[]).count == 0, "没有崩溃");

    XRSExpect(!XRSReportCode(@"") && !XRSReportCode(nil), "空报告不崩");
    NSMutableString *noise = [NSMutableString string];   // 压不动的长文字
    for (uint32_t i = 0, v = 7; i < 4000; i++) { v = v * 1664525u + 1013904223u; [noise appendFormat:@"%08x字", v]; }
    NSUInteger most = 4 + 1300 / 2 * 3, n = XRSReportCode(noise).length;
    XRSExpect(n <= most && n > most * 9 / 10, "太长就截到一个码装得下，也不多截 %lu", (unsigned long)n);
    XRSExpect([XRSReportCode(@"短") hasPrefix:@"XR1:"], "短的");

    NSArray *t = XRSTweakList(@"Package: b.tweak\nStatus: install ok installed\nVersion: 2.0\nDepends: mobilesubstrate, firmware\nDescription: x\n more: y\n\n"
                              "Package: tool\nStatus: install ok installed\nVersion: 1\nDepends: bash\n\nPackage: a.gone\nStatus: deinstall ok config-files\nVersion: 1\nDepends: ellekit\n\n"
                              "Package: a.tweak\nStatus: install ok installed\nVersion: 1.1\nDepends: ellekit (>= 1)\n");
    XRSExpect([t isEqual:(@[ @"a.tweak 1.1", @"b.tweak 2.0" ])], "只列装着的插件 %@", t);
    XRSExpect(XRSTweakList(nil).count == 0, "没有文件");
    *count += total;
    return failed;
}
