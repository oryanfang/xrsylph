#import "XRSGeometry.h"

CGFloat XRSClampScale(CGFloat scale, CGFloat min, CGFloat max) { return MIN(MAX(scale, min), max); }

CGSize XRSCardSize(CGSize content, CGFloat scale) {
    return CGSizeMake(round(content.width * scale), round(content.height * scale));
}

CGRect XRSResizedFrame(CGRect old, CGSize size, BOOL leftHandle) {
    CGFloat x = leftHandle ? CGRectGetMaxX(old) - size.width : old.origin.x;
    return CGRectMake(x, old.origin.y, size.width, size.height);
}

CGRect XRSDraggedFrame(CGRect f, XRSBounds b) {
    CGFloat maxY = MAX(b.top, b.screen.height - f.size.height - b.edge);
    f.origin.y = MIN(MAX(f.origin.y, b.top), maxY);
    return f;
}

CGRect XRSSettledFrame(CGRect f, XRSBounds b) {
    f = XRSDraggedFrame(f, b);
    BOOL left = CGRectGetMidX(f) < b.screen.width / 2;
    f.origin.x = left ? b.edge : b.screen.width - f.size.width - b.edge;
    return f;
}

CGFloat XRSPushedOut(CGRect f, XRSBounds b) {
    // 按小窗宽度算：推出约六分之一开始收成图标，推出四成多松手才关。
    // 再远就不行了，手指按在小窗中间时会先碰到屏幕边
    CGFloat over = MAX(CGRectGetMaxX(f) - b.screen.width, -f.origin.x) / f.size.width;
    return XRSClampScale((over - 0.16) / 0.47, 0, 1);
}

BOOL XRSPushCloses(CGRect f, CGFloat velocityX, XRSBounds b) {
    if (XRSPushedOut(f, b) > 0.55) return YES;
    // 甩出去要真的用力，并且已经有一部分出了屏幕；往边上随手一放不算
    if (CGRectGetMaxX(f) > b.screen.width + b.edge && velocityX > 1500) return YES;
    return f.origin.x < -b.edge && velocityX < -1500;
}

static CGFloat XRSEase(CGFloat t) {
    t = XRSClampScale(t, 0, 1);
    return t * t * (3 - 2 * t);
}

CGFloat XRSGrownScale(CGRect f, CGFloat grow, XRSBounds b) { return 1 + (b.screen.width / f.size.width - 1) * grow; }

CGPoint XRSGrownCenter(CGRect f, CGFloat grow, XRSBounds b) {
    CGFloat scale = XRSGrownScale(f, grow, b), w = f.size.width * scale, h = f.size.height * scale;
    BOOL left = CGRectGetMidX(f) < b.screen.width / 2;
    CGFloat y = MIN(f.origin.y, MAX(0, b.screen.height - b.edge - h));
    return CGPointMake(left ? f.origin.x + w / 2 : CGRectGetMaxX(f) - w / 2, y + h / 2);
}

CGFloat XRSGrowForPull(CGRect f, CGFloat distance, BOOL bottom, XRSBounds b) {
    CGFloat room = b.screen.width - f.size.width;
    if (bottom) room *= f.size.height / f.size.width;
    return room > 0 ? XRSClampScale(distance / room, 0, 0.75) : 0;
}

CGFloat XRSGrowForHold(CGFloat seconds) { return 0.42 * XRSEase(seconds / 0.62); }

CGRect XRSFrameUnderCard(CGRect card, CGSize size, XRSBounds b) {
    CGFloat travel = b.screen.width - 2 * b.edge - card.size.width;
    CGFloat t = travel > 0 ? XRSClampScale((card.origin.x - b.edge) / travel, 0, 1) : 0.5;
    return CGRectMake(b.edge + t * (b.screen.width - 2 * b.edge - size.width), CGRectGetMaxY(card), size.width, size.height);
}

CGRect XRSPanelFrame(CGSize size, CGPoint place, XRSBounds b) {
    CGFloat dx = MAX(0, b.screen.width - 2 * b.edge - size.width);
    CGFloat dy = MAX(0, b.screen.height - b.edge - b.top - size.height);
    return CGRectMake(b.edge + dx * XRSClampScale(place.x, 0, 1), b.top + dy * XRSClampScale(place.y, 0, 1), size.width, size.height);
}

CGPoint XRSPanelPlace(CGRect f, XRSBounds b) {
    CGFloat dx = b.screen.width - 2 * b.edge - f.size.width;
    CGFloat dy = b.screen.height - b.edge - b.top - f.size.height;
    return CGPointMake(dx > 0 ? XRSClampScale((f.origin.x - b.edge) / dx, 0, 1) : 0.5,
                       dy > 0 ? XRSClampScale((f.origin.y - b.top) / dy, 0, 1) : 1);
}

