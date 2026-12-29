#import "XRSPush.h"

static const int kContrast = 40;

BOOL XRSPlaceIsAbove(XRSPlace place) { return place == XRSPlaceTryAbove || place == XRSPlaceAbove; }
BOOL XRSPlaceIsSettled(XRSPlace place) { return place == XRSPlaceAbove || place == XRSPlaceBelow; }

int XRSBusyRows(const uint8_t *pixels, int width, int height, int bytesPerRow) {
    int busy = 0;
    for (int y = 0; y < height; y++) {
        const uint8_t *row = pixels + (size_t)y * bytesPerRow;
        int low = 255, high = 0;
        for (int x = 0; x < width; x++) {
            int v = row[x * 4 + 1];
            low = MIN(low, v);
            high = MAX(high, v);
        }
        if (high - low > kContrast) busy++;
    }
    return busy;
}

XRSPushResult XRSJudgePush(int before, int after, int rows) {
    if (before < 0 || after < 0 || rows <= 0 || before < rows * 0.15) return XRSPushUnsure;
    double left = after / (double)before;
    return left >= 0.7 ? XRSPushKept : left < 0.35 ? XRSPushLost : XRSPushUnsure;
}

XRSPlace XRSNextPlace(XRSPlace place, XRSPushResult result) {
    if (XRSPlaceIsSettled(place) || result == XRSPushUnsure) return place;
    if (place == XRSPlaceTryAbove) return result == XRSPushKept ? XRSPlaceAbove : XRSPlaceBelow;
    return result == XRSPushKept ? XRSPlaceBelow : XRSPlaceTryAbove;
}
