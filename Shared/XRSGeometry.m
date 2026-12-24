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
    if (p.y - start.y < 70 && fabs(p.x - start.x) < 150) return XRSDropNone;
    CGFloat edge = current == XRSDropNone ? 88 : 106;
    if (p.x < edge) return XRSDropLeft;
    return p.x > b.screen.width - edge ? XRSDropRight : XRSDropNone;
}

CGFloat XRSCollapseForDrag(CGPoint p, CGPoint start) {
    return XRSClampScale((hypot((p.x - start.x) * 0.6, p.y - start.y) - 14) / 120, 0, 1);
}

CGRect XRSDropWindowFrame(XRSDropSide side, CGFloat centerY, CGSize size, XRSBounds b) {
    CGFloat x = side == XRSDropLeft ? b.edge : b.screen.width - size.width - b.edge;
    return XRSDraggedFrame(CGRectMake(x, round(centerY - size.height / 2), size.width, size.height), b);
}
