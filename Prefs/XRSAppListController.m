#import "XRSAppListController.h"
#import "XRSLocalize.h"
#import "XRSPrefs.h"
#import <Preferences/PSSpecifier.h>

@interface LSApplicationProxy : NSObject
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSString *)applicationType;
@end
@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray<LSApplicationProxy *> *)allInstalledApplications;
@end
@interface UIImage (XRSPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end

@implementation XRSAppListController

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    self.title = XRSL(@"允许的应用");
    [XRSPrefs.shared reload];
    NSSet *chosen = [NSSet setWithArray:XRSPrefs.shared.apps];
    NSMutableArray *on = [NSMutableArray array], *off = [NSMutableArray array];
    for (LSApplicationProxy *app in [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] allInstalledApplications]) {
        NSString *bundleID = app.applicationIdentifier;
        // 系统应用里只有「信息」用得上
        if (![app.applicationType isEqualToString:@"User"] && ![bundleID isEqualToString:@"com.apple.MobileSMS"]) continue;
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:app.localizedName ?: bundleID target:self set:@selector(setChosen:specifier:) get:@selector(chosen:) detail:nil cell:PSSwitchCell edit:nil];
        [s setProperty:bundleID forKey:@"xrsBundleID"];
        UIImage *icon = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:UIScreen.mainScreen.scale];
        if (icon) [s setProperty:icon forKey:@"iconImage"];
        [([chosen containsObject:bundleID] ? on : off) addObject:s];
    }
    NSComparator byName = ^NSComparisonResult(PSSpecifier *a, PSSpecifier *b) { return [a.name localizedStandardCompare:b.name]; };
    [on sortUsingComparator:byName];
    [off sortUsingComparator:byName];
    NSMutableArray *list = [NSMutableArray array];
    if (on.count) {
        [list addObject:[PSSpecifier emptyGroupSpecifier]];
        [list addObjectsFromArray:on];
    }
    [list addObject:[PSSpecifier emptyGroupSpecifier]];
    [list addObjectsFromArray:off];
    _specifiers = list;
    return _specifiers;
}

- (id)chosen:(PSSpecifier *)specifier {
    return @([XRSPrefs.shared.apps containsObject:[specifier propertyForKey:@"xrsBundleID"]]);
}

- (void)setChosen:(NSNumber *)value specifier:(PSSpecifier *)specifier {
    NSMutableArray *apps = [XRSPrefs.shared.apps mutableCopy];
    NSString *bundleID = [specifier propertyForKey:@"xrsBundleID"];
    [apps removeObject:bundleID];
    if (value.boolValue) [apps addObject:bundleID];
    XRSWritePref(kXRSApps, apps, YES);
    [XRSPrefs.shared reload];
}
@end
