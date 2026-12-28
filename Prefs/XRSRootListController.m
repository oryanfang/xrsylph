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

// 公开仓库：反馈（Issues）和检查更新（Releases）
static NSString *const kXRSRepo = @"oryanfang/xrsylph";
// 经软件源里的跳转页打开，换邀请链接时只改那一页，不用发新版
static NSString *const kXRSDiscordURL = @"https://oryanfang.github.io/repo/discord/";

// 和 xr 系列其他插件一致：深色圆角底、浅灰细线图形、右上角一颗青绿色的点
static UIImage *XRSIcon(NSString *symbol) {
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightLight]]
        imageWithTintColor:[UIColor colorWithRed:0.85 green:0.87 blue:0.89 alpha:1] renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize size = CGSizeMake(29, 29);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        UIBezierPath *tile = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:6.5];
        CGContextSaveGState(c);
        [tile addClip];
        NSArray *colors = @[(id)[UIColor colorWithRed:0.12 green:0.16 blue:0.20 alpha:1].CGColor, (id)[UIColor colorWithRed:0.04 green:0.06 blue:0.08 alpha:1].CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(c, gradient, CGPointZero, CGPointMake(size.width, size.height), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        CGContextRestoreGState(c);
        [[UIColor colorWithWhite:1 alpha:0.08] setStroke];
        tile.lineWidth = 0.5;
        [tile stroke];
        CGFloat k = MIN(1, 19 / MAX(glyph.size.width, 1));
        CGSize g = CGSizeMake(glyph.size.width * k, glyph.size.height * k);
        [glyph drawInRect:CGRectMake((size.width - g.width) / 2, (size.height - g.height) / 2 + 0.5, g.width, g.height)];
        UIColor *cyan = [UIColor colorWithRed:0.20 green:0.85 blue:0.90 alpha:1];
        CGContextSetShadowWithColor(c, CGSizeZero, 2.5, cyan.CGColor);
        [cyan setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(size.width - 8, 3.5, 4.2, 4.2)] fill];
    }];
}

@implementation XRSSubListController {
    NSString *_newVersion;
}

- (NSString *)plistName { return [self.specifier propertyForKey:@"plistName"]; }

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    [XRSPrefs.shared reload];
    NSMutableArray *list = [[self loadSpecifiersFromPlistName:[self plistName] target:self] mutableCopy];
    for (PSSpecifier *s in [list copy]) {
        // 没选过刷新率时，显示的默认值要和插件实际用的一致
        if ([[s propertyForKey:@"key"] isEqualToString:kXRSFrameRate]) [s setProperty:UIScreen.mainScreen.maximumFramesPerSecond >= 120 ? @120 : @60 forKey:@"default"];
        NSString *requires = [s propertyForKey:@"xrsRequires"];
        if (requires && ![[XRSPrefs.shared valueForKey:requires] boolValue]) {
            [list removeObject:s];
            continue;
        }
        if (s.name) s.name = XRSL(s.name);
        for (NSString *key in @[@"footerText", PSStaticTextMessageKey]) {
            NSString *text = [s propertyForKey:key];
            if (text) [s setProperty:XRSL(text) forKey:key];
        }
        // 偏好的属性名和键名相同
        NSString *check = [s propertyForKey:@"xrsCheck"];
        if (check) [s setProperty:[XRSPrefs.shared valueForKey:check] forKey:@"xrsChecked"];
        NSString *icon = [s propertyForKey:@"xrsIcon"];
        if (icon) [s setProperty:XRSIcon(icon) forKey:@"iconImage"];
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
- (id)xrsVersionValue:(PSSpecifier *)specifier { return _newVersion ? [NSString stringWithFormat:XRSL(@"有新版 %@"), _newVersion] : [specifier propertyForKey:@"xrsValue"]; }

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *s = [self specifierAtIndexPath:indexPath];
    NSString *key = [s propertyForKey:@"xrsCheck"];
    if (!key) {
        [super tableView:tableView didSelectRowAtIndexPath:indexPath];
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BOOL time = XRSPrefs.shared.holdTime;
    if (XRSPrefs.shared.multiGestures) XRSWritePref(key, @(![[XRSPrefs.shared valueForKey:key] boolValue]), YES);
    else XRSWritePref([s propertyForKey:@"xrsChoice"], [s propertyForKey:@"xrsIndex"], YES);
    [XRSPrefs.shared reload];
    // 「时间排列」只在按住时间开着时显示，行数变了要整页重排
    if (XRSPrefs.shared.holdTime != time) {
        [self reloadSpecifiers];
        return;
    }
    for (PSSpecifier *other in self.specifiers) {
        NSString *k = [other propertyForKey:@"xrsCheck"];
        if (!k) continue;
        [other setProperty:[XRSPrefs.shared valueForKey:k] forKey:@"xrsChecked"];
        [self reloadSpecifier:other];
    }
}

// 顶部两张卡之间不要整行的底色。列表显示行时会重设背景，所以在这里去掉；先设色再设样式，反过来会被重置
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([PSListController instancesRespondToSelector:_cmd]) [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
    if (![cell isKindOfClass:XRSHomeCell.class]) return;
    cell.backgroundColor = UIColor.clearColor;
    cell.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    for (PSSpecifier *s in self.specifiers) if ([s propertyForKey:@"xrsVersion"]) [self checkUpdate];
}

// 预览版不算 GitHub 的 latest，所以取列表里的第一个。没有网络、没有发布过、被限流时都不提示
- (void)checkUpdate {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=1", kXRSRepo]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!data || ![response isKindOfClass:NSHTTPURLResponse.class] || ((NSHTTPURLResponse *)response).statusCode != 200) return;
        NSArray *list = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSDictionary *release = [list isKindOfClass:NSArray.class] ? list.firstObject : nil;
        NSString *tag = [release isKindOfClass:NSDictionary.class] ? release[@"tag_name"] : nil;
        if (![tag isKindOfClass:NSString.class]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf foundVersion:tag]; });
    }] resume];
}

