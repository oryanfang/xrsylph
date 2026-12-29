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

# 右边显示当前选项，点一下弹出菜单，不用进下一页
def menu(label, key, values, titles, default):
    return pref({"cell": "PSStaticTextCell", "cellClass": "XRSMenuCell", "label": label, "validValues": values, "validTitles": titles}, key, default)

def choice(label, key, values, titles, default):
    return pref({"cell": "PSLinkListCell", "detail": "PSListItemsController", "label": label, "validValues": values, "validTitles": titles}, key, default)

# 某个开关打开后才显示
def requires(key, item):
    item["xrsRequires"] = key
    return item

def value(label, text):
    return {"cell": "PSTitleValueCell", "label": label, "get": "xrsStaticValue:", "xrsValue": text}

def button(label, action):
    return {"cell": "PSButtonCell", "label": label, "action": action}


def link(label, icon, plist=None, detail="XRSSubListController", cell=None):
    d = {"cell": "PSLinkCell", "label": label, "detail": detail}
    if icon: d["xrsIcon"] = icon
    if plist: d["plistName"] = plist
    if cell: d["cellClass"] = cell
    return d

def with_(item, **extra):
    item.update(extra)
    return item


# 带勾的行。同一组里默认只能选一个，打开「允许多个手势」后各自开关
def check(label, key, choice_key, index):
    return {"cell": "PSButtonCell", "cellClass": "XRSCheckCell", "label": label, "xrsCheck": key, "xrsChoice": choice_key, "xrsIndex": index}


# 首页不放说明，提示写在顶部卡片里；其他页能不写就不写，要写只写一句
PAGES = {
    "Root": ("xrsylph", [
        group(),
        {"cell": "PSStaticTextCell", "cellClass": "XRSHomeCell", "height": 200},
        group("大小"),
        presets("defaultScale", [0.30, 0.36, 0.46, 0.56], ["迷你", "小", "中", "大"], 0.36),
        menu("显示内容", "fitContent", [0, 1], ["固定比例", "随大小变化"], 0),
        group(),
        link("允许的应用", "app.badge", detail="XRSAppListController", cell="XRSAppCountCell"),
        link("手势", "hand.draw", "Gestures"),
        with_(choice("键盘", "keyboardStyle", [0, 1, 2], ["悬浮", "拼接", "原生"], 0), xrsIcon="keyboard",
              staticTextMessage="悬浮：可移动和缩放。\n拼接：接在小窗下方。\n原生：固定在屏幕底部。"),
        group(),
        link("高级", "slider.horizontal.3", "Advanced"),
        link("关于", "info.circle", "About"),
    ]),
    "Gestures": ("手势", [
        group("打开", "松手打开上次的应用，滑动换一个，移开取消。"),
        check("按住屏幕底部", "holdBottom", "openGesture", 0),
        check("按住时间", "holdTime", "openGesture", 1),
        # 按住底部或时间后出现的图标。单独一组，不和打勾的行混在一起
        group(),
        menu("图标样式", "pickStyle", [0, 1], ["底板", "单个"], 0),
        menu("底板颜色", "pickTheme", [0, 1, 2], ["跟随系统", "浅色", "深色"], 0),
        requires("holdTime", menu("时间排列", "timeLayout", [1, 0], ["横排", "竖排"], 1)),
        group(None, "在所有应用的菜单中加入「小窗打开」。"),
        switch("长按桌面图标", "iconMenu", True),
        group("全屏", "从底边或靠屏幕中间的侧边向外拖，振动后松手。"),
        check("拖侧边或底边", "pullFull", "fullGesture", 0),
        check("按住标题栏", "holdFull", "fullGesture", 1),
        group("关闭"),
        check("推出侧边", "pushClose", "closeGesture", 0),
        check("双击标题栏", "doubleTapClose", "closeGesture", 1),
    ]),
    # 自定义大小和拖角缩放有意放得深，首页不提：保留功能，但不引导使用
    "Advanced": ("高级", [
        group(None, "收到通知时在后台启动，打开更快，耗电量会增加。"),
        switch("提前启动应用", "prelaunch", True),
        group(),
        choice("刷新率", "frameRate", [60, 120], ["60 Hz", "120 Hz"], 120),
        switch("允许多个手势", "multiGestures", False),
        switch("自定义大小", "customSize", False),
        requires("customSize", group()),
        requires("customSize", {"cell": "PSStaticTextCell", "cellClass": "XRSPreviewCell", "height": 236}),
        requires("customSize", slider("大小", "defaultScale", 0.36, 0.30, 0.62)),
        requires("customSize", switch("拖角缩放", "dragResize", False)),
        # 固定比例总是整屏的形状，高度只对「随大小变化」有用
        requires("customHeight", group(None, "高度在下次打开时生效。")),
        requires("customHeight", slider("高度", "heightRatio", 0.68, 0.5, 0.9)),
    ]),
    "About": ("关于", [
        group(None, "仅支持竖屏，只在 iOS 17.3.1 上测试过。打开本页会检查更新。"),
        with_(value("版本", VERSION), get="xrsVersionValue:", xrsVersion=True),
        value("作者", "xyrith"),
        value("适用系统", "iOS 17"),
        value("越狱环境", "roothide"),
        group(),
        choice("语言", "prefsLanguage", [0, 1, 2], ["跟随系统", "中文", "English"], 0),
        group(),
        button("反馈问题", "xrsFeedback"),
        button("Discord", "xrsOpenDiscord"),
        group(),
        button("重置所有设置", "xrsResetAll"),
    ]),
}

