#import "XRSRootListController.h"
#import "XRSBootGuard.h"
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

// 前面加「!」表示关闭时才显示
- (BOOL)meets:(NSString *)requires {
    BOOL negated = [requires hasPrefix:@"!"];
    NSString *key = negated ? [requires substringFromIndex:1] : requires;
    BOOL on = [key isEqualToString:kXRSCustomSize] ? XRSPrefs.shared.customSize : [key isEqualToString:kXRSMultiGestures] && XRSPrefs.shared.multiGestures;
    return on != negated;
}

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    [XRSPrefs.shared reload];
    NSMutableArray *list = [[self loadSpecifiersFromPlistName:[self plistName] target:self] mutableCopy];
    for (PSSpecifier *s in [list copy]) {
        // 没选过刷新率时，显示的默认值要和插件实际用的一致
        if ([[s propertyForKey:@"key"] isEqualToString:kXRSFrameRate]) [s setProperty:UIScreen.mainScreen.maximumFramesPerSecond >= 120 ? @120 : @60 forKey:@"default"];
        NSString *requires = [s propertyForKey:@"xrsRequires"];
        if (requires && ![self meets:requires]) {
            [list removeObject:s];
            continue;
        }
        if (s.name) s.name = XRSL(s.name);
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
    NSString *key = [specifier propertyForKey:@"key"];
    if (![@[kXRSLanguage, kXRSCustomSize, kXRSMultiGestures] containsObject:key]) return;
    // 语言影响每一页的文字，自定义大小影响首页的示意图和档位，多个手势影响「手势」页，已经打开的页都要重排
    for (UIViewController *vc in self.navigationController.viewControllers)
        if ([vc isKindOfClass:XRSSubListController.class]) [(XRSSubListController *)vc reloadSpecifiers];
}

- (void)xrsCopyInfo {
    struct utsname u;
    uname(&u);
    XRSPrefs *p = XRSPrefs.shared;
    NSString *version = [[NSBundle bundleForClass:self.class] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"xrsylph %@\niOS %@\n%s\nenabled=%d scale=%.2f height=%.2f custom=%d drag=%d keyboard=%ld/%.2f crashOff=%d",
        version, UIDevice.currentDevice.systemVersion, u.machine, p.enabled, p.defaultScale, p.heightRatio, p.customSize, p.dragResize, (long)p.keyboardStyle, p.keyboardScale, XRSBootStateIsDisabled(p.bootState)];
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

// 因为连续崩溃自动停用时，在最上面说明原因并提供恢复按钮
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *list = [[super specifiers] mutableCopy];
    if (XRSBootStateIsDisabled(XRSPrefs.shared.bootState)) {
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:nil];
        [group setProperty:XRSL(@"SpringBoard 连续三次启动后很快退出，插件已自动停用。重新启用后立即生效；再次出现时，请先停用最近安装的其他插件再试。") forKey:@"footerText"];
        PSSpecifier *button = [PSSpecifier preferenceSpecifierNamed:XRSL(@"重新启用") target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        button->action = @selector(xrsEnableAgain);
        [list insertObjects:@[group, button] atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]];
    }
    _specifiers = list;
    return _specifiers;
}

- (void)xrsEnableAgain {
    XRSWritePref(kXRSBoot, nil, YES);
    [self reloadSpecifiers];
}
@end