- (void)foundVersion:(NSString *)tag {
    for (PSSpecifier *s in self.specifiers) {
        if (![s propertyForKey:@"xrsVersion"] || !XRSVersionNewer(tag, [s propertyForKey:@"xrsValue"])) continue;
        _newVersion = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
        [self reloadSpecifier:s];
        return;
    }
}

- (void)xrsOpenDiscord {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:kXRSDiscordURL] options:@{} completionHandler:nil];
}

- (void)xrsOpenIssues {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://github.com/%@/issues/new", kXRSRepo]] options:@{} completionHandler:nil];
}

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
    UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"xrsylph %@\niOS %@\n%s\nenabled=%d scale=%.2f height=%.2f custom=%d drag=%d keyboard=%ld/%.2f crashOff=%d\nbanner=%d prelaunch=%d fps=%ld push=%d doubleTap=%d pull=%d hold=%d\nfit=%d bottom=%d time=%d menu=%d style=%ld theme=%ld row=%d",
        version, UIDevice.currentDevice.systemVersion, u.machine, p.enabled, p.defaultScale, p.heightRatio, p.customSize, p.dragResize, (long)p.keyboardStyle, p.keyboardScale, XRSBootStateIsDisabled(p.bootState),
        p.bannerBall, p.prelaunch, (long)p.frameRate, p.pushClose, p.doubleTapClose, p.pullFull, p.holdFull,
        p.fitContent, p.holdBottom, p.holdTime, p.iconMenu, (long)p.pickStyle, (long)p.pickTheme, p.timeRow];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:XRSL(@"已复制") message:UIPasteboard.generalPasteboard.string preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"好") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)xrsResetAll {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:XRSL(@"重置所有设置") message:XRSL(@"允许的应用也会清空。") preferredStyle:UIAlertControllerStyleAlert];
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

@implementation XRSRootListController {
    NSUInteger _appCount;
}
- (NSString *)plistName { return @"Root"; }

// 从应用名单返回时，数量和顶部的提示要更新
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSUInteger count = XRSPrefs.shared.apps.count;
    if (count != _appCount) [self reloadSpecifiers];
    _appCount = count;
}

// 因为连续崩溃自动停用时，在最上面说明原因并提供恢复按钮
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *list = [[super specifiers] mutableCopy];
    if (XRSBootStateIsDisabled(XRSPrefs.shared.bootState)) {
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:nil];
        [group setProperty:XRSL(@"SpringBoard 连续三次异常退出，插件已自动停用。") forKey:@"footerText"];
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