# 代码里用到的文字
CODE_STRINGS = ["报告里有版本、设置、已安装的插件和最近的崩溃记录，不含聊天内容和允许的应用。全文在下面。", "当时在做什么，出了什么问题", "正在整理…",
                "存为图片", "复制", "分享文件", "没有 GitHub 也可以反馈：把图片直接发给作者。", "在 GitHub 上反馈", "图片没有存进相册", "可以直接分享图片。", "分享图片",
                "已存到相册", "把这张图发给作者。", "文件没有写成", "可以改用「复制」。", "可以粘贴后发给作者。", "没有", "读不到", "崩溃记录：%@", "其他崩溃：%@", "已装插件：%@",
                "重新启用", "SpringBoard 连续三次异常退出，插件已自动停用。", "推荐", "已复制", "好", "取消", "重置", "允许的应用也会清空。",
                "有新版 %@", "建议只选聊天应用。", "已选择", "其他应用", "启用", "体验", "按住通知横幅，拖到屏幕两侧松手", "先选择允许的应用"]

EN = {
    "报告里有版本、设置、已安装的插件和最近的崩溃记录，不含聊天内容和允许的应用。全文在下面。": "The report has the version, settings, installed tweaks and recent crash logs. It has no chat content and does not list your allowed apps. The full text is below.",
    "当时在做什么，出了什么问题": "What were you doing, and what went wrong?", "正在整理…": "Preparing…",
    "存为图片": "Save Image", "复制": "Copy", "分享文件": "Share File", "没有 GitHub 也可以反馈：把图片直接发给作者。": "No GitHub account needed: just send the image to the developer.",
    "在 GitHub 上反馈": "Report on GitHub", "图片没有存进相册": "Image Not Saved", "可以直接分享图片。": "You can share the image instead.", "分享图片": "Share Image",
    "已存到相册": "Saved to Photos", "把这张图发给作者。": "Send this image to the developer.", "文件没有写成": "File Not Saved", "可以改用「复制」。": "Use Copy instead.",
    "可以粘贴后发给作者。": "Paste it into a message to the developer.", "没有": "None", "读不到": "Unavailable", "崩溃记录：%@": "Crashes: %@", "其他崩溃：%@": "Other crashes: %@", "已装插件：%@": "Installed tweaks: %@",
    "启用": "Enabled", "体验": "Try It", "按住通知横幅，拖到屏幕两侧松手": "Hold a banner, drag it to either side", "先选择允许的应用": "Choose allowed apps first",
    "大小": "Size", "迷你": "Mini", "小": "Small", "中": "Medium", "大": "Large",
    "允许的应用": "Allowed Apps", "建议只选聊天应用。": "Messaging apps are recommended.", "已选择": "Selected", "其他应用": "Other Apps",
    "打开": "Open", "按住屏幕底部": "Hold Bottom of Screen", "按住时间": "Hold the Clock", "长按桌面图标": "Home Screen Icon Menu",
    "竖排": "Vertical", "横排": "Horizontal",
    "底板": "Panel", "单个": "Single",
    "浅色": "Light", "深色": "Dark",
    "松手打开上次的应用，滑动换一个，移开取消。": "Release to open the last app, slide to switch, move away to cancel.",
    "在所有应用的菜单中加入「小窗打开」。": "Adds “Open in Window” to the menu of every app.",
    "显示内容": "Content", "随大小变化": "Fits Size", "固定比例": "Fixed Scale",
    "图标样式": "Icon Style", "底板颜色": "Panel Color", "时间排列": "Clock Layout",
    "手势": "Gestures", "关闭": "Close", "全屏": "Full Screen", "从底边或靠屏幕中间的侧边向外拖，振动后松手。":
        "Drag outward from the bottom or the side nearer the screen center, then release after the vibration.",
    "推出侧边": "Push Off Screen", "双击标题栏": "Double-Tap Title Bar", "拖侧边或底边": "Drag Side or Bottom Edge", "按住标题栏": "Hold Title Bar",
    "键盘": "Keyboard", "悬浮": "Floating", "拼接": "Attached", "原生": "Native",
    "悬浮：可移动和缩放。\n拼接：接在小窗下方。\n原生：固定在屏幕底部。":
        "Floating: can be moved and resized.\nAttached: joined to the bottom of the window.\nNative: fixed at the bottom of the screen.",
    "高级": "Advanced", "提前启动应用": "Launch Apps Early",
    "收到通知时在后台启动，打开更快，耗电量会增加。": "Launches apps in the background when a notification arrives. Opens faster, uses more battery.",
    "刷新率": "Refresh Rate", "允许多个手势": "Allow Multiple Gestures",
    "自定义大小": "Custom Size", "高度": "Height", "高度在下次打开时生效。": "Height applies the next time a window opens.", "拖角缩放": "Drag Corners to Resize",
    "关于": "About", "仅支持竖屏，只在 iOS 17.3.1 上测试过。打开本页会检查更新。": "Portrait only. Tested only on iOS 17.3.1. Opening this page checks for updates.",
    "版本": "Version", "有新版 %@": "%@ Available", "作者": "Author", "适用系统": "Supported System", "越狱环境": "Jailbreak",
    "语言": "Language", "跟随系统": "System Default", "中文": "中文",
    "反馈问题": "Report an Issue",
    "重置所有设置": "Reset All Settings", "允许的应用也会清空。": "Your allowed apps will be cleared too.",
    "推荐": "Recommended", "已复制": "Copied", "好": "OK", "取消": "Cancel", "重置": "Reset",
    "重新启用": "Turn Back On", "SpringBoard 连续三次异常退出，插件已自动停用。": "SpringBoard quit unexpectedly three times in a row, so the tweak turned itself off.",
}

used = set(CODE_STRINGS)
for name, (title, items) in PAGES.items():
    used.add(title)
    for it in items:
        used.update(it[k] for k in ("label", "footerText", "staticTextMessage") if k in it)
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

esc = lambda s: s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
for lang, table in (("en", EN), ("zh-Hans", {k: k for k in EN})):
    path = os.path.join(OUT, lang + ".lproj", "Localizable.strings")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for k, v in table.items(): f.write('"%s" = "%s";\n' % (esc(k), esc(v)))
print("ok", VERSION)
