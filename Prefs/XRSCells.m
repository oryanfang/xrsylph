#import "XRSCells.h"
#import "XRSGeometry.h"
#import "XRSLocalize.h"
#import "XRSPrefs.h"

NSString *const XRSLiveValueNotification = @"XRSLiveValueNotification";

static CGFloat XRSCurrentValue(NSString *key) {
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
    fill(full, 60, UIColor.secondarySystemGroupedBackgroundColor);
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
    fill(CGRectMake(CGRectGetMidX(w) - 22, w.origin.y + 10, 44, 8), 4, accent);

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
    _preview.ratio = XRSPrefs.shared.heightRatio;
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
