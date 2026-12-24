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
