#import "XRSCells.h"
#import "XRSGeometry.h"
#import "XRSLocalize.h"
#import "XRSPrefs.h"
#import <notify.h>

NSString *const XRSLiveValueNotification = @"XRSLiveValueNotification";

static CGFloat XRSCurrentValue(NSString *key) {
    XRSPrefs *p = XRSPrefs.shared;
    if ([key isEqualToString:kXRSFitContent]) return p.fitContent;
    if ([key isEqualToString:kXRSTimeLayout]) return p.timeRow;
    if ([key isEqualToString:kXRSPickStyle]) return p.pickStyle;
    if ([key isEqualToString:kXRSPickTheme]) return p.pickTheme;
    return [key isEqualToString:kXRSHeightRatio] ? XRSPrefs.shared.heightRatio : XRSPrefs.shared.defaultScale;
}

@implementation XRSSliderCell {
    UILabel *_name, *_value;
    UISlider *_slider;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _name = [UILabel new];
        _value = [UILabel new];
        _value.textAlignment = NSTextAlignmentRight;
        _value.textColor = UIColor.secondaryLabelColor;
        _value.numberOfLines = 2;
        _slider = [UISlider new];
        [_slider addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(commit) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        for (UIView *v in @[_name, _value, _slider]) [self.contentView addSubview:v];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveValue:) name:XRSLiveValueNotification object:nil];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    _name.text = specifier.name;
    _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _slider.minimumValue = [[specifier propertyForKey:@"min"] floatValue];
    _slider.maximumValue = [[specifier propertyForKey:@"max"] floatValue];
    _slider.value = XRSCurrentValue([specifier propertyForKey:@"key"]);
    _slider.accessibilityLabel = specifier.name;
    [self showValue];
}

// 点了档位时，滑块跟过去
- (void)liveValue:(NSNotification *)note {
    NSNumber *v = note.object[[self.specifier propertyForKey:@"key"]];
    if (!v || _slider.isTracking) return;
    [_slider setValue:v.floatValue animated:YES];
    [self showValue];
}

// 按整数百分比取值，显示的数和存的数一致
- (double)rounded { return round(_slider.value * 100) / 100; }

- (void)showValue {
    double v = [self rounded];
    NSString *percent = [NSString stringWithFormat:@"%.0f%%", v * 100];
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:percent attributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular]}];
    if (fabs(v - [[self.specifier propertyForKey:@"default"] doubleValue]) < 0.001)
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:XRSL(@"推荐")]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:10], NSForegroundColorAttributeName: UIColor.tertiaryLabelColor}]];
    _value.attributedText = s;
    _slider.accessibilityValue = percent;
}

- (void)changed {
    [self showValue];
    [NSNotificationCenter.defaultCenter postNotificationName:XRSLiveValueNotification object:@{[self.specifier propertyForKey:@"key"]: @([self rounded])}];
}

// 松手才写入，拖动过程不反复写盘
- (void)commit {
    NSString *key = [self.specifier propertyForKey:@"key"];
    XRSWritePref(key, @([self rounded]), YES);
    [XRSPrefs.shared reload];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = CGRectInset(self.contentView.bounds, 16, 0);
    CGFloat nameWidth = MIN(MAX(84, ceil([_name sizeThatFits:b.size].width)), b.size.width * 0.36), valueWidth = 72;
    _name.frame = CGRectMake(b.origin.x, 0, nameWidth, b.size.height);
    _value.frame = CGRectMake(CGRectGetMaxX(b) - valueWidth, 0, valueWidth, b.size.height);
    CGFloat x = CGRectGetMaxX(_name.frame) + 12;
    _slider.frame = CGRectMake(x, 0, CGRectGetMinX(_value.frame) - 8 - x, b.size.height);
}
@end

@implementation XRSPresetCell {
    UISegmentedControl *_segments;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _segments = [UISegmentedControl new];
        [_segments addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
        [self.contentView addSubview:_segments];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveValue:) name:XRSLiveValueNotification object:nil];
    }
    return self;
}

