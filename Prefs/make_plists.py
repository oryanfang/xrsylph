#!/usr/bin/env python3
# 生成设置页的 plist 和中英文字符串。改设置页就改这里，然后运行：python3 Prefs/make_plists.py
# 偏好键和 Shared/XRSPrefs.h 保持一致。缺英文翻译会报错。
import os, plistlib, re

DOMAIN = "com.xyrith.xrsylph"
NOTIFY = DOMAIN + "/prefschanged"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "Resources")
VERSION = next(l.split(":", 1)[1].strip() for l in open(os.path.join(HERE, "..", "control")) if l.startswith("Version:"))


def group(label=None, footer=None):
    d = {"cell": "PSGroupCell"}
    if label: d["label"] = label
    if footer: d["footerText"] = footer
    return d

def pref(d, key, default):
    d.update(key=key, default=default, defaults=DOMAIN, PostNotification=NOTIFY)
    return d

def switch(label, key, default):
    return pref({"cell": "PSSwitchCell", "label": label}, key, default)

def slider(label, key, default, lo, hi):
    return pref({"cell": "PSStaticTextCell", "cellClass": "XRSSliderCell", "label": label, "min": lo, "max": hi, "height": 52}, key, default)

def choice(label, key, values, titles, default):
    return pref({"cell": "PSLinkListCell", "detail": "PSListItemsController", "label": label, "validValues": values, "validTitles": titles}, key, default)

def value(label, text):
    return {"cell": "PSTitleValueCell", "label": label, "get": "xrsStaticValue:", "xrsValue": text}

def button(label, action):
    return {"cell": "PSButtonCell", "label": label, "action": action}


PAGES = {
    "Root": ("xrsylph", [
        group(),
        {"cell": "PSStaticTextCell", "cellClass": "XRSPreviewCell", "height": 236},
        group(),
        switch("启用悬浮窗", "enabled", True),
        group("小窗", "下次打开小窗时生效。调整默认大小后，各应用单独记住的大小会清除。"),
        slider("默认大小", "defaultScale", 0.46, 0.36, 0.62),
        slider("高度", "heightRatio", 0.68, 0.5, 0.9),
        group(None, "拖动小窗底部的角可以缩放。打开后，每个应用分别保留上次的大小，不使用默认大小。"),
        switch("记住每个应用的大小", "rememberScale", True),
        group("通知 · 测试版", "长按所选应用的通知横幅，横幅会缩成小球；拖到屏幕左侧或右侧松手，在小窗中打开这条消息。下拉展开通知不受影响。"),
        switch("长按通知打开小窗", "bannerBall", False),
        {"cell": "PSLinkCell", "label": "允许的应用", "detail": "XRSAppListController"},
        group(None, "收到通知时先在后台启动应用，小窗打开更快。通知横幅消失后仍未打开小窗时，结束由此启动的应用。耗电量会增加。"),
        switch("提前启动应用", "prelaunch", True),
        group(),
        {"cell": "PSLinkCell", "label": "关于", "detail": "XRSSubListController", "plistName": "About"},
    ]),
    "About": ("关于", [
        group(None, "只在 iOS 17.3.1 上测试过。"),
        value("版本", VERSION),
        value("作者", "xyrith"),
        value("适用系统", "iOS 17"),
        value("越狱环境", "roothide"),
        group(),
        choice("语言", "prefsLanguage", [0, 1, 2], ["跟随系统", "中文", "English"], 0),
        group(None, "包含插件版本、系统版本、机型和设置，不包含应用名单和个人数据。"),
        button("复制问题信息", "xrsCopyInfo"),
        group(),
        button("重置所有设置", "xrsResetAll"),
    ]),
}

# 代码里用到的文字
CODE_STRINGS = ["推荐", "已复制", "好", "取消", "重置", "所有设置将恢复为默认值。"]

