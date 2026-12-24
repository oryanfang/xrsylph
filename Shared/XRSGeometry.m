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

CGRect XRSFrameAvoidingKeyboard(CGRect f, XRSBounds b, CGFloat keyboardTop) {
    CGFloat limit = keyboardTop - b.edge;
    if (CGRectGetMaxY(f) <= limit) return f;
    f.origin.y = MAX(b.top, limit - f.size.height);
    return f;
}

static const CGFloat kZoneWidth = 110, kZoneTop = 110;     // kZoneTop 从 top 往下算，要低过横幅

CGRect XRSDropZoneFrame(XRSDropSide side, XRSBounds b) {
    CGFloat y = b.top + kZoneTop, height = b.screen.height - y - b.edge * 5;
    if (side == XRSDropLeft) return CGRectMake(b.edge, y, kZoneWidth, height);
    if (side == XRSDropRight) return CGRectMake(b.screen.width - b.edge - kZoneWidth, y, kZoneWidth, height);
    return CGRectNull;
}

XRSDropSide XRSDropSideForPoint(CGPoint p, XRSBounds b) {
    if (p.y < b.top + kZoneTop) return XRSDropNone;
    if (p.x <= b.edge + kZoneWidth) return XRSDropLeft;
    if (p.x >= b.screen.width - b.edge - kZoneWidth) return XRSDropRight;
    return XRSDropNone;
}