CGRect XRSFrameAvoidingPanel(CGRect f, XRSBounds b, CGRect panel) {
    if (!CGRectIntersectsRect(CGRectInset(f, -b.edge, -b.edge), panel)) return f;
    CGFloat h = f.size.height;
    CGFloat above = CGRectGetMinY(panel) - b.edge - h, below = CGRectGetMaxY(panel) + b.edge;
    CGFloat maxY = MAX(b.top, b.screen.height - b.edge - h);
    CGFloat overAbove = b.top - above, overBelow = below - maxY;       // 大于 0 就是放不下的部分
    f.origin.y = overAbove <= 0 || overAbove <= overBelow ? MAX(b.top, above) : MIN(maxY, below);
    return f;
}

CGFloat XRSContentHeightAboveKeyboard(CGFloat height, CGFloat topInset, CGFloat keyboardTop, CGFloat min) {
    return MIN(height, MAX(min, keyboardTop - topInset));
}

XRSDropSide XRSDropSideForPoint(CGPoint p, CGPoint start, XRSDropSide current, XRSBounds b) {
    // 往哪个方向拖开都算，平着拖到边上也行。往上是想收起横幅，不算
    if (hypot(p.x - start.x, p.y - start.y) < 44 || p.y < start.y - 40) return XRSDropNone;
    CGFloat edge = current == XRSDropNone ? 120 : 138;
    if (p.x < edge) return XRSDropLeft;
    return p.x > b.screen.width - edge ? XRSDropRight : XRSDropNone;
}

XRSDropSide XRSDropSideForRelease(CGPoint p, CGPoint velocity, CGPoint start, XRSDropSide current, XRSBounds b) {
    XRSDropSide side = XRSDropSideForPoint(p, start, current, b);
    if (hypot(velocity.x, velocity.y) < 300) return side;
    // 往回甩同样按落点算，已经在边上也可以反悔
    return XRSDropSideForPoint(CGPointMake(p.x + velocity.x * 0.2, p.y + velocity.y * 0.2), start, current, b);
}

CGFloat XRSCollapseForDrag(CGPoint p, CGPoint start) {
    return XRSClampScale((hypot((p.x - start.x) * 0.6, p.y - start.y) - 14) / 120, 0, 1);
}

CGRect XRSDropWindowFrame(XRSDropSide side, CGFloat centerY, CGSize size, XRSBounds b) {
    CGFloat x = side == XRSDropLeft ? b.edge : b.screen.width - size.width - b.edge;
    return XRSDraggedFrame(CGRectMake(x, round(centerY - size.height / 2), size.width, size.height), b);
}

XRSHoldSpot XRSHoldSpotAt(CGPoint p, CGSize screen) {
    CGFloat fromCenter = p.x - screen.width / 2;
    if (p.y >= screen.height - 24 && fabs(fromCenter) <= 85) return XRSHoldBottom;
    if (p.y <= 54 && fromCenter <= -68) return XRSHoldTime;     // 灵动岛半宽约 63
    return XRSHoldNowhere;
}

static const CGFloat kPickMargin = 54;      // 最边上的图标中心离屏幕边缘至少这么远，算上放大和被推开的部分
static const CGFloat kPickGrow = 0.42, kPickSpread = 0.34, kPickWidth = 0.75;

static NSInteger XRSPickRoom(CGFloat distance) { return MAX(0, (NSInteger)floor((distance - kPickMargin) / kXRSPickSpacing)); }

NSInteger XRSPickCount(NSInteger count, CGFloat x, CGFloat width) { return MIN(count, 1 + XRSPickRoom(x) + XRSPickRoom(width - x)); }

NSInteger XRSPickHome(NSInteger count, CGFloat x, CGFloat width) {
    NSInteger others = MAX(0, count - 1), left = MIN(others / 2, XRSPickRoom(x));
    NSInteger right = MIN(others - left, XRSPickRoom(width - x));
    return MIN(others - right, XRSPickRoom(x));
}

NSArray *XRSPickOrder(NSArray *items, NSInteger home) {
    if (!items.count) return items;
    NSMutableArray *out = [NSMutableArray arrayWithObject:items[0]];
    NSInteger left = home, right = (NSInteger)items.count - 1 - home;
    for (NSUInteger i = 1; i < items.count; i++) {
        // 右边已经比左边多、左边还有位置时放左边
        BOOL toRight = right > 0 && (left <= 0 || (home - left) >= ((NSInteger)items.count - 1 - home - right));
        if (toRight) {
            [out addObject:items[i]];
            right--;
        } else {
            [out insertObject:items[i] atIndex:0];
            left--;
        }
    }
    return out;
}

XRSPickItem XRSPickItemAt(NSInteger index, CGFloat focus, CGFloat fingerX) {
    CGFloat u = index - focus;
    // 位置是放大曲线的累积，手指移动时每个图标都平滑地让开
    CGFloat push = kPickSpread * kPickWidth * sqrt(M_PI / 2) * erf(u / (kPickWidth * M_SQRT2));
    return (XRSPickItem){fingerX + kXRSPickSpacing * (u + push), 1 + kPickGrow * exp(-u * u / (2 * kPickWidth * kPickWidth))};
}

NSInteger XRSPickIndex(CGFloat focus, NSInteger current) {
    if (current >= 0 && fabs(focus - current) < 0.62) return current;
    return lround(focus);
}
