#import "XRSDebug.h"
#import <QuartzCore/QuartzCore.h>

#if XRS_DEBUG
static dispatch_queue_t XRSLogQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.xyrith.xrsylph.log", DISPATCH_QUEUE_SERIAL); });
    return q;
}

// 优先级 101：比 Logos 的 %ctor 先跑。超过 512 KB 时挪成 .1 留一份，注销前发生了什么还能查
__attribute__((constructor(101))) static void XRSDebugTrimAtLoad(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm attributesOfItemAtPath:XRS_DEBUG_FILE error:nil].fileSize > 512 * 1024) {
        NSString *old = [XRS_DEBUG_FILE stringByAppendingString:@".1"];
        [fm removeItemAtPath:old error:nil];
        [fm moveItemAtPath:XRS_DEBUG_FILE toPath:old error:nil];
    }
    XRSDebugLog(@"==== SpringBoard load ====");
}

void XRSDebugLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSDate *now = [NSDate date];
    dispatch_async(XRSLogQueue(), ^{
        static NSDateFormatter *fmt;
        if (!fmt) { fmt = [NSDateFormatter new]; fmt.dateFormat = @"HH:mm:ss.SSS"; }
        NSData *data = [[NSString stringWithFormat:@"%@ %@\n", [fmt stringFromDate:now], msg] dataUsingEncoding:NSUTF8StringEncoding];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:XRS_DEBUG_FILE];
        if (!h) { [data writeToFile:XRS_DEBUG_FILE atomically:NO]; return; }
        [h seekToEndOfFile];
        [h writeData:data];
        [h closeFile];
    });
}

static NSMutableString *sTimes;
static CFTimeInterval sTimeStart, sTimeLast;

void XRSDebugTimeBegin(NSString *name) {
    NSMutableString *times = [NSMutableString stringWithFormat:@"[window] time %@", name];
    sTimes = times;
    sTimeStart = sTimeLast = CACurrentMediaTime();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        XRSDebugLog(@"%@", times);
        if (sTimes == times) sTimes = nil;
    });
}

void XRSDebugTimeMark(NSString *step) {
    if (!sTimes) return;
    CFTimeInterval now = CACurrentMediaTime();
    [sTimes appendFormat:@" | %@ +%.1f @%.1f", step, (now - sTimeLast) * 1000, (now - sTimeStart) * 1000];
    sTimeLast = now;
}
#endif
