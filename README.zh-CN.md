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

<p align="center"><img width="820" alt="Desktop Video Wallpaper 5.0 主窗口：壁纸预览、播放模式、自动连播与壁纸库" src="docs/images/screenshots/wallpaper-page.jpg" /></p>

## 这是什么？

**Desktop Video Wallpaper** 可以把任意本地视频（MP4、MOV、HDR 等）、图片、动图 GIF 或网页变成 macOS 上的动态壁纸。它是用 Swift 和 SwiftUI 编写的轻量原生应用 —— 不是 Electron，不需要账号，没有数据统计，也没有云端同步，所有内容都留在你的 Mac 上。

如果你在找 Mac 上的视频壁纸 / 动态壁纸 / 动态桌面软件，或者 macOS 上 Wallpaper Engine 的开源替代品，可以试试它。

## 功能特点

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

<p align="center"><img width="820" alt="Desktop Video Wallpaper 5.0 通用设置：全局静音、开机自启动、外观、语言与屏幕保护程序" src="docs/images/screenshots/general-page.jpg" /></p>

## 安装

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

1. 打开 **Desktop Video Wallpaper**。
2. 选择要设置壁纸的显示器。
3. 点击 **选择文件或文件夹**，选中一个视频或图片，它会立即成为桌面壁纸；选择文件夹则会批量导入壁纸库。
4. 可选：打开 **自动连播**、选择 **播放模式**，或在「通用」中开启 **屏幕保护程序**。

**下载示例素材**　[示例图片](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/exampleimg.png) · [SDR 视频](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideo.mp4) · [HDR 视频](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases/download/V5.0/examplevideoHDR.mp4)

![Desktop Video Wallpaper 演示：视频壁纸在 macOS 窗口后方播放](https://github.com/user-attachments/assets/39f8555f-e311-47ed-8d0c-00a610b10b22)

## 常见问题

**Mac 怎么把视频设为壁纸？**
安装本应用，选择显示器，再选一个视频文件即可。视频会一直作为桌面背景播放；打开「开机自启动」后，每次重启都会自动恢复。

**动态壁纸会不会很耗电？**
默认的「自动」模式会在桌面被其他窗口遮挡时暂停播放，在低电量模式或机身过热时暂停得更积极；息屏或锁屏时始终暂停。

**支持多显示器和多个桌面（Spaces）吗？**
支持。每块屏幕有各自的壁纸和设置，壁纸会显示在所有桌面上。

**会上传我的数据吗？**
不会。没有账号、统计或云同步；文件只在本地读取，且不会被修改。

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

## 探索

离线体验 **12 款内置动态场景** —— 极光、流体渐变、雨夜玻璃、波浪、云海、流光、星尘、像素夜城、像素营火、时序时钟、水墨与霓虹网格。悬停卡片可触发单实例实时预览，支持按分类和标签筛选，自定义色相、速度、帧率上限与渲染比例，并可在墙纸检查器中随时调参。波浪使用 [Vanta](https://github.com/tengbao/vanta) 和 Three.js（[许可说明](Desktop%20Video/Desktop%20Video/Scenes.bundle/SceneLicenses.txt)）。

内置 **ESO CC BY 4.0 天文延时视频精选快照**（1080p / 4K H.264 MP4），显示卡片时自动加载封面，点击下载时支持断点续传、HTTPS 安全重定向、镜像回退与可选 SHA-256 校验。

在 **Wallhaven** 按排序、分辨率、比例与快捷主题搜索安全分级图片，支持直接下载入库或立即应用。

在 [**订阅**](docs/subscriptions.md) 添加 JSON v1 或 Aerial 在线源（含推荐源一键订阅），离线检索缓存索引并选择视频画质，刷新完全由用户手动触发。

在 **壁纸包** 安全导入社区 Lively `.zip` / `.lively` 压缩包或本地 HTML5/WebGL 文件夹，自动拦截路径穿越、符号链接、可执行文件与外部网络访问；内联 `<script>` 默认禁用，可按包显式确认开启（仍禁止联网）。

可在「探索」顶部或「通用设置」查看托管下载目录占用，安全清理未被壁纸库、历史、队列和当前屏幕引用的下载文件，绝不会触碰用户本地素材。

## 未来计划

- 更多精选在线壁纸源
- 多视频流同时播放的进一步性能优化
- 视频用法演示

## 反馈

欢迎在 [Issues](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/issues) 和 [Discussions](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/discussions) 提交问题与建议。如果这个应用对你有帮助，点一个 ⭐ 可以让更多人找到它。

## 许可证

[GNU General Public License v3.0](LICENSE) © 2025–2026 Zijia Tang
