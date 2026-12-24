#import "XRSPrefs.h"
#import "XRSGeometry.h"

static CFStringRef const kDomain = (__bridge CFStringRef)XRS_DOMAIN;

@interface XRSPrefs ()
@property (atomic, copy) NSDictionary *values;
@end

@implementation XRSPrefs

+ (XRSPrefs *)shared {
    static XRSPrefs *p;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [self new]; [p reload]; });
    return p;
}

- (void)reload {
    CFPreferencesAppSynchronize(kDomain);
    NSDictionary *d = CFBridgingRelease(CFPreferencesCopyMultiple(NULL, kDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    self.values = d ?: @{};
}

- (void)setValuesForTesting:(NSDictionary *)values { self.values = values; }

// 类型不对的值当作没设过
- (NSNumber *)numberForKey:(NSString *)key fallback:(NSNumber *)fallback {
    id v = self.values[key];
    return [v isKindOfClass:NSNumber.class] ? v : fallback;
}

- (BOOL)enabled { return [self numberForKey:kXRSEnabled fallback:@YES].boolValue; }
- (BOOL)rememberScale { return [self numberForKey:kXRSRememberScale fallback:@YES].boolValue; }
- (NSInteger)language { return [self numberForKey:kXRSLanguage fallback:@0].integerValue; }
- (CGFloat)defaultScale { return XRSClampScale([self numberForKey:kXRSDefaultScale fallback:@(kXRSScaleDefault)].doubleValue, kXRSScaleMin, kXRSScaleMax); }
- (CGFloat)heightRatio { return XRSClampScale([self numberForKey:kXRSHeightRatio fallback:@(kXRSHeightDefault)].doubleValue, kXRSHeightMin, kXRSHeightMax); }

- (XRSKeyboardStyle)keyboardStyle {
    NSInteger v = [self numberForKey:kXRSKeyboardStyle fallback:@(XRSKeyboardFloating)].integerValue;
    return v >= XRSKeyboardFloating && v <= XRSKeyboardNative ? v : XRSKeyboardFloating;
}
- (CGPoint)keyboardPlace {
    return CGPointMake(XRSClampScale([self numberForKey:kXRSKeyboardX fallback:@0.5].doubleValue, 0, 1),
                       XRSClampScale([self numberForKey:kXRSKeyboardY fallback:@1].doubleValue, 0, 1));
}
- (CGFloat)keyboardScale { return XRSClampScale([self numberForKey:kXRSKeyboardScale fallback:@(kXRSKeyboardScaleDefault)].doubleValue, kXRSKeyboardScaleMin, kXRSKeyboardScaleMax); }

- (NSDictionary *)bootState {
    id v = self.values[kXRSBoot];
    return [v isKindOfClass:NSDictionary.class] ? v : nil;
}

- (NSDictionary *)scales {
    id v = self.values[kXRSScales];
    return [v isKindOfClass:NSDictionary.class] ? v : @{};
}

- (CGFloat)scaleForBundleID:(NSString *)bundleID {
    id v = self.rememberScale && bundleID ? self.scales[bundleID] : nil;
    return [v isKindOfClass:NSNumber.class] ? XRSClampScale([v doubleValue], kXRSScaleMin, kXRSScaleMax) : self.defaultScale;
}

- (NSDictionary *)scalesBySettingScale:(CGFloat)scale forBundleID:(NSString *)bundleID {
    if (!self.rememberScale || !bundleID) return nil;
    NSMutableDictionary *d = [self.scales mutableCopy];
    d[bundleID] = @(XRSClampScale(scale, kXRSScaleMin, kXRSScaleMax));
    return d;
}
@end

void XRSWritePref(NSString *key, id value, BOOL notify) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, kDomain);
    CFPreferencesAppSynchronize(kDomain);
    if (notify) CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(XRS_PREFS_CHANGED), NULL, NULL, true);
}

void XRSResetAllPrefs(void) {
    NSArray *keys = CFBridgingRelease(CFPreferencesCopyKeyList(kDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    for (NSString *key in keys) CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, kDomain);
    XRSWritePref(kXRSEnabled, nil, YES);
}
