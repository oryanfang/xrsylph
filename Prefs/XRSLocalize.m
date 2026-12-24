#import "XRSLocalize.h"
#import "XRSPrefs.h"

@interface XRSBundleToken : NSObject
@end
@implementation XRSBundleToken
@end

NSString *XRSL(NSString *text) {
    if (!text.length) return text;
    NSInteger lang = XRSPrefs.shared.language;
    if (lang == 0) lang = [NSLocale.preferredLanguages.firstObject hasPrefix:@"zh"] ? 1 : 2;
    if (lang == 1) return text;
    static NSBundle *en;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ en = [NSBundle bundleWithPath:[[NSBundle bundleForClass:XRSBundleToken.class] pathForResource:@"en" ofType:@"lproj"]]; });
    return [en localizedStringForKey:text value:text table:nil] ?: text;
}