- (NSArray<NSNumber *> *)values { return [self.specifier propertyForKey:@"validValues"]; }

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    [_segments removeAllSegments];
    NSArray<NSString *> *titles = [specifier propertyForKey:@"validTitles"];
    for (NSUInteger i = 0; i < titles.count; i++) [_segments insertSegmentWithTitle:XRSL(titles[i]) atIndex:i animated:NO];
    [self highlightPreset:XRSCurrentValue([specifier propertyForKey:@"key"])];
}

- (void)highlightPreset:(double)value {
    NSUInteger i = [self.values indexOfObjectPassingTest:^BOOL(NSNumber *v, NSUInteger idx, BOOL *stop) { return fabs(v.doubleValue - value) < 0.005; }];
    _segments.selectedSegmentIndex = i == NSNotFound ? UISegmentedControlNoSegment : (NSInteger)i;
}

- (void)changed {
    NSString *key = [self.specifier propertyForKey:@"key"];
    NSNumber *v = self.values[_segments.selectedSegmentIndex];
    [NSNotificationCenter.defaultCenter postNotificationName:XRSLiveValueNotification object:@{key: v}];
    XRSWritePref(key, v, YES);
    [XRSPrefs.shared reload];
}

- (void)liveValue:(NSNotification *)note {
    NSNumber *v = note.object[[self.specifier propertyForKey:@"key"]];
    if (v) [self highlightPreset:v.doubleValue];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    _segments.frame = CGRectMake(16, (b.size.height - 32) / 2, b.size.width - 32, 32);
}
@end

@implementation XRSMenuCell {
    UILabel *_name;
    UIButton *_button;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _name = [UILabel new];
        _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        UIButtonConfiguration *look = UIButtonConfiguration.plainButtonConfiguration;
        look.image = [UIImage systemImageNamed:@"chevron.up.chevron.down" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightMedium]];
        look.imagePlacement = NSDirectionalRectEdgeTrailing;
        look.imagePadding = 5;
        look.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 16);
        look.baseForegroundColor = UIColor.secondaryLabelColor;
        _button = [UIButton buttonWithConfiguration:look primaryAction:nil];
        _button.showsMenuAsPrimaryAction = YES;
        [self.contentView addSubview:_name];
        [self.contentView addSubview:_button];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.hidden = YES;
    _name.text = specifier.name;
    [self showCurrent];
}

- (void)showCurrent {
    NSString *key = [self.specifier propertyForKey:@"key"];
    NSArray<NSNumber *> *values = [self.specifier propertyForKey:@"validValues"];
    NSArray<NSString *> *titles = [self.specifier propertyForKey:@"validTitles"];
    NSInteger current = (NSInteger)XRSCurrentValue(key);
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < values.count; i++) {
        NSNumber *value = values[i];
        NSString *title = XRSL(titles[i]);
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *a) {
            XRSWritePref(key, value, YES);
            [XRSPrefs.shared reload];
            // 示意图里小窗的形状跟着变
            if ([key isEqualToString:kXRSFitContent]) [NSNotificationCenter.defaultCenter postNotificationName:XRSLiveValueNotification object:@{kXRSHeightRatio: @(XRSPrefs.shared.shownRatio)}];
            [weakSelf showCurrent];
        }];
        if (value.integerValue == current) {
            action.state = UIMenuElementStateOn;
            NSDictionary *font = @{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleBody]};
            UIButtonConfiguration *look = _button.configuration;
            look.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:font];
            _button.configuration = look;
        }
        [actions addObject:action];
    }
    _button.menu = [UIMenu menuWithChildren:actions];
    _button.accessibilityLabel = _name.text;
    _button.accessibilityValue = _button.configuration.attributedTitle.string;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    CGFloat width = MIN(ceil([_button sizeThatFits:b.size].width), b.size.width * 0.6);
    _button.frame = CGRectMake(b.size.width - width, 0, width, b.size.height);
    _name.frame = CGRectMake(16, 0, b.size.width - width - 16, b.size.height);
}
@end

