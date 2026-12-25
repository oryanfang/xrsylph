#import "XRSAppListController.h"
#import "XRSCells.h"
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
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:app.localizedName ?: bundleID target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        [s setProperty:XRSCheckCell.class forKey:@"cellClass"];
        [s setProperty:@([chosen containsObject:bundleID]) forKey:@"xrsChecked"];
        [s setProperty:bundleID forKey:@"xrsBundleID"];
        UIImage *icon = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:UIScreen.mainScreen.scale];
        if (icon) [s setProperty:icon forKey:@"iconImage"];
        [([chosen containsObject:bundleID] ? on : off) addObject:s];
    }
    NSComparator byName = ^NSComparisonResult(PSSpecifier *a, PSSpecifier *b) { return [a.name localizedStandardCompare:b.name]; };
    [on sortUsingComparator:byName];
    [off sortUsingComparator:byName];
    // 说明单独放在最上面：名单很长，跟在分组后面会看不到
    PSSpecifier *note = [PSSpecifier emptyGroupSpecifier];
    [note setProperty:XRSL(@"建议只选聊天应用。") forKey:@"footerText"];
    NSMutableArray *list = [NSMutableArray arrayWithObject:note];
    for (NSArray *section in @[on, off]) {
        if (!section.count) continue;
        [list addObject:[PSSpecifier groupSpecifierWithName:XRSL(section == on ? @"已选择" : @"其他应用")]];
        [list addObjectsFromArray:section];
    }
    _specifiers = list;
    return _specifiers;
}

// 勾选后留在原来的位置，下次进来再排到「已选择」，免得点的时候行会跑
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PSSpecifier *s = [self specifierAtIndexPath:indexPath];
    NSString *bundleID = [s propertyForKey:@"xrsBundleID"];
    if (!bundleID) return;
    NSMutableArray *apps = [XRSPrefs.shared.apps mutableCopy];
    BOOL on = ![apps containsObject:bundleID];
    [apps removeObject:bundleID];
    if (on) [apps addObject:bundleID];
    XRSWritePref(kXRSApps, apps, YES);
    [XRSPrefs.shared reload];
    [s setProperty:@(on) forKey:@"xrsChecked"];
    [self reloadSpecifier:s];
}
@end
