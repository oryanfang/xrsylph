// 长按主屏幕图标，菜单里多一项「小窗打开」。这是用户自己点的，不会误开，所以不看允许的应用，全部显示。
// 菜单项来自 SBIconView 的 applicationShortcutItems，点按后走 activateShortcut:…，认出自己的 type 再处理。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRSDebug.h"
#import "XRSIconMenu.h"
#import "XRSPrefs.h"
#import "XRSWindowController.h"

@interface SBSApplicationShortcutItem : NSObject
- (NSString *)type;
- (void)setType:(NSString *)type;
- (void)setLocalizedTitle:(NSString *)title;
- (void)setIcon:(id)icon;
- (void)setBundleIdentifierToLaunch:(NSString *)bundleID;
@end
@interface SBSApplicationShortcutSystemPrivateIcon : NSObject
- (instancetype)initWithSystemImageName:(NSString *)name;
@end
@interface SBIcon : NSObject
- (NSString *)applicationBundleID;
@end
@interface SBIconView : UIView
- (SBIcon *)icon;
- (BOOL)isEditing;
@end

static NSString *const kType = @"com.xyrith.xrsylph.open";

%group IconMenu
%hook SBIconView
- (NSArray *)applicationShortcutItems {
    NSArray *items = %orig;
    XRSPrefs *prefs = XRSPrefs.shared;
    if (!prefs.iconMenu || [self isEditing]) return items;
    SBIcon *icon = [self icon];
    NSString *bundleID = [icon respondsToSelector:@selector(applicationBundleID)] ? [icon applicationBundleID] : nil;
    if (!bundleID.length) return items;        // 文件夹、网页书签
    SBSApplicationShortcutItem *item = [NSClassFromString(@"SBSApplicationShortcutItem") new];
    [item setType:kType];
    [item setLocalizedTitle:prefs.chinese ? @"小窗打开" : @"Open in Window"];
    [item setIcon:[[NSClassFromString(@"SBSApplicationShortcutSystemPrivateIcon") alloc] initWithSystemImageName:@"macwindow.on.rectangle"]];
    [item setBundleIdentifierToLaunch:bundleID];
    return [items ?: @[] arrayByAddingObject:item];
}

+ (void)activateShortcut:(SBSApplicationShortcutItem *)item withBundleIdentifier:(NSString *)bundleID forIconView:(id)iconView {
    NSString *type = [item respondsToSelector:@selector(type)] ? [item type] : nil;
    if (![type isEqualToString:kType] || !bundleID) {
        %orig;
        return;
    }
    XRSDebugLog(@"[menu] open %@", bundleID);
    // 等菜单收起，小窗不和它的动画挤在一起
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [XRSWindowController.shared openBundleID:bundleID]; });
}
%end
%end

void XRSIconMenuInit(void) {
    Class view = NSClassFromString(@"SBIconView"), item = NSClassFromString(@"SBSApplicationShortcutItem");
    BOOL ok = class_getInstanceMethod(view, @selector(applicationShortcutItems)) && class_getInstanceMethod(view, @selector(icon)) && class_getInstanceMethod(view, @selector(isEditing))
        && class_getClassMethod(view, @selector(activateShortcut:withBundleIdentifier:forIconView:))
        && class_getInstanceMethod(item, @selector(setType:)) && class_getInstanceMethod(item, @selector(setLocalizedTitle:))
        && class_getInstanceMethod(item, @selector(setIcon:)) && class_getInstanceMethod(item, @selector(setBundleIdentifierToLaunch:))
        && class_getInstanceMethod(NSClassFromString(@"SBSApplicationShortcutSystemPrivateIcon"), @selector(initWithSystemImageName:));
    XRSDebugLog(@"[menu] available=%d", ok);
    if (ok) %init(IconMenu);
}