@interface XRSPreviewView : UIView
@property (nonatomic) CGFloat scale, ratio;
@end

@implementation XRSPreviewView
- (void)drawRect:(CGRect)rect {
    CGSize screen = CGSizeMake(430, 932);
    CGFloat k = (self.bounds.size.height - 16) / screen.height;
    CGPoint o = CGPointMake((self.bounds.size.width - screen.width * k) / 2, 8);
    CGRect (^map)(CGRect) = ^CGRect(CGRect r) { return CGRectMake(o.x + r.origin.x * k, o.y + r.origin.y * k, r.size.width * k, r.size.height * k); };
    void (^fill)(CGRect, CGFloat, UIColor *) = ^(CGRect r, CGFloat radius, UIColor *color) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:map(r) cornerRadius:radius * k] fill];
    };
    CGRect full = {CGPointZero, screen};
    fill(full, 60, UIColor.tertiarySystemGroupedBackgroundColor);
    // 主 App 用几条灰线示意
    for (int i = 0; i < 7; i++) fill(CGRectMake(32, 130 + i * 108, i % 2 ? 250 : 340, 26), 13, UIColor.quaternarySystemFillColor);
    fill(CGRectMake(152, 14, 126, 37), 18.5, UIColor.systemFillColor);

    CGSize size = XRSCardSize(CGSizeMake(screen.width, screen.height * self.ratio), self.scale);
    XRSBounds b = {screen, 67, 8};
    CGRect w = XRSSettledFrame(CGRectMake(300, 150, size.width, size.height), b);
    UIColor *accent = [UIColor colorWithRed:0.20 green:0.80 blue:0.86 alpha:1];
    fill(w, 14, UIColor.systemBackgroundColor);
    fill(w, 14, [accent colorWithAlphaComponent:0.18]);
    [accent setStroke];
    UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:map(w) cornerRadius:14 * k];
    border.lineWidth = 1.5;
    [border stroke];

    [UIColor.separatorColor setStroke];
    UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:map(full) cornerRadius:60 * k];
    outline.lineWidth = 1;
    [outline stroke];
}
@end

@implementation XRSPreviewCell {
    XRSPreviewView *_preview;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _preview = [XRSPreviewView new];
        _preview.backgroundColor = UIColor.clearColor;
        _preview.contentMode = UIViewContentModeRedraw;
        _preview.isAccessibilityElement = NO;
        [self.contentView addSubview:_preview];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveValue:) name:XRSLiveValueNotification object:nil];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    _preview.scale = XRSPrefs.shared.defaultScale;
    _preview.ratio = XRSPrefs.shared.shownRatio;
    [_preview setNeedsDisplay];
}

- (void)liveValue:(NSNotification *)note {
    NSDictionary *d = note.object;
    if (d[kXRSDefaultScale]) _preview.scale = [d[kXRSDefaultScale] doubleValue];
    if (d[kXRSHeightRatio]) _preview.ratio = [d[kXRSHeightRatio] doubleValue];
    [_preview setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _preview.frame = self.contentView.bounds;
}
@end

@implementation XRSAppCountCell {
    UILabel *_count;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (!_count) {
        _count = [UILabel new];
        _count.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _count.textColor = UIColor.secondaryLabelColor;
        [self.contentView addSubview:_count];
    }
    NSUInteger n = XRSPrefs.shared.apps.count;
    _count.text = n ? [NSString stringWithFormat:@"%lu", (unsigned long)n] : nil;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = [_count sizeThatFits:self.contentView.bounds.size];
    _count.frame = CGRectMake(self.contentView.bounds.size.width - s.width - 8, 0, s.width, self.contentView.bounds.size.height);
}
@end

@implementation XRSCheckCell
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    BOOL on = [[specifier propertyForKey:@"xrsChecked"] boolValue];
    self.accessoryType = on ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    self.accessibilityTraits = on ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
}
// 按钮行默认是蓝字，这里要和普通行一样
- (void)layoutSubviews {
    [super layoutSubviews];
    self.textLabel.textColor = UIColor.labelColor;
}
@end

