#import "XRSPrefs.h"
#import "XRSPush.h"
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

- (NSDictionary *)places {
    NSDictionary *d = self.values[kXRSPlaces];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
- (NSInteger)placeForBundleID:(NSString *)bundleID {
    NSNumber *n = bundleID ? self.places[bundleID] : nil;
    if ([n isKindOfClass:NSNumber.class] && n.integerValue >= XRSPlaceNew && n.integerValue <= XRSPlaceAbove) return n.integerValue;
#if !XRS_DEBUG
    // 已经知道的不用再试。调试版不写，用来检查能不能自己认出来
    if ([@[@"com.tencent.mqq", @"com.tencent.xin"] containsObject:bundleID]) return XRSPlaceBelow;
#endif
    return XRSPlaceNew;
}
- (void)savePlace:(NSInteger)place forBundleID:(NSString *)bundleID {
    NSMutableDictionary *d = [self.places mutableCopy];
    d[bundleID] = @(place);
    XRSWritePref(kXRSPlaces, d, NO);
    [self reload];
}
- (void)setValuesForTesting:(NSDictionary *)values { self.values = values; }

// 类型不对的值当作没设过
- (NSNumber *)numberForKey:(NSString *)key fallback:(NSNumber *)fallback {
    id v = self.values[key];
    return [v isKindOfClass:NSNumber.class] ? v : fallback;
}

- (BOOL)enabled { return [self numberForKey:kXRSEnabled fallback:@YES].boolValue; }
- (BOOL)customSize { return [self numberForKey:kXRSCustomSize fallback:@NO].boolValue; }
- (BOOL)dragResize { return self.customSize && [self numberForKey:kXRSDragResize fallback:@NO].boolValue; }
- (BOOL)bannerBall { return self.enabled && [self numberForKey:kXRSBannerBall fallback:@YES].boolValue; }
- (BOOL)prelaunch { return [self numberForKey:kXRSPrelaunch fallback:@YES].boolValue; }
- (BOOL)holdBottom { return self.enabled && [self usesGesture:kXRSHoldBottom choice:kXRSOpenGesture index:0]; }
- (BOOL)holdTime { return self.enabled && [self usesGesture:kXRSHoldTime choice:kXRSOpenGesture index:1]; }
- (XRSPickStyle)pickStyle {
    NSInteger v = [self numberForKey:kXRSPickStyle fallback:@(XRSPickPanel)].integerValue;
    return v >= XRSPickPanel && v <= XRSPickSingle ? v : XRSPickPanel;
}
- (BOOL)fitContent { return [self numberForKey:kXRSFitContent fallback:@NO].boolValue; }
- (BOOL)timeRow { return [self numberForKey:kXRSTimeLayout fallback:@1].integerValue == 1; }
- (NSInteger)pickTheme {
    NSInteger v = [self numberForKey:kXRSPickTheme fallback:@0].integerValue;
    return v >= 0 && v <= 2 ? v : 0;
}
- (NSArray *)recentApps {
    id v = self.values[kXRSRecentApps];
    return [v isKindOfClass:NSArray.class] ? v : @[];
}
- (BOOL)iconMenu { return self.enabled && [self numberForKey:kXRSIconMenu fallback:@YES].boolValue; }
- (NSInteger)frameRate {
    NSInteger v = [self numberForKey:kXRSFrameRate fallback:@0].integerValue;
    return v == 60 || v == 120 ? v : 0;
}
- (BOOL)multiGestures { return [self numberForKey:kXRSMultiGestures fallback:@NO].boolValue; }
- (BOOL)usesGesture:(NSString *)key choice:(NSString *)choice index:(NSInteger)index {
    if (self.multiGestures) return [self numberForKey:key fallback:@YES].boolValue;
    NSInteger v = [self numberForKey:choice fallback:@0].integerValue;
    return (v == 1 ? 1 : 0) == index;
}
- (BOOL)pushClose { return [self usesGesture:kXRSPushClose choice:kXRSCloseGesture index:0]; }
- (BOOL)doubleTapClose { return [self usesGesture:kXRSDoubleTapClose choice:kXRSCloseGesture index:1]; }
- (BOOL)pullFull { return [self usesGesture:kXRSPullFull choice:kXRSFullGesture index:0]; }
- (BOOL)holdFull { return [self usesGesture:kXRSHoldFull choice:kXRSFullGesture index:1]; }
- (NSArray *)apps {
    id v = self.values[kXRSApps];
    return [v isKindOfClass:NSArray.class] ? v : @[];
}
- (NSInteger)language { return [self numberForKey:kXRSLanguage fallback:@0].integerValue; }
- (BOOL)chinese { return self.language == 1 || (self.language == 0 && [NSLocale.preferredLanguages.firstObject hasPrefix:@"zh"]); }
// 固定档位，和 Prefs/make_plists.py 保持一致
static const CGFloat kXRSPresets[] = {0.30, 0.36, 0.46, 0.56};

- (CGFloat)defaultScale {
    CGFloat v = XRSClampScale([self numberForKey:kXRSDefaultScale fallback:@(kXRSScaleDefault)].doubleValue, kXRSScaleMin, kXRSScaleMax);
    if (self.customSize) return v;
    // 关掉自定义后，之前拉出来的数值归到最近的档位
    CGFloat best = kXRSPresets[0];
    for (size_t i = 1; i < sizeof(kXRSPresets) / sizeof(kXRSPresets[0]); i++) if (fabs(kXRSPresets[i] - v) < fabs(best - v)) best = kXRSPresets[i];
    return best;
}

- (CGFloat)heightRatio {
    if (!self.customSize) return kXRSHeightDefault;
    return XRSClampScale([self numberForKey:kXRSHeightRatio fallback:@(kXRSHeightDefault)].doubleValue, kXRSHeightMin, kXRSHeightMax);
}

- (CGFloat)shownRatio { return self.fitContent ? self.heightRatio : (932 - 59) / 932.0; }     // 去掉灵动岛那一条
- (BOOL)customHeight { return self.customSize && self.fitContent; }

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
    id v = self.dragResize && bundleID ? self.scales[bundleID] : nil;
    return [v isKindOfClass:NSNumber.class] ? XRSClampScale([v doubleValue], kXRSScaleMin, kXRSScaleMax) : self.defaultScale;
}

- (NSDictionary *)scalesBySettingScale:(CGFloat)scale forBundleID:(NSString *)bundleID {
    if (!self.dragResize || !bundleID) return nil;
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

NSArray<NSString *> *XRSAppsRecentFirst(NSArray<NSString *> *apps, NSArray<NSString *> *recent) {
    for (NSString *b in recent) {
        if (![apps containsObject:b]) continue;
        NSMutableArray *out = [apps mutableCopy];
        [out removeObject:b];
        [out insertObject:b atIndex:0];
        return out;
    }
    return apps;
}

static NSArray<NSString *> *XRSVersionParts(NSString *version) {
    if ([version.lowercaseString hasPrefix:@"v"]) version = [version substringFromIndex:1];
    NSRange end = [version rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"-+"]];
    if (end.location != NSNotFound) version = [version substringToIndex:end.location];
    return [version componentsSeparatedByString:@"."];
}

BOOL XRSVersionNewer(NSString *latest, NSString *installed) {
    NSArray<NSString *> *a = XRSVersionParts(latest), *b = XRSVersionParts(installed);
    for (NSUInteger i = 0; i < MAX(a.count, b.count); i++) {
        NSInteger x = i < a.count ? a[i].integerValue : 0, y = i < b.count ? b[i].integerValue : 0;
        if (x != y) return x > y;
    }
    return NO;
}
