#import "XRSRootListController.h"
#import "XRSCells.h"
#import "XRSLocalize.h"
#import "XRSPrefs.h"
#import <Preferences/PSSpecifier.h>
#import <sys/utsname.h>

@interface PSListController (XRSPrivate)
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
@end

@implementation XRSSubListController

- (NSString *)plistName { return [self.specifier propertyForKey:@"plistName"]; }

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    [XRSPrefs.shared reload];
    NSMutableArray *list = [[self loadSpecifiersFromPlistName:[self plistName] target:self] mutableCopy];
    for (PSSpecifier *s in list) {
        s.name = XRSL(s.name);
        NSString *footer = [s propertyForKey:@"footerText"];
        if (footer) [s setProperty:XRSL(footer) forKey:@"footerText"];
        if (!s.titleDictionary.count) continue;
        NSMutableDictionary *titles = [NSMutableDictionary dictionary];
        [s.titleDictionary enumerateKeysAndObjectsUsingBlock:^(id k, NSString *t, BOOL *stop) { titles[k] = XRSL(t); }];
        s.titleDictionary = titles;
    }
    self.title = XRSL(self.title);
    _specifiers = list;
    return _specifiers;
}

- (id)xrsStaticValue:(PSSpecifier *)specifier { return [specifier propertyForKey:@"xrsValue"]; }

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    [XRSPrefs.shared reload];
    if (![[specifier propertyForKey:@"key"] isEqualToString:kXRSLanguage]) return;
    // 换语言后，已经打开的每一页都要重排
    for (UIViewController *vc in self.navigationController.viewControllers)
        if ([vc isKindOfClass:XRSSubListController.class]) [(XRSSubListController *)vc reloadSpecifiers];
}

- (void)xrsCopyInfo {
    struct utsname u;
    uname(&u);
    XRSPrefs *p = XRSPrefs.shared;
    NSString *version = [[NSBundle bundleForClass:self.class] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"xrsylph %@\niOS %@\n%s\nenabled=%d scale=%.2f height=%.2f remember=%d keyboard=%ld/%.2f",
        version, UIDevice.currentDevice.systemVersion, u.machine, p.enabled, p.defaultScale, p.heightRatio, p.rememberScale, (long)p.keyboardStyle, p.keyboardScale];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:XRSL(@"已复制") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"好") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)xrsResetAll {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:XRSL(@"重置所有设置") message:XRSL(@"所有设置将恢复为默认值。") preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"取消") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"重置") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        XRSResetAllPrefs();
        [XRSPrefs.shared reload];
        for (UIViewController *vc in self.navigationController.viewControllers)
            if ([vc isKindOfClass:XRSSubListController.class]) [(XRSSubListController *)vc reloadSpecifiers];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

@implementation XRSRootListController
- (NSString *)plistName { return @"Root"; }
@end
