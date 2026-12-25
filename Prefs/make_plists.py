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

# 几档固定数值，和同一个键的滑块联动
def presets(key, values, titles, default):
    return pref({"cell": "PSStaticTextCell", "cellClass": "XRSPresetCell", "validValues": values, "validTitles": titles, "height": 52}, key, default)

def choice(label, key, values, titles, default):
    return pref({"cell": "PSLinkListCell", "detail": "PSListItemsController", "label": label, "validValues": values, "validTitles": titles}, key, default)

# 某个开关打开后才显示，键名前加「!」表示关闭时才显示
def requires(key, item):
    item["xrsRequires"] = key
    return item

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
        group("小窗大小"),
        presets("defaultScale", [0.30, 0.36, 0.46, 0.56], ["迷你", "小", "中", "大"], 0.36),
        group(),
        {"cell": "PSLinkCell", "label": "手势", "detail": "XRSSubListController", "plistName": "Gestures"},
        group("键盘", "悬浮：键盘缩小，可以拖动和缩放。拼接：键盘缩小，接在小窗下方，跟着小窗移动。原生：系统大小，固定在屏幕底部。下次弹出键盘时生效。"),
        choice("键盘样式", "keyboardStyle", [0, 1, 2], ["悬浮", "拼接", "原生"], 0),
        group(None, "拖动通知横幅和小窗时的刷新率，下次拖动时生效。支持 ProMotion 的机型默认 120 Hz，其他机型默认 60 Hz。低电量模式下始终为 60 Hz。"),
        choice("刷新率", "frameRate", [60, 120], ["60 Hz", "120 Hz"], 120),
        group("通知 · 测试版", "长按所选应用的通知横幅，拖到屏幕左侧或右侧松手，在小窗中打开这条消息。下拉展开通知不受影响。"),
        switch("长按通知打开小窗", "bannerBall", False),
        {"cell": "PSLinkCell", "label": "允许的应用", "detail": "XRSAppListController"},
        group(None, "收到通知时先在后台启动应用，小窗打开更快。通知横幅消失后仍未打开小窗时，结束由此启动的应用。耗电量会增加。"),
        switch("提前启动应用", "prelaunch", True),
        group(),
        {"cell": "PSLinkCell", "label": "高级", "detail": "XRSSubListController", "plistName": "Advanced"},
        {"cell": "PSLinkCell", "label": "关于", "detail": "XRSSubListController", "plistName": "About"},
    ]),
    # 每类默认只能选一种，打开高级里的「允许多个手势」后换成各自的开关
    "Gestures": ("手势", [
        group("移动", "按住小窗任意位置后拖动。标题栏可以直接拖动。底部输入栏不能用来拖动。"),
        group("关闭", "推出屏幕侧边：把小窗推出屏幕左侧或右侧，或用力向外甩。双击标题栏：在标题栏中间快速点两下。"),
        requires("!multiGestures", choice("关闭手势", "closeGesture", [0, 1], ["推出屏幕侧边", "双击标题栏"], 0)),
        requires("multiGestures", switch("推出屏幕侧边", "pushClose", True)),
        requires("multiGestures", switch("双击标题栏", "doubleTapClose", True)),
        group("全屏", "拉动边缘：按住小窗靠屏幕中间的一边或下边，向外拉。按住标题栏：按住不动，小窗逐渐变大。振动后松手进入全屏，提前松手恢复原状。"),
        requires("!multiGestures", choice("全屏手势", "fullGesture", [0, 1], ["拉动边缘", "按住标题栏"], 0)),
        requires("multiGestures", switch("拉动边缘", "pullFull", True)),
        requires("multiGestures", switch("按住标题栏", "holdFull", True)),
    ]),
    # 自定义大小和拖角缩放有意放得深，首页不提：保留功能，但不引导使用
    "Advanced": ("高级", [
        group(None, "打开后，「手势」中的关闭和全屏可以同时使用多种手势。"),
        switch("允许多个手势", "multiGestures", False),
        group(),
        switch("自定义大小", "customSize", False),
        requires("customSize", group()),
        requires("customSize", {"cell": "PSStaticTextCell", "cellClass": "XRSPreviewCell", "height": 236}),
        requires("customSize", group(None, "高度在下次打开小窗时生效。")),
        requires("customSize", slider("大小", "defaultScale", 0.36, 0.30, 0.62)),
        requires("customSize", slider("高度", "heightRatio", 0.68, 0.5, 0.9)),
        requires("customSize", group(None, "每个应用分别记住大小，下次打开小窗时生效。")),
        requires("customSize", switch("拖角缩放", "dragResize", False)),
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
CODE_STRINGS = ["重新启用", "SpringBoard 连续三次启动后很快退出，插件已自动停用。重新启用后立即生效；再次出现时，请先停用最近安装的其他插件再试。",
                "推荐", "已复制", "好", "取消", "重置", "所有设置将恢复为默认值。"]

EN = {
    "通知 · 测试版": "Notifications · Beta",
    "长按所选应用的通知横幅，拖到屏幕左侧或右侧松手，在小窗中打开这条消息。下拉展开通知不受影响。":
        "Touch and hold a notification banner from an allowed app, then drag it to the left or right side of the screen to open the message in a floating window. Pulling down to expand a notification still works as usual.",
    "长按通知打开小窗": "Hold Notification to Open Window",
    "允许的应用": "Allowed Apps",
    "收到通知时先在后台启动应用，小窗打开更快。通知横幅消失后仍未打开小窗时，结束由此启动的应用。耗电量会增加。":
        "Launches the app in the background when a notification arrives so the window opens faster. If no window is opened before the banner disappears, the app launched this way is closed. Uses more battery.",
    "提前启动应用": "Launch Apps Early",
    "刷新率": "Refresh Rate",
    "拖动通知横幅和小窗时的刷新率，下次拖动时生效。支持 ProMotion 的机型默认 120 Hz，其他机型默认 60 Hz。低电量模式下始终为 60 Hz。":
        "Refresh rate while dragging notification banners and the window. Takes effect on the next drag. Defaults to 120 Hz on devices with ProMotion and 60 Hz on others. Always 60 Hz in Low Power Mode.",
    "手势": "Gestures", "关闭": "Close", "移动": "Move", "全屏": "Full Screen",
    "关闭手势": "Close Gesture", "全屏手势": "Full Screen Gesture",
    "推出屏幕侧边": "Push Off Screen", "双击标题栏": "Double-Tap Title Bar", "拉动边缘": "Pull an Edge", "按住标题栏": "Hold Title Bar",
    "允许多个手势": "Allow Multiple Gestures",
    "按住小窗任意位置后拖动。标题栏可以直接拖动。底部输入栏不能用来拖动。":
        "Touch and hold anywhere on the window, then drag. The title bar can be dragged right away. The input bar at the bottom cannot be used for dragging.",
    "推出屏幕侧边：把小窗推出屏幕左侧或右侧，或用力向外甩。双击标题栏：在标题栏中间快速点两下。":
        "Push Off Screen: push the window off the left or right side of the screen, or flick it outward. Double-Tap Title Bar: tap twice quickly in the middle of the title bar.",
    "拉动边缘：按住小窗靠屏幕中间的一边或下边，向外拉。按住标题栏：按住不动，小窗逐渐变大。振动后松手进入全屏，提前松手恢复原状。":
        "Pull an Edge: touch the edge facing the middle of the screen, or the bottom edge, and pull outward. Hold Title Bar: keep your finger still and the window grows. Release after the vibration to go full screen, or earlier to return to the original size.",
    "打开后，「手势」中的关闭和全屏可以同时使用多种手势。":
        "When on, more than one close or full screen gesture can be used at the same time in Gestures.",
    "启用悬浮窗": "Enable Floating Window",
    "小窗大小": "Window Size", "自定义大小": "Custom Size",
    "迷你": "Mini", "小": "Small", "中": "Medium", "大": "Large",
    "大小": "Size",
    "高度": "Height",
    "拖角缩放": "Resize by Dragging Corners",
    "键盘": "Keyboard", "键盘样式": "Keyboard Style", "悬浮": "Floating", "拼接": "Attached", "原生": "Native",
    "悬浮：键盘缩小，可以拖动和缩放。拼接：键盘缩小，接在小窗下方，跟着小窗移动。原生：系统大小，固定在屏幕底部。下次弹出键盘时生效。":
        "Floating: a smaller keyboard you can move and resize. Attached: a smaller keyboard joined to the bottom of the window, moving with it. Native: system size, fixed at the bottom of the screen. Takes effect the next time the keyboard appears.",
    "重新启用": "Turn Back On",
    "SpringBoard 连续三次启动后很快退出，插件已自动停用。重新启用后立即生效；再次出现时，请先停用最近安装的其他插件再试。":
        "SpringBoard quit soon after starting three times in a row, so the tweak turned itself off. Turning it back on takes effect right away. If this happens again, disable other recently installed tweaks first.",
    "高级": "Advanced",
    "高度在下次打开小窗时生效。": "Height takes effect the next time a window opens.",
    "每个应用分别记住大小，下次打开小窗时生效。": "Each app remembers its own size. Takes effect the next time a window opens.",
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
    "entry": {"bundle": "xrsylphPrefs", "cell": "PSLinkCell", "detail": "XRSRootListController", "icon": "icon.png", "isController": True, "label": "xrsylph"}})

esc = lambda s: s.replace("\\", "\\\\").replace('"', '\\"')
for lang, table in (("en", EN), ("zh-Hans", {k: k for k in EN})):
    path = os.path.join(OUT, lang + ".lproj", "Localizable.strings")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for k, v in table.items(): f.write('"%s" = "%s";\n' % (esc(k), esc(v)))
print("ok", VERSION)
