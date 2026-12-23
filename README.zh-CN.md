<div align="center">

<img src="docs/images/icon.png" width="128" alt="Desktop Video Wallpaper 应用图标" />

# Desktop Video Wallpaper

**免费、开源的 macOS 动态壁纸应用。**
把视频、图片、GIF 和网页设为 Mac 桌面壁纸 —— 每块屏幕独立设置，本地文件与内置场景可离线播放。

[![最新版本](https://img.shields.io/github/v/release/TzJ2006/desktop-video-wallpaper-for-mac?label=release)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest)
[![下载量](https://img.shields.io/github/downloads/TzJ2006/desktop-video-wallpaper-for-mac/total)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases)
[![Stars](https://img.shields.io/github/stars/TzJ2006/desktop-video-wallpaper-for-mac?style=flat)](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/stargazers)
![平台](https://img.shields.io/badge/platform-macOS-blue)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange)
[![许可证](https://img.shields.io/github/license/TzJ2006/desktop-video-wallpaper-for-mac)](LICENSE)

[English](README.md) · **简体中文** · [下载](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest) · [更新日志](ChangeLog.md)

</div>

<p align="center"><img width="900" alt="Desktop Video 6.0 探索页，实时预览像素夜城并浏览离线场景" src="docs/images/screenshots/discover-page-zh.jpg" /></p>

**第一次用？** 打开「探索」→「精选」，把鼠标移到场景卡片上预览，点击「应用」即可换上动态壁纸。也可以直接使用自己的视频、图片、GIF 或网页。

Desktop Video 使用 Swift 和 SwiftUI 开发，无需账号，不收集使用统计。每块显示器都可以独立设置壁纸和播放方式。

## 功能特点

- 🧭 **探索** —— 预览内置场景、搜索 Wallhaven、订阅壁纸源或导入网页壁纸包
- 🎬 **视频壁纸** —— 循环播放任意本地视频作为桌面背景，直接从文件流式读取，内存占用低；支持 HDR 视频
- 🖼 **图片与 GIF 壁纸** —— 静态图片和动图都可以
- 🌐 **网页壁纸** —— 把任意网页或 HTML 动画设为壁纸，并可进入浏览模式与页面交互
- 🖥 **多显示器** —— 每块屏幕有各自的壁纸、音量和缩放方式；拔插显示器后壁纸不会错位
- 🔁 **自动连播** —— 按顺序或随机自动播放壁纸库中的内容，每块屏幕各自独立
- 📚 **壁纸库与历史记录** —— 导入单个文件或整个文件夹，单击即可切换壁纸
- 🔋 **智能自动暂停** —— 桌面被窗口遮挡、低电量模式、机身过热，以及锁屏或息屏时自动暂停，节省电量
- 🌙 **屏幕保护程序** —— 把动态壁纸当作带时钟的屏保，可在空闲时自动进入，也可从菜单栏手动启动
- 🔊 **音量控制** —— 每块屏幕独立音量，另有全局静音
- 📐 **缩放模式** —— 填充屏幕、适应屏幕或自定义缩放比例
- 🔄 **多屏同步** —— 多块屏幕播放同一视频时可对齐进度
- 🎛 **迷你控制器与菜单栏图标** —— 不打开主窗口也能播放 / 暂停、切换下一个、调节音量
- 🪟 **Liquid Glass 界面** —— 在 macOS 26 Tahoe 上使用原生液态玻璃，在 macOS 14 / 15 上自动回退；支持浅色与深色外观
- 🚀 **开机自启动**
- 🌍 **多语言** —— 简体中文、繁體中文、English、Français、Español
- 🔒 **隐私优先** —— 沙盒运行，为管理下载可读写你选择的文件和文件夹，本地播放可离线使用。显示精选卡片时会联网加载封面，打开 Wallhaven 时会加载推荐。在线网页壁纸、在线预览、搜索、订阅更新和下载也会联网

<p align="center"><img width="900" alt="通用设置中的外观、屏幕保护程序和下载管理" src="docs/images/screenshots/general-page-zh.jpg" /></p>

## 安装

### Homebrew

```sh
brew install --cask tzj2006/tap/desktop-video
```

如果 Homebrew 提示需要信任，请先查看 [安装脚本](https://github.com/TzJ2006/homebrew-tap/blob/main/Casks/desktop-video.rb)。确认可信后运行 `brew trust --cask tzj2006/tap/desktop-video`，再重试安装。如果之前手动安装过，请先退出 Desktop Video 并将原应用移出「应用程序」文件夹。

- 升级 · `brew upgrade --cask desktop-video`
- 卸载 · `brew uninstall --cask desktop-video`

### 手动安装（DMG）

1. 前往 [**Releases**](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/latest) 下载最新的 `.dmg` 安装包。
2. 打开后把 **Desktop Video** 拖入 **应用程序** 文件夹。
3. 启动应用。

如果 macOS 提示「无法打开，因为它来自身份不明的开发者」，请打开 **系统设置 → 隐私与安全性**，点击 **仍要打开**。

### 系统要求

| 版本 | macOS | 机型 |
| --- | --- | --- |
| 6.0（最新版） | macOS 14 Sonoma 及以上 | Apple 芯片与 Intel（通用二进制） |
| 4.1（适用于旧系统） | macOS 12.4 及以上 | Apple 芯片与 Intel |

## 使用方法

### 用自己的视频做壁纸

1. 打开「壁纸」。连接了多台显示器时，先选择要设置的屏幕。
2. 在「壁纸库」点击「选择文件或文件夹…」。选择一个视频会立即应用，选择多个文件或文件夹会批量导入。
3. 点击视频缩略图切换壁纸。在预览右侧调整「播放倍速」（0.25×–2×）、缩放和音量。要轮换播放多段视频，打开「自动连播」。

<p align="center"><img width="900" alt="壁纸页的播放倍速、自动连播和两段示例视频" src="docs/images/screenshots/wallpaper-page-zh.jpg" /></p>

### 操作演示

从机翼晚霞切换到窗外雪景，再打开「探索」，将鼠标悬停在「流体渐变」上预览。点击「自定义」，拖动色相滑块，最后点击「应用」查看全屏效果。

<p align="center"><a href="docs/images/screenshots/discover-demo.mp4"><img width="896" alt="探索动态壁纸，将流体渐变从暖橙调到深蓝并应用到桌面" src="docs/images/screenshots/discover-demo.webp" /></a></p>

[观看有声演示（15 秒，MP4）](docs/images/screenshots/discover-demo.mp4)

**下载示例素材**　[示例图片](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/exampleimg.png) · [窗外雪景（SDR）](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideo.mp4) · [机翼晚霞（HDR）](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideoHDR.mp4)

## 探索

| 标签页 | 可以做什么 |
| --- | --- |
| **精选** | 预览 12 款内置离线场景，点击「自定义」调整配色、速度和帧率。也可预览并下载 ESO 天文延时视频（CC BY 4.0，1080p 或 4K）。 |
| **Wallhaven** | 按关键词、分辨率或宽高比查找安全分级图片，点击「加入壁纸库」下载后应用。 |
| **[订阅](docs/subscriptions.md)** | 添加 JSON v1 或 Aerial 订阅源，离线搜索已缓存的目录，选择画质并按需刷新。 |
| **壁纸包** | 导入兼容的 Lively `.zip`、`.lively` 或本地 HTML5/WebGL 文件夹。离线包禁止联网，内联脚本默认关闭，可逐包启用。 |

在「探索」顶部或「通用」中打开**下载管理**，可选择下载位置、在访达中定位文件，或清理未被引用的下载。视频支持断点续传。

波浪场景使用 [Vanta](https://github.com/tengbao/vanta) 和 Three.js，详见[第三方许可](Desktop%20Video/Desktop%20Video/Scenes.bundle/SceneLicenses.txt)。

## 常见问题

**Mac 怎么把视频设为壁纸？**
安装本应用，选择显示器，再选一个视频文件即可。视频会一直作为桌面背景播放；打开「开机自启动」后，每次重启都会自动恢复。

**动态壁纸会不会很耗电？**
默认的「自动」模式会在桌面被其他窗口遮挡时暂停播放，在低电量模式或机身过热时暂停得更积极；息屏或锁屏时始终暂停。

**支持多显示器和多个桌面（Spaces）吗？**
支持。每块屏幕有各自的壁纸和设置，壁纸会显示在所有桌面上。

**会上传我的数据吗？**
应用不会上传本地壁纸或同步壁纸库。使用在线搜索时，关键词会发送给对应服务。在线网页、封面、预览、订阅和下载会向相应的网站发起请求。

**支持哪些格式？**
macOS 能原生播放或解码的格式都可以，例如 MP4、MOV、M4V 视频（含 HDR），以及 JPEG、PNG、HEIC、GIF 图片。

## 从源码构建

需要带 macOS 14 及以上 SDK 的 Xcode。

以下命令只下载最新版本。如需完整提交历史，请去掉 `--depth 1`。

```bash
git clone --depth 1 https://github.com/TzJ2006/desktop-video-wallpaper-for-mac.git
cd desktop-video-wallpaper-for-mac
xcodebuild -project "Desktop Video/Desktop Video.xcodeproj" -scheme "Desktop Video" -destination "platform=macOS" build
```

技术栈：Swift、SwiftUI、AVFoundation、WebKit。贡献说明见 [AGENTS.md](AGENTS.md)。

## 未来计划

- 更多精选在线壁纸源
- 多视频流同时播放的进一步性能优化

## 反馈

欢迎在 [Issues](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/issues) 和 [Discussions](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/discussions) 提交问题与建议。如果这个应用对你有帮助，点一个 ⭐ 可以让更多人找到它。

## 许可证

[GNU General Public License v3.0](LICENSE) © 2025–2026 Zijia Tang
