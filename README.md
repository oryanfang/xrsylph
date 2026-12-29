# xrsylph

**Reply in a floating window without leaving the app you're in** · [简体中文](README.zh-CN.md)

A message arrives while you're watching a video or playing a game: ignore it, or leave what you're doing. With xrsylph, hold the notification banner, drag it to the side of the screen and let go. The app opens in a small window. Reply, push it away, carry on. With no new message, hold the bottom of the screen to open one.

> **Preview release, portrait only for now.** Landscape is in the works and will come in a later update.

<p align="center">
  <img src="docs/screenshots/drag.png" width="30%" alt="Dragging a banner to the side">
  <img src="docs/screenshots/window.png" width="30%" alt="Clock open in a floating window">
  <img src="docs/screenshots/home.png" width="30%" alt="Settings home">
</p>

For **roothide** jailbreaks. Made for iOS 17 and **only tested on iPhone 15 Pro Max with iOS 17.3.1**; other versions and models may not work.

## Getting started

1. Open Settings › xrsylph › Allowed Apps and check your messaging apps.
2. When a message arrives, hold the banner, drag it to the left or right side of the screen and release.
3. With no message, hold the bottom of the screen until the app icons appear, then release to open the last app you used. Slide to pick another, or move away to cancel.

Under Gestures you can switch from the bottom of the screen to the clock at the top left. To open any app, touch and hold its Home Screen icon and choose Open in Window.

To get a feel for it first, tap Try It on the home page. It shows a Clock banner you can drag.

## Using the window

| To | Do this |
|---|---|
| Move | Drag the title bar, or hold anywhere for a moment and drag |
| Close | Push it off the side of the screen, or double-tap the title bar |
| Go full screen | Drag the side or bottom edge outward, or hold the title bar, then release after the vibration |

Close and full screen use one gesture each by default; pick them under Gestures. To use several at once, turn on Advanced › Allow Multiple Gestures. Only the side facing the middle of the screen can be dragged.

There are three keyboard styles (floating, attached, native) and four window sizes. Under Content, Fixed Scale (the default) shrinks the full-screen app as a whole, and Fits Size shows more as the window gets bigger.

## Known limits

- Portrait only.
- System keyboard only; third-party keyboards are not supported.
- Whether the window lands in the conversation or on the app's home page is up to the app.
- Launch Apps Early starts the app when a message arrives and uses more battery. You can turn it off under Advanced.
- With Fits Size, some apps may not lay out correctly. Switch back to Fixed Scale if that happens.
- About 10 seconds after you close the window, the app is quit and has to start again next time. Apps you open again within that time, or that are on a call, playing media or in Picture in Picture, are left alone.
- The window closes when the phone locks.

## Privacy

Nothing is collected or uploaded. The only network request is the About page checking GitHub for a new version when you open it.

Report an Issue puts together a report with the version, device model, settings, installed tweaks and recent crash logs. It has no chat content and does not list your allowed apps. You see the full text first, then save it as an image, copy it or share it yourself. Nothing is sent automatically.

## Install

Add the source `https://oryanfang.github.io/repo/` in Sileo or Zebra and install **xrsylph**, or download the `.deb` from [Releases](https://github.com/oryanfang/xrsylph/releases).

roothide only (`iphoneos-arm64e`).

## License

[PolyForm Noncommercial License 1.0.0](LICENSE): free for personal study, research and other noncommercial use; commercial use is not allowed.
