#import "XRSFeedbackController.h"
#import "XRSBootGuard.h"
#import "XRSLocalize.h"
#import "XRSPrefs.h"
#import "XRSReport.h"
#import "XRSReportImage.h"
#import <sys/utsname.h>

static NSString *XRSProblemInfo(void) {
    struct utsname u;
    uname(&u);
    XRSPrefs *p = XRSPrefs.shared;
    NSString *version = [[NSBundle bundleForClass:XRSFeedbackController.class] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return [NSString stringWithFormat:@"xrsylph %@\niOS %@\n%s\nenabled=%d scale=%.2f height=%.2f custom=%d drag=%d keyboard=%ld/%.2f crashOff=%d\nbanner=%d prelaunch=%d fps=%ld push=%d doubleTap=%d pull=%d hold=%d\nfit=%d bottom=%d time=%d menu=%d style=%ld theme=%ld row=%d",
        version, UIDevice.currentDevice.systemVersion, u.machine, p.enabled, p.defaultScale, p.heightRatio, p.customSize, p.dragResize, (long)p.keyboardStyle, p.keyboardScale, XRSBootStateIsDisabled(p.bootState),
        p.bannerBall, p.prelaunch, (long)p.frameRate, p.pushClose, p.doubleTapClose, p.pullFull, p.holdFull,
        p.fitContent, p.holdBottom, p.holdTime, p.iconMenu, (long)p.pickStyle, (long)p.pickTheme, p.timeRow];
}

static NSString *XRSTweaksInfo(void) {
    // 设置页装在 <越狱根目录>/Library/PreferenceBundles 里，软件包清单从同一个根目录找
    NSString *root = [NSBundle bundleForClass:XRSFeedbackController.class].bundlePath;
    for (int i = 0; i < 3; i++) root = root.stringByDeletingLastPathComponent;
    NSString *status = [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"Library/dpkg/status"] encoding:NSUTF8StringEncoding error:nil];
    NSArray *list = XRSTweakList(status);
    return [NSString stringWithFormat:XRSL(@"已装插件：%@"), status ? [NSString stringWithFormat:@"%lu\n%@", (unsigned long)list.count, [list componentsJoinedByString:@", "]] : XRSL(@"读不到")];
}

// 跟 xrsylph 有关的在前，崩在同一处的已经合并。读不到时返回 nil
static NSArray<NSString *> *XRSCrashes(void) {
    NSString *folder = @"/var/mobile/Library/Logs/CrashReporter";
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    BOOL readable = NO;
    for (NSString *dir in @[ folder, [folder stringByAppendingPathComponent:@"Retired"] ]) {
        NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
        if (names) readable = YES;
        for (NSString *name in names) [paths addObject:[dir stringByAppendingPathComponent:name]];
    }
    if (!readable) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *who in @[ @"SpringBoard", @"Preferences" ])
        for (NSString *path in XRSNewestCrashes(paths, who, 5))
            [out addObject:XRSCrashSummary([NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil]) ?: [NSString stringWithFormat:@"%@ %@", path.lastPathComponent, XRSL(@"读不到")]];
    return XRSMergeCrashes(XRSSortCrashes(out));
}

static NSString *XRSWholeReport(NSString *info) {
    NSArray<NSString *> *crashes = XRSCrashes();
    NSString *first = crashes.count ? [@"\n" stringByAppendingString:crashes[0]] : crashes ? XRSL(@"没有") : XRSL(@"读不到");
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:info, [NSString stringWithFormat:XRSL(@"崩溃记录：%@"), first], XRSTweaksInfo(), nil];
    // 其余的崩溃放最后：二维码装不下时先丢它们
    if (crashes.count > 1) [parts addObject:[NSString stringWithFormat:XRSL(@"其他崩溃：%@"), [@"\n" stringByAppendingString:[[crashes subarrayWithRange:NSMakeRange(1, crashes.count - 1)] componentsJoinedByString:@"\n\n"]]]];
    return [parts componentsJoinedByString:@"\n\n"];
}

@interface XRSFeedbackController () <UITextFieldDelegate>
@end

@implementation XRSFeedbackController {
    UITextField *_story;    // 出了什么问题，写了就放在报告最前面
    UITextView *_text;
    NSString *_report;
    NSMutableArray<UIButton *> *_senders;       // 内容备好之前不能点
    UIButton *_share;
}

static UILabel *XRSNote(NSString *text) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    l.textColor = UIColor.secondaryLabelColor;
    l.numberOfLines = 0;
    return l;
}

