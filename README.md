<div align="center">

<img src="docs/images/icon.png" width="128" alt="Desktop Video Wallpaper app icon" />

# Desktop Video Wallpaper

**A free, open-source live wallpaper app for macOS.**
Set videos, images, GIFs and web pages as your Mac desktop wallpaper — per display, with offline playback for local files and built-in scenes.

[![Latest release](https://img.shields.io/github/v/release/TzJ2006/desktop-video-wallpaper-for-mac?label=release)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/TzJ2006/desktop-video-wallpaper-for-mac/total)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases)
[![Stars](https://img.shields.io/github/stars/TzJ2006/desktop-video-wallpaper-for-mac?style=flat)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/stargazers)
![Platform](https://img.shields.io/badge/platform-macOS-blue)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange)
[![License](https://img.shields.io/github/license/TzJ2006/desktop-video-wallpaper-for-mac)](LICENSE)

**English** · [简体中文](README.zh-CN.md) · [Download](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest) · [Change Log](ChangeLog.md)

</div>

<p align="center"><img width="820" alt="Desktop Video Wallpaper 5.0 main window: wallpaper preview, playback mode, slideshow and wallpaper library" src="docs/images/screenshots/wallpaper-page.jpg" /></p>

## What is it?

**Desktop Video Wallpaper** turns any local video (MP4, MOV, HDR…), image, animated GIF or web page into a live wallpaper on macOS. It is a lightweight native app written in Swift and SwiftUI — no Electron, no account, no telemetry, no cloud. Everything stays on your Mac.

If you are looking for a video wallpaper / dynamic wallpaper / animated wallpaper app for Mac, or an open-source alternative to Wallpaper Engine on macOS, this is it.

## Features

- 🎬 **Video wallpapers** — loop any local video as your desktop background, streamed straight from the file with low memory use; HDR video is supported
- 🖼 **Image and GIF wallpapers** — still images and animated images
- 🌐 **Web wallpapers** — use any web page or HTML animation as a wallpaper, with a browse mode to interact with it
- 🖥 **Multi-monitor** — a different wallpaper, volume and scale mode for each display; wallpapers follow the display when you unplug and reconnect it
- 🔁 **Slideshow** — play through your wallpaper library automatically, in order or shuffled, independently on each screen
- 📚 **Wallpaper library and history** — import files or whole folders, then switch wallpapers with one click
- 🔋 **Smart auto-pause** — pauses when the desktop is covered by windows, in Low Power Mode, when the Mac runs hot, and while the screen is locked or asleep
- 🌙 **Screensaver** — use your live wallpaper as a screensaver with a clock, started when idle or from the menu bar
- 🔊 **Audio control** — per-display volume, plus a global mute
- 📐 **Scale modes** — fill, fit to screen, or a custom zoom percentage
- 🔄 **Sync across displays** — align the same video on several screens
- 🎛 **Mini controller and menu bar item** — play/pause, next and volume without opening the main window
- 🪟 **Liquid Glass design** — native look on macOS 26 Tahoe, with automatic fallbacks on macOS 14 and 15; light and dark appearance
- 🚀 **Launch at login**
- 🌍 **Languages** — English, 简体中文, 繁體中文, Français, Español
- 🔒 **Private by design** — sandboxed, read/write access to user-selected files and folders for managed downloads. Local playback works offline. Discover loads covers when featured cards appear. Opening Wallhaven loads recommendations. Online web wallpapers, previews, searches, subscription updates and downloads also use the network

<p align="center"><img width="820" alt="Desktop Video Wallpaper 5.0 General settings: global mute, launch at login, appearance, language and screen saver" src="docs/images/screenshots/general-page.jpg" /></p>

## Install

1. Download the latest `.dmg` from [**Releases**](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest).
2. Open it and drag **Desktop Video** into **Applications**.
3. Launch the app.

If macOS says the app cannot be opened because it is from an unidentified developer, open **System Settings → Privacy & Security** and click **Open Anyway**.

### Requirements

| Version | macOS | Mac |
| --- | --- | --- |
| 6.0 (latest) | macOS 14 Sonoma or later | Apple Silicon and Intel (universal) |
| 4.1 (for older macOS) | macOS 12.4 or later | Apple Silicon and Intel |

## Usage

1. Open **Desktop Video Wallpaper**.
2. Pick the display you want to change.
3. Click **Choose files or folders** and select a video or image — it becomes your wallpaper right away. Folders are imported into the library in bulk.
4. Optional: turn on **Slideshow**, choose a **playback mode**, or enable the **screensaver** in General.

**Download samples**　[Image](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/exampleimg.png) · [SDR video](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideo.mp4) · [HDR video](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideoHDR.mp4)

![Desktop Video Wallpaper demo: a video wallpaper running behind macOS windows](https://github.com/user-attachments/assets/39f8555f-e311-47ed-8d0c-00a610b10b22)

## FAQ

**How do I set a video as my wallpaper on a Mac?**
Install the app, choose your display, and pick a video file. It keeps playing as the desktop background and is restored after every restart if you enable *Launch at login*.

**Does a live wallpaper drain the battery?**
The default *Automatic* mode pauses playback whenever the desktop is covered by other windows, and pauses more aggressively in Low Power Mode or under thermal pressure. Playback always pauses while the display sleeps or the screen is locked.

**Does it work with multiple monitors and Spaces?**
Yes. Each display has its own wallpaper and settings, and the wallpaper is shown on all Spaces.

**Does it upload anything?**
No. There is no account, analytics or cloud sync. Files are read locally and never modified.

**Which formats are supported?**
Anything macOS can play or decode natively — e.g. MP4, MOV and M4V video (including HDR), and JPEG, PNG, HEIC and GIF images.

## Build from source

Requires Xcode with the macOS 14+ SDK.

This downloads the latest revision. Omit `--depth 1` to include the full commit history.

```bash
git clone --depth 1 https://github.com/TzJ2006/desktop-video-wallpaper-for-mac.git
cd desktop-video-wallpaper-for-mac
xcodebuild -project "Desktop Video/Desktop Video.xcodeproj" -scheme "Desktop Video" -destination "platform=macOS" build
```

Built with Swift, SwiftUI, AVFoundation and WebKit. See [AGENTS.md](AGENTS.md) for contribution notes.

## Discover

Preview **12 built-in offline dynamic scenes** — Aurora, Fluid Plasma, Rain Glass, Waves, Cloud Sea, Silk, Stardust, Pixel City, Pixel Campfire, Chronos Clock, Ink Wash and Cyber Grid. Hover any card for a live preview, filter by category or tag, adjust hue, speed, frame limit and render scale, and edit parameters live from the wallpaper inspector. Waves uses [Vanta](https://github.com/tengbao/vanta) and Three.js ([licenses](Desktop%20Video/Desktop%20Video/Scenes.bundle/SceneLicenses.txt)).

Browse the bundled offline snapshot of **curated CC BY 4.0 ESO astronomy time-lapses** (1080p/4K H.264 MP4) with on-demand resumable downloads, HTTPS-only redirects, mirror fallback and optional SHA-256 verification.

Select **Wallhaven** to search SFW wallpapers with sorting, resolution, aspect-ratio filters and quick topics. Add JPEG/PNG results to the library or apply them directly.

Use [**Subscriptions**](docs/subscriptions.md) to add JSON v1 or Aerial feeds (including one-click recommended feeds), search cached indexes offline, pick video quality, and manage resumable transfers.

Use **Packages** to import community Lively `.zip` / `.lively` archives or local HTML5/WebGL folders safely (blocking Zip-Slip, symlinks, executables and external network access). Inline `<script>` tags are blocked by default and can be enabled per package with explicit confirmation.

Manage managed download space and safely purge unreferenced downloads from Discover or General Settings without ever touching your local files.

## Roadmap

- More curated online sources
- More performance work for many simultaneous video streams
- Video walkthrough

## Feedback

Bug reports and feature requests are welcome in [Issues](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/issues) and [Discussions](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/discussions). If the app is useful to you, a ⭐ helps other people find it.

## License

[GNU General Public License v3.0](LICENSE) © 2025–2026 Zijia Tang