EN = {
    "通知 · 测试版": "Notifications · Beta",
    "长按所选应用的通知横幅，横幅会缩成小球；拖到屏幕左侧或右侧松手，在小窗中打开这条消息。下拉展开通知不受影响。":
        "Touch and hold a notification banner from an allowed app to shrink it into a ball. Drop it on the left or right side of the screen to open the message in a floating window. Pulling down to expand a notification still works as usual.",
    "长按通知打开小窗": "Hold Notification to Open Window",
    "允许的应用": "Allowed Apps",
    "收到通知时先在后台启动应用，小窗打开更快。通知横幅消失后仍未打开小窗时，结束由此启动的应用。耗电量会增加。":
        "Launches the app in the background when a notification arrives so the window opens faster. If no window is opened before the banner disappears, the app launched this way is closed. Uses more battery.",
    "提前启动应用": "Launch Apps Early",
    "启用悬浮窗": "Enable Floating Window",
    "小窗": "Window",
    "下次打开小窗时生效。调整默认大小后，各应用单独记住的大小会清除。":
        "Takes effect the next time a window opens. Changing the default size clears the size remembered for each app.",
    "默认大小": "Default Size",
    "高度": "Height",
    "拖动小窗底部的角可以缩放。打开后，每个应用分别保留上次的大小，不使用默认大小。":
        "Drag a bottom corner of the window to resize it. When this is on, each app keeps its last size instead of using the default.",
    "记住每个应用的大小": "Remember Size for Each App",
    "关于": "About",
    "只在 iOS 17.3.1 上测试过。": "Only tested on iOS 17.3.1.",
    "版本": "Version", "作者": "Author", "适用系统": "Supported System", "越狱环境": "Jailbreak",
    "语言": "Language", "跟随系统": "System Default", "中文": "中文",
    "包含插件版本、系统版本、机型和设置，不包含应用名单和个人数据。":
        "Includes the tweak version, system version, device model, and settings. Does not include your app list or personal data.",
    "复制问题信息": "Copy Diagnostic Information",
    "重置所有设置": "Reset All Settings",
    "推荐": "Recommended", "已复制": "Copied", "好": "OK", "取消": "Cancel", "重置": "Reset",
    "所有设置将恢复为默认值。": "All settings will return to their defaults.",
}

used = set(CODE_STRINGS)
for name, (title, items) in PAGES.items():
    used.add(title)
    for it in items:
        used.update(it[k] for k in ("label", "footerText") if k in it)
        used.update(it.get("validTitles", []))
missing = sorted(s for s in used if re.search(r"[\u4e00-\u9fff]", s) and s not in EN)
unused = sorted(s for s in EN if s not in used)
if missing or unused:
    raise SystemExit("缺英文：%s\n多余：%s" % (missing, unused))


def write_plist(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f: plistlib.dump(obj, f, sort_keys=False)

for name, (title, items) in PAGES.items():
    write_plist(os.path.join(OUT, name + ".plist"), {"title": title, "items": items})
write_plist(os.path.join(OUT, "Info.plist"), {
    "CFBundleDevelopmentRegion": "zh_CN", "CFBundleExecutable": "xrsylphPrefs", "CFBundleIdentifier": DOMAIN + ".prefs",
    "CFBundleInfoDictionaryVersion": "6.0", "CFBundlePackageType": "BNDL", "CFBundleShortVersionString": VERSION,
    "CFBundleVersion": "1", "NSPrincipalClass": "XRSRootListController"})
write_plist(os.path.join(HERE, "layout/Library/PreferenceLoader/Preferences/xrsylph.plist"), {
    "entry": {"bundle": "xrsylphPrefs", "cell": "PSLinkCell", "detail": "XRSRootListController", "isController": True, "label": "xrsylph"}})

esc = lambda s: s.replace("\\", "\\\\").replace('"', '\\"')
for lang, table in (("en", EN), ("zh-Hans", {k: k for k in EN})):
    path = os.path.join(OUT, lang + ".lproj", "Localizable.strings")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for k, v in table.items(): f.write('"%s" = "%s";\n' % (esc(k), esc(v)))
print("ok", VERSION)