@implementation XRSHomeCell {
    UIView *_left, *_right;
    XRSPreviewView *_preview;
    UILabel *_name, *_hint;
    UISwitch *_enable;
    UIButton *_try;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _left = [UIView new];
    _right = [UIView new];
    for (UIView *v in @[_left, _right]) {
        v.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
        v.layer.cornerRadius = 16;
        v.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:v];
    }
    _preview = [XRSPreviewView new];
    _preview.backgroundColor = UIColor.clearColor;
    _preview.contentMode = UIViewContentModeRedraw;
    [_left addSubview:_preview];
    _name = [UILabel new];
    _name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _hint = [UILabel new];
    _hint.font = [UIFont systemFontOfSize:13];
    _hint.textColor = UIColor.secondaryLabelColor;
    _hint.numberOfLines = 0;
    _enable = [UISwitch new];
    [_enable addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
    UIButtonConfiguration *c = [UIButtonConfiguration grayButtonConfiguration];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *m = [a mutableCopy];
        m[NSFontAttributeName] = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        return m;
    };
    _try = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [_try addTarget:self action:@selector(tryIt) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in @[_name, _hint, _enable, _try]) [_right addSubview:v];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveValue:) name:XRSLiveValueNotification object:nil];
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.textLabel.text = nil;
    XRSPrefs *p = XRSPrefs.shared;
    _preview.scale = p.defaultScale;
    _preview.ratio = p.shownRatio;
    [_preview setNeedsDisplay];
    _name.text = XRSL(@"启用");
    _enable.accessibilityLabel = _name.text;
    _hint.text = XRSL(p.apps.count ? @"按住通知横幅，拖到屏幕两侧松手" : @"先选择允许的应用");
    UIButtonConfiguration *c = _try.configuration;
    c.title = XRSL(@"体验");
    _try.configuration = c;
    _enable.on = p.enabled;
    [self showEnabled];
    [self setNeedsLayout];
}

- (void)showEnabled {
    _try.enabled = _enable.on;
    _preview.alpha = _enable.on ? 1 : 0.4;
}

- (void)toggle {
    XRSWritePref(kXRSEnabled, @(_enable.on), YES);
    [XRSPrefs.shared reload];
    [UIView animateWithDuration:0.2 animations:^{ [self showEnabled]; }];
}

- (void)tryIt { notify_post(XRS_TRY_BANNER); }

- (void)liveValue:(NSNotification *)note {
    NSDictionary *d = note.object;
    if (d[kXRSDefaultScale]) _preview.scale = [d[kXRSDefaultScale] doubleValue];
    if (d[kXRSHeightRatio]) _preview.ratio = [d[kXRSHeightRatio] doubleValue];
    [_preview setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.backgroundView.hidden = YES;       // 不要系统画的整行底色，只留两张卡
    CGSize s = self.contentView.bounds.size;
    CGFloat gap = 12, inset = 16, width = floor((s.width - gap) / 2), height = s.height - 4;
    _left.frame = CGRectMake(0, 0, width, height);
    _right.frame = CGRectMake(width + gap, 0, width, height);
    _preview.frame = CGRectInset(_left.bounds, 0, 6);
    CGFloat inner = width - inset * 2;
    CGSize sw = _enable.intrinsicContentSize;
    _enable.frame = CGRectMake(width - inset - sw.width, inset, sw.width, sw.height);
    _name.frame = CGRectMake(inset, inset, inner - sw.width - 6, sw.height);
    _try.frame = CGRectMake(inset, height - inset - 38, inner, 38);
    CGFloat top = CGRectGetMaxY(_enable.frame) + 14;
    CGFloat fit = [_hint sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
    _hint.frame = CGRectMake(inset, top, inner, MIN(fit, CGRectGetMinY(_try.frame) - 8 - top));
}
@end
