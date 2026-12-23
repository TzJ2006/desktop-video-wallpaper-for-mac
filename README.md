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

<p align="center"><img width="900" alt="Desktop Video 6.0 Discover with a live Pixel City preview and offline scenes" src="docs/images/screenshots/discover-page.jpg" /></p>

**New here?** Open **Discover → Featured**, hover over a scene to preview it, then click **Apply**. You can also use your own videos, images, GIFs or web pages.

Desktop Video is a native Swift and SwiftUI app. Each display has its own wallpaper and playback settings. No account or analytics.

## Features

- 🧭 **Discover** — browse built-in scenes, search Wallhaven, subscribe to catalogs and import web wallpaper packages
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

<p align="center"><img width="900" alt="General settings for appearance, screen saver and downloads" src="docs/images/screenshots/general-page.jpg" /></p>

## Install

### Homebrew

```sh
brew install --cask tzj2006/tap/desktop-video
```

If Homebrew asks for trust, review the [cask](https://github.com/TzJ2006/homebrew-tap/blob/main/Casks/desktop-video.rb) first. If you trust it, run `brew trust --cask tzj2006/tap/desktop-video` and retry. Switching from a manual install? Quit Desktop Video and move the existing app out of Applications first.

- Upgrade · `brew upgrade --cask desktop-video`
- Uninstall · `brew uninstall --cask desktop-video`

### DMG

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

### Set a video as your wallpaper

1. Open **Wallpaper**. If you have multiple displays, select the one you want to change.
2. Click **Choose File or Folder…** in **Library**. A single video plays immediately. Selecting several files or a folder imports them together.
3. Click a thumbnail to switch wallpapers. Adjust **Speed** (0.25×–2×), scaling and volume beside the preview. Turn on **Slideshow** to rotate through a queue.

<p align="center"><img width="900" alt="Wallpaper controls and video library with two sample clips" src="docs/images/screenshots/wallpaper-page.jpg" /></p>

### Watch it in action

Switch from a sunset flight to falling snow, then open **Discover** and hover over **Fluid Plasma** to preview it. Click **Customize**, drag the hue slider and click **Apply** to see the result on the desktop.

<p align="center"><a href="docs/images/screenshots/discover-demo.mp4"><img width="896" alt="Preview a fluid wallpaper in Discover, shift its colors from orange to deep blue and apply it to the desktop" src="docs/images/screenshots/discover-demo.webp" /></a></p>

[Watch with sound (15 seconds, MP4, Chinese interface)](docs/images/screenshots/discover-demo.mp4)

**Download samples**　[Image](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/exampleimg.png) · [Snowfall (SDR)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideo.mp4) · [Above the clouds (HDR)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideoHDR.mp4)

## Discover

| Tab | What you can do |
| --- | --- |
| **Featured** | Preview 12 built-in offline scenes. Choose **Customize** to adjust color, speed and frame rate. Preview or download ESO time-lapses in 1080p or 4K (CC BY 4.0). |
| **Wallhaven** | Search SFW images by keyword, resolution or aspect ratio. Choose **Add to Library** to download an image before applying it. |
| **[Subscriptions](docs/subscriptions.md)** | Add JSON v1 or Aerial feeds, search cached catalogs offline, choose video quality and refresh manually. |
| **Packages** | Import compatible Lively `.zip` or `.lively` archives and local HTML5/WebGL folders. Offline packages cannot access the network. Inline scripts are disabled by default and can be enabled per package. |

Open **Downloads** in Discover or manage storage in **General** to choose a folder, reveal files in Finder or clear unused downloads. Video downloads support resuming.

Waves uses [Vanta](https://github.com/tengbao/vanta) and Three.js. See [third-party licenses](Desktop%20Video/Desktop%20Video/Scenes.bundle/SceneLicenses.txt).

## FAQ

**How do I set a video as my wallpaper on a Mac?**
Install the app, choose your display, and pick a video file. It keeps playing as the desktop background and is restored after every restart if you enable *Launch at login*.

**Does a live wallpaper drain the battery?**
The default *Automatic* mode pauses playback whenever the desktop is covered by other windows, and pauses more aggressively in Low Power Mode or under thermal pressure. Playback always pauses while the display sleeps or the screen is locked.

**Does it work with multiple monitors and Spaces?**
Yes. Each display has its own wallpaper and settings, and the wallpaper is shown on all Spaces.

**Does it upload anything?**
The app does not upload local wallpapers or sync your library. Online searches send keywords to the search provider. Web pages, covers, previews, feeds and downloads contact their respective hosts.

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

## Roadmap

- More curated online sources
- More performance work for many simultaneous video streams

## Feedback

Bug reports and feature requests are welcome in [Issues](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/issues) and [Discussions](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/discussions). If the app is useful to you, a ⭐ helps other people find it.

## License

[GNU General Public License v3.0](LICENSE) © 2025–2026 Zijia Tang
