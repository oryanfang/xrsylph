# xrsylph

**不离开当前应用，在悬浮窗里回消息** · [English](README.md)

刷视频、打游戏时来了消息，要么不回，要么跳出去。xrsylph 让你按住通知横幅，拖到屏幕侧边松手，那个应用就在小窗里打开，回完推走，继续看你的。

> **预览版，目前只支持竖屏。** 横屏在做，会在后续版本更新。

<p align="center">
  <img src="docs/screenshots/drag.png" width="30%" alt="把横幅拖到屏幕侧边">
  <img src="docs/screenshots/window.png" width="30%" alt="时钟在小窗中打开">
  <img src="docs/screenshots/home.png" width="30%" alt="设置首页">
</p>

适用于 **roothide** 越狱，为 iOS 17 制作，**只在 iPhone 15 Pro Max、iOS 17.3.1 上测试过**，其他版本和机型可能无法使用。

## 开始使用

1. 打开「设置 › xrsylph › 允许的应用」，勾选聊天应用。
2. 来消息时，按住横幅，拖到屏幕左侧或右侧松手。

想先试试手感，点首页的「体验」，会弹出一条时钟横幅。

## 小窗怎么用

| 想做什么 | 怎么做 |
|---|---|
| 移动 | 拖标题栏；或按住画面片刻再拖 |
| 关闭 | 推出屏幕侧边，或双击标题栏 |
| 全屏 | 往外拖侧边或底边，或按住标题栏，振动后松手 |

关闭和全屏默认各用一种手势，在「手势」里选；想同时用几种，打开「高级 › 允许多个手势」。侧边只限靠屏幕中间的一侧。

键盘有悬浮、拼接、原生三种，小窗有四档大小。

## 已知限制

- 只支持竖屏。
- 小窗只能从通知横幅打开，关掉后要等下一条消息。
- 只支持系统键盘，不支持第三方键盘。
- 拖出小窗后停在聊天里还是应用首页，取决于应用自己。
- 「提前启动应用」会在来消息时先启动应用，耗电量会增加，可以在「高级」里关闭。
- 锁屏时小窗会关闭。

## 隐私

不收集、不上传任何内容。唯一的联网是打开「关于」页时，向 GitHub 查询新版本。

## 安装

在 Sileo 或 Zebra 添加软件源 `https://oryanfang.github.io/repo/`，安装 **xrsylph**；也可以从 [Releases](https://github.com/oryanfang/xrsylph/releases) 下载 `.deb`。

仅支持 roothide（`iphoneos-arm64e`）。

## 许可证

[PolyForm Noncommercial License 1.0.0](LICENSE)：个人学习、研究等非商业用途免费，不得商用。