- (UIButton *)button:(NSString *)title filled:(BOOL)filled action:(SEL)action {
    UIButtonConfiguration *c = filled ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    c.title = title;
    c.titleLineBreakMode = NSLineBreakByTruncatingTail;
    c.contentInsets = NSDirectionalEdgeInsetsMake(12, 6, 12, 6);
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = XRSL(@"反馈问题");
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    _story = [UITextField new];
    _story.placeholder = XRSL(@"当时在做什么，出了什么问题");
    _story.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _story.adjustsFontSizeToFitWidth = YES;
    _story.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _story.layer.cornerRadius = 10;
    _story.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 1)];
    _story.leftViewMode = UITextFieldViewModeAlways;
    _story.clearButtonMode = UITextFieldViewModeWhileEditing;
    _story.returnKeyType = UIReturnKeyDone;
    _story.delegate = self;
    [_story.heightAnchor constraintEqualToConstant:44].active = YES;

    _text = [UITextView new];
    _text.editable = NO;
    _text.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _text.layer.cornerRadius = 10;
    _text.textContainerInset = UIEdgeInsetsMake(12, 11, 12, 11);
    _text.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _text.textColor = UIColor.labelColor;
    _text.text = XRSL(@"正在整理…");
    [_text setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];

    UIButton *save = [self button:XRSL(@"存为图片") filled:YES action:@selector(saveImage)];
    UIButton *copy = [self button:XRSL(@"复制") filled:NO action:@selector(copyReport)];
    _share = [self button:XRSL(@"分享文件") filled:NO action:@selector(shareFile)];
    _senders = [@[ save, copy, _share ] mutableCopy];
    for (UIButton *b in _senders) b.enabled = NO;
    UIStackView *main = [[UIStackView alloc] initWithArrangedSubviews:_senders];
    main.spacing = 10;
    main.distribution = UIStackViewDistributionFillEqually;

    UILabel *how = XRSNote(XRSL(@"没有 GitHub 也可以反馈：把图片直接发给作者。"));
    how.textAlignment = NSTextAlignmentCenter;
    UIButton *github = [UIButton buttonWithType:UIButtonTypeSystem];
    [github setTitle:XRSL(@"在 GitHub 上反馈") forState:UIControlStateNormal];
    [github addTarget:self action:@selector(openGitHub) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *page = [[UIStackView alloc] initWithArrangedSubviews:@[ _story, XRSNote(XRSL(@"报告里有版本、设置、已安装的插件和最近的崩溃记录，不含聊天内容和允许的应用。全文在下面。")), _text, main, how, github ]];
    page.axis = UILayoutConstraintAxisVertical;
    page.spacing = 12;
    [page setCustomSpacing:4 afterView:how];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:page];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [page.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12], [page.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [page.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20], [page.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
    ]];

    // 不用 cancelsTouchesInView：点空白收键盘，按钮照样能点
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self.view action:@selector(endEditing:)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];

    [XRSPrefs.shared reload];
    NSString *info = XRSProblemInfo();
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{      // 崩溃日志可能有好几 MB
        NSString *report = XRSWholeReport(info);
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf show:report]; });
    });
}

- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }

- (NSString *)story { return [_story.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }

// 复制、分享出去的都是这一份，图片里的二维码也是
- (NSString *)whole {
    NSString *story = [self story];
    return story.length ? [NSString stringWithFormat:@"%@\n\n%@", story, _report] : _report;
}

- (void)show:(NSString *)report {
    _report = report;
    _text.text = report;
    for (UIButton *b in _senders) b.enabled = YES;
}

- (void)saveImage {
    UIImageWriteToSavedPhotosAlbum(XRSReportImage([self story], _report), self, @selector(image:saved:context:), NULL);
}

- (void)image:(UIImage *)image saved:(NSError *)error context:(void *)context {
    if (!error) {
        [self say:XRSL(@"已存到相册") body:XRSL(@"把这张图发给作者。")];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:XRSL(@"图片没有存进相册") message:XRSL(@"可以直接分享图片。") preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"取消") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"分享图片") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self share:image]; }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)shareFile {
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"xrsylph-report.txt"];
    if (![self.whole writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
        [self say:XRSL(@"文件没有写成") body:XRSL(@"可以改用「复制」。")];
        return;
    }
    [self share:url];
}

- (void)share:(id)item {
    UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[ item ] applicationActivities:nil];
    a.popoverPresentationController.sourceView = _share;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)copyReport {
    UIPasteboard.generalPasteboard.string = self.whole;
    [self say:XRSL(@"已复制") body:XRSL(@"可以粘贴后发给作者。")];
}

- (void)openGitHub {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://github.com/%@/issues/new", kXRSRepo]] options:@{} completionHandler:nil];
}

- (void)say:(NSString *)title body:(NSString *)body {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:XRSL(@"好") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end
