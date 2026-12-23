# Change Log · 更新日志

Release notes for **Desktop Video Wallpaper**, the free, open-source live wallpaper app for macOS (video, image, GIF and web wallpapers). Newest first; every entry is written in Chinese, then English.

**Desktop Video Wallpaper**（macOS 动态壁纸 / 视频壁纸应用）的更新记录，最新的在最上面；每条先中文、后英文。

[Download · 下载](https://github.com/TzJ2006/desktop-video-wallpaper-for-mac/releases) · [README](README.md) · [中文说明](README.zh-CN.md)

Jump to · 跳转： [6.0](#version-60-2026-12-22) · [5.0](#version-50-2026-12-08) · [4.1](#version-41-2026-03-02) · [4.0](#version-40-2025-09-16) · [3.1](#version-31-2025-06-28) · [3.0](#version-30-2025-06-25) · [2.0](#version-20-2025-04-26) · [1.0](#version-10-2025-03-26)

### Version 6.0 hot-fix 1 (2026-12-23)

- 新增通过 tzj2006/tap 安装 Desktop Video 6.0 的 Homebrew Cask，并在中英文 README 中说明安装、升级和卸载方法
- Add a Homebrew cask for Desktop Video 6.0 via tzj2006/tap and document installation, upgrades and removal in both READMEs

### Version 6.0 (2026-12-22)

- 更新中英文 README 截图和 15 秒有声演示，展示作者拍摄的机翼晚霞和雪景，以及在「探索」中预览、调色和应用流体渐变的过程
- Refresh both READMEs with new screenshots and a 15-second demo with sound featuring the author’s flight and snowfall footage and showing how to preview, recolor and apply a fluid wallpaper in Discover

- 发布 6.0 正式版，更新版本号、系统要求表与自选文件读写权限说明
- Release 6.0 and update the version, compatibility table and user-selected file access notes
- 将自定义下载隔离在带标记的专用子目录中，防止清理用户已有的同名文件夹，并添加回归测试
- Isolate custom downloads in a marked subfolder to protect existing user folders during cleanup and add regression tests

- 改为显示精选卡片时自动加载 ESO 封面，修正视频和封面链接，保留旧下载识别，同步更新五种语言的联网说明
- Load ESO covers when featured cards appear, correct video and cover URLs, recognize earlier downloads and update network notices in five languages
- 限制封面传输与解码尺寸，取消无人使用的请求，避免预览重复读取视频，并补充封面解析测试
- Bound cover transfers and decoded dimensions, cancel unused requests, avoid redundant video reads during preview and test cover decoding
- 简化 Wallhaven 首次加载为单个转圈，避免保存或删除图片后重新加载整页缩略图，并移除搜索词日志
- Show a single spinner on initial Wallhaven load, keep thumbnails when saving or deleting images and omit search terms from logs

- 新增 9 款内置离线动态壁纸（极光、流体渐变、雨夜玻璃、云海、像素夜城、像素营火、时序时钟、水墨、霓虹网格），共 12 款零联网动态场景
- Add 9 built-in offline dynamic scenes (Aurora, Fluid Plasma, Rain Glass, Cloud Sea, Pixel City, Pixel Campfire, Chronos Clock, Ink Wash, Cyber Grid) for 12 total zero-network scenes
- 升级下载传输引擎：支持断点续传、最多 3 次 HTTPS 安全重定向、镜像回退与可选 SHA-256 校验，并新增托管下载空间统计与引用安全清理弹窗
- Upgrade transfer engine with resumable downloads, HTTPS-only redirects (max 3 hops), mirror fallback and optional SHA-256 verification, plus managed download storage stats and reference-checked cleanup sheet
- 重构「探索」页为商店式布局：新增焦点横幅、分类标签、单实例悬停实时预览、精选在线视频快照（ESO CC BY 4.0）以及 Wallhaven 排序/分辨率/比例筛选与快捷主题
- Redesign Discover into a store-style layout with spotlight banner, category chips, single-instance hover live preview, curated CC BY 4.0 ESO video snapshot, and Wallhaven sort/resolution/ratio filters with quick topics
- 新增社区 Lively `.zip` / `.lively` / 本地文件夹安全导入器与壁纸包管理页（拦截路径穿越、符号链接与可执行文件），支持按包确认启用内联脚本并在墙纸检查器实时调参
- Add safe Lively `.zip`/`.lively`/folder importer and Packages view (blocking Zip-Slip, symlinks and executables), per-package opt-in inline script toggle, and live parameter editing in the wallpaper inspector
- 补充全部 5 种语言本地化、协议文档与单元测试，覆盖场景隔离、断点校验、存储清理与壁纸包安全导入
- Update 5-language localizations, subscription docs and unit/integration tests covering scene isolation, transfer integrity, storage cleanup and package import security
- 新增按显示器保存的视频播放倍速调节（0.25×–2×），并在跟随模式间自动同步
- Add per-display video playback speed control (0.25×–2×) synced across followed displays
- 升级下载管理弹窗：支持自定义下载位置（安全作用域书签）及恢复默认、查看已下载视频/图片列表、在访达中定位与单文件安全删除
- Upgrade Downloads manager sheet with custom download location (security-scoped bookmark) and reset, downloaded video/image list, Reveal in Finder, and safe single-file deletion
- 新增探索页与订阅页视频预览弹层（本地文件或轻量 HTTPS 流式循环播放、首帧与封面按需加载）
- Add video preview sheet in Discover and Subscriptions (local or lightweight HTTPS looping preview, on-demand first frame and cover loading)
- 将 Wallhaven 默认页改为随机推荐（带 6 位 seed 与「换一批」按钮），补充快捷筛选与重试状态
- Switch Wallhaven tab default to random recommendations with 6-character seed and Shuffle button, plus quick presets and retry state
- 显式关闭壁纸窗口与检测 overlay 的窗口阴影（系统顶部菜单栏半透明薄雾需在 macOS 系统设置中调整）
- Explicitly disable window shadows on wallpaper and detection overlay windows (macOS system menu bar translucency is controlled in System Settings)
- 从推荐订阅中移除含 `example.org` 占位地址的示例源，并为内置精选源添加远程不可用时的离线快照回退
- Remove the placeholder `example.org` spec example from recommended feeds and fall back to the bundled offline snapshot when the curated feed is unreachable

- 新增 JSON v1 与 Aerial 在线订阅、手动刷新、本地检索、多画质选择、下载进度与取消，提供中英文协议示例和测试
- Add JSON v1 and Aerial subscriptions, manual refresh, local search, quality selection, download progress and cancellation with bilingual documentation, a sample feed and tests
- 将内置场景迁至统一的网页包加载器和 Lively 参数面板，保留各屏设置，拦截元数据符号链接并在网络隔离规则失败时停止加载
- Move built-in scenes to the shared web package loader and Lively panel, preserve display settings, reject metadata symlinks and stop loading if isolation rules fail
- 新增按需联网的 Wallhaven 安全分级搜索、分页、原作链接、下载校验与入库，支持在 Finder 管理下载文件
- Add on-demand Wallhaven SFW search, paging, source links, validated image imports and Finder access to downloads
- 新增按显示器保存场景参数、五种语言界面、第三方许可说明及在线搜索模拟测试，更新中英文隐私与使用说明
- Save scene controls per display, localize Discover in five languages, include third-party notices and mock search tests, and update both privacy and usage guides
- 新增离线 HTML5 / WebGL 壁纸包加载器（`dv-wallpaper://` 隔离协议、路径安全与 CSP / 网络拦截）、Lively 参数协议解析与原生 SwiftUI 参数面板
- Add offline HTML5/WebGL wallpaper package loader (`dv-wallpaper://` isolated scheme, path safety, CSP and network blocking), Lively properties parser and native SwiftUI properties panel
- 新增「探索」离线动态场景原型（Vanta.js Waves、Silk、Stars）以及离线安全、冻结暂停与性能基准测试
- Add offline Discover dynamic scene prototypes (Vanta.js Waves, Silk, Stars) along with offline security, freeze-pause and performance benchmark tests

### Version 5.0 hot-fix 1 (2026-12-15)

- 清理 Git 历史中的 Xcode 个人状态、DMG 和系统临时文件，合并开发分支并更新构建说明
- Remove Xcode user state, DMGs and temporary files from Git history, merge development branches and update build notes
- 将文档图片和安装包素材分别归入 docs 和 scripts，移出旧版 SoundControl 工程、冗余图片和本地工具权限配置
- Group README images under docs and installer artwork under scripts, and remove the retired SoundControl project, unused images and local tool permissions from the checkout
- 在中英文 README 中补充跳过示例素材的轻量克隆方法和按需下载示例的命令
- Document how to clone without sample media and fetch the samples later in both READMEs
- 将示例图片和两段视频移至 V5.0 发布附件，在中英文 README 中添加下载链接并简化克隆命令
- Move the sample image and both videos to the V5.0 release, link them from both READMEs and simplify cloning

### Version 5.0 (2026-12-08)

- 5.0 正式版：以下为今天的改动，5.0 周期内的全部变化见下方各预览版条目。从 4.1 升级后，壁纸、壁纸库、历史记录与文件权限自动迁移；注意从未选过播放模式的用户，默认模式由「始终播放」变为「自动」（窗口盖住壁纸时暂停）
- 5.0 stable release: the entries below are today's changes; everything else in the 5.0 cycle is listed under the preview headers. Upgrading from 4.1 migrates wallpapers, the library, history and file access automatically; note that for users who never picked a playback mode the default changes from Always Play to Automatic (pause while windows cover the wallpaper)
- 修复连播中手动换了一张不在队列里的壁纸后，再从队列移除别的项会立刻把这张壁纸换掉
- Fix the slideshow replacing a wallpaper you just picked from outside the queue as soon as another item was removed from the queue
- 修复屏幕被清除壁纸后设为跟随、再停止跟随，它自己的连播要到重启才恢复
- Fix a screen whose wallpaper was cleared, then set to follow and un-followed, not restarting its own slideshow until relaunch
- 在跟随中的屏幕上点历史记录，改为应用到它跟随的屏幕（原先只换本屏，与主屏不一致，并把主屏的缩放写进本屏自己的设置）
- Clicking a history entry on a following screen now applies it to the screen it follows (it used to change only that screen, leaving it out of step with its leader and saving the leader's scale as its own)
- 修复图片壁纸在连播中被手动暂停、随后关闭连播时，播放按钮消失、暂停无法取消
- Fix the play button disappearing (leaving the pause stuck) when a slideshow was turned off while an image wallpaper was paused by the user
- 几何遮挡判断与系统遮挡一样带 0.5 秒防抖（切换 App、拖动窗口经过时不再立刻暂停）；切换到「自动」模式、解除挂起时先刷新遮挡结果，不再短暂播放一下又暂停
- Geometric cover detection now uses the same 0.5 s debounce as the system one (no instant pause when switching apps or dragging a window past); switching to Automatic or resuming from suspension refreshes the result first instead of briefly playing and pausing again
- 数据安全加固：壁纸库 / 历史文件损坏被移到「.corrupt」后，之后的启动也不再清理书签（恢复该文件仍能找回文件权限）；书签文件存在但读取失败时不再当作空文件覆盖；旧版每屏书签迁移时先落盘再删除旧键
- Data safety: after a damaged library / history file is moved to ".corrupt", later launches no longer purge bookmarks either (restoring the file still restores file access); a bookmark file that exists but cannot be read is no longer treated as empty and overwritten; bookmarks copied by the legacy per-screen migration are written to disk before the old keys are removed
- 修复「自动」模式有时不暂停：系统只把完全不透明的窗口算作遮挡，毛玻璃窗口、半透明背景窗口（如开了透明度的终端）、不透明度小于 1 的窗口盖住壁纸时不会触发暂停。现在另外按窗口位置做几何判断（普通窗口合起来盖住检测区域即视为被遮挡；每秒检查一次，切换 App / 空间时立即检查，只读取窗口位置，不需要屏幕录制权限）
- Fix Automatic mode sometimes not pausing: the system only counts fully opaque windows as covering, so vibrancy windows, windows with a translucent background (e.g. a terminal with transparency) and windows with an alpha below 1 never triggered the pause. The app now also checks window geometry (normal windows that together cover the detection area count as covering; checked once a second and immediately on app / Space switches; it reads window positions only and needs no Screen Recording permission)

### Version 5.0 Preview 1206 (2026-12-06)

- 「跟随」下拉框在各显示器页面上宽度一致：按所有接入显示器中最长的名称定宽（原先随各页候选名称定宽，切换标签时长短不一）
- The Follow pop-up is now the same width on every display page: it is sized to the longest name among all connected displays (it used to size to each page's candidates, so its length changed between tabs)
- 修复播放队列里每行右侧的「×」点击无效：按钮位于可拖动的行内部，按下鼠标被拖动手势吃掉；现在按钮叠在拖动区域之上
- Fix the "×" on a play-queue row doing nothing: the button sat inside the draggable row, so the drag gesture swallowed the click; it is now layered above the draggable area
- 显示器标签栏：标签宽度随名称加宽（不再把「Built-in Retina Display」截成「Built-i…isplay」）；选中标签与队列当前项的名称改用正文色，强调色文字叠在强调色底上、背后是亮色壁纸时几乎看不清
- Display tab bar: tabs grow to fit the display name (no more "Built-i…isplay"); the selected tab's label and the current queue item's name use the primary text color, since accent text on the accent selection fill was nearly unreadable over a bright wallpaper
- 自动连播栏收起且连播关闭时，摘要也显示队列项数（「已关闭 · N 项」），把壁纸拖到收起的卡片上能看到已加入
- The collapsed slideshow bar now shows the queue size even while the slideshow is off ("Off · N items"), so dropping wallpapers onto the collapsed card gives visible feedback
- 修复壁纸库缩略图右下角的类型标签（视频 / 图片 / 网页）被裁掉一截：缩略图按填充放大后比磁贴大，标签跟着对齐到了磁贴之外；队列徽标与多选勾选圈同样受影响，一并修复
- Fix the type badge (Video / Image / Web) in the corner of library thumbnails being cut off: the thumbnail is larger than the tile after aspect-fill, and the badge was aligned to the image edge outside the tile; the queue badge and the multi-select check mark were affected the same way and are fixed too
- 自动连播改为「播放队列」模式并与壁纸库分开：每块屏幕有自己的队列，连播只播放队列里的内容；可从壁纸库拖入、右键「加入队列 / 下一个播放」、用「选择」多选后一次加入，也可「加入整个壁纸库」；队列内可拖动排序、点按立即播放、移除、清空；支持顺序 / 随机，连播运行中编辑队列不打断当前项。升级前连播已开启的用户，原连播内容会自动放入队列
- The slideshow now plays a per-screen play queue that is separate from the library: add items by dragging from the library, with "Add to Queue" / "Play Next" in the context menu, by multi-selecting with "Select", or with "Add Entire Library"; reorder by dragging, click to play now, remove or clear; sequential or shuffle order, and editing the queue while it runs does not interrupt the current item. If the slideshow was on before the update, its items are put into the queue automatically
- 播放模式与连播设置（开关、顺序、循环、图片间隔）改为每块屏幕各自一份；没有单独设置过的屏幕沿用原来的全局值
- Playback mode and slideshow settings (switch, order, loop, image interval) are now per screen; screens that were never configured keep the previous global values
- 多显示器：壁纸页顶部改为显示器标签栏（概览 + 每块显示器），概览列出各屏当前壁纸与状态并集中放置「任一屏幕被遮挡时全部暂停」和「同步相同视频」；每块屏幕可选择「跟随」另一块屏幕，跟随后镜像其壁纸、播放模式、连播与队列、缩放（音量与手动暂停仍各自独立）
- Multiple displays: the Wallpaper page now has a display tab bar (Overview + one tab per display); Overview lists each display's wallpaper and state and hosts "pause all when any screen is covered" and "Sync same videos"; a display can follow another one, mirroring its wallpaper, playback mode, slideshow and queue, and scale (volume and manual pause stay independent)
- 文档：重写 README（英文为主，中文版移至 `README.zh-CN.md`，原 `README-EN.md` 删除），补全 5.0 的功能、系统要求、常见问题与从源码构建的说明，并修正指向旧仓库名的链接；更新日志加上简介与版本跳转；`SECURITY.md` 的系统版本表改为实际支持范围
- Docs: rewrite the README (English is now the main one, Chinese moved to `README.zh-CN.md`, the old `README-EN.md` removed) with the 5.0 feature set, requirements, an FAQ and build-from-source steps, and fix links that pointed at the old repository name; the change log gains an intro and version jump links; the macOS table in `SECURITY.md` now states the actual supported range
- 文档：README 的界面截图换成 5.0 新界面（壁纸页与通用页，存放在 `statics/screenshots/`）
- Docs: replace the README screenshots with the 5.0 interface (Wallpaper and General pages, stored in `statics/screenshots/`)
- 窗口失去焦点时保持玻璃外观，不再换成纯色（深色外观下界面会突然变黑）；只有开启「减少透明度」时才使用纯色表面
- Keep the glass look when the window loses focus instead of switching to a flat fill (which made the whole UI turn black in dark mode); the flat surface is now used only with Reduce Transparency
- 「播放」页并入「壁纸」页：播放模式与自动连播成为壁纸页上两条默认收起的折叠栏，侧边栏减为壁纸 / 历史记录 / 通用三项；最小窗口下首屏即可看到壁纸库第一排
- Merge the Playback page into the Wallpaper page: playback mode and slideshow are now two collapsible bars (collapsed by default) on the Wallpaper page, and the sidebar is down to Wallpaper / History / General; the first row of the library is visible without scrolling even at the minimum window size
- 播放模式栏：收起时可直接用系统分段控件切换模式并显示当前灵敏度；展开后是模式说明、多屏「全部暂停」开关、灵敏度滑块和文字按钮「恢复默认设置」；灵敏度数值改用主文字色，说明改为单一方向的表述
- Playback mode bar: switch modes with a native segmented control without expanding it (the current sensitivity is shown next to the title); expanding reveals the mode description, the multi-display pause-all switch, the sensitivity slider and a text "Restore Defaults" button; the sensitivity value uses the primary text color and its hint now describes one direction only
- 自动连播栏：头部显示状态摘要与开关；「下一个」是单屏操作，移到上方该屏的控制行；展开后关闭状态只有来源与条目数，打开后才有顺序、循环与图片间隔
- Slideshow bar: the header shows a status summary and the switch; Next acts on one screen, so it moved to that screen's control row; when expanded it shows only source and item count while off, plus order, loop and image interval while on
- 壁纸检查器重排：与预览等高、右边缘与下方卡片对齐并使用同一玻璃材质；清除按钮移到标题行最右（悬停变红），不再紧贴播放键；标题行与播放行平分高度，播放行始终一行（宽度不够时音量区域自动变紧凑）
- Rework the wallpaper inspector: same height as the preview, right edge aligned with the cards below and the same glass surface; the clear button moved to the end of the title row (red on hover) instead of sitting next to the play button; the title row and the playback row split the height evenly and the playback row always stays on one line (the volume area gets more compact when space is tight)
- 播放按钮三态更清楚：播放中 ⏸；已自动暂停为次要色 ⏸ +「已自动暂停」胶囊（悬停说明原因，点按 = 保持暂停）；手动暂停为强调色 ▶ +「已手动暂停」胶囊；迷你控制器同步
- Clearer three-state play button: pause while playing; a dimmed pause plus a "Paused automatically" pill when paused automatically (hover explains why, clicking keeps it paused); an accent play plus a "Paused by you" pill when paused manually; the mini controller matches
- 全局静音时，音量区域换成可点按的「已全局静音 · 取消」胶囊，可就地关闭全局静音；单屏静音时滑块变淡
- While global mute is on, the volume area becomes a clickable "Muted globally · Turn Off" pill that turns it off in place; the slider is dimmed while a single screen is muted
- 通用页统一为「左标题 + 右控件」的行：开关改为小号并靠右，下拉框右边缘对齐，文字与卡片头部的大小与壁纸页一致；屏幕保护卡片改为「空闲时自动进入屏保」开关行 +「空闲多久后开始 … 分钟」行，并补全「启动屏幕保护程序」菜单项的西班牙语、法语、繁体中文翻译
- The General page now uses uniform "title on the left, control on the right" rows: small right-aligned switches, pickers aligned on the right edge, and text and card headers sized like the Wallpaper page; the Screen Saver card is now a "Start automatically when idle" switch row plus a "Start after idle for … minutes" row, and the Start Screen Saver menu item gained its missing Spanish, French and Traditional Chinese translations
- 播放模式由五种收敛为三种：总是播放、自动（被遮挡时暂停）、始终暂停；原「省电」迁移为自动，原「省电+」迁移为自动并开启新选项「任一屏幕被遮挡时暂停全部屏幕」；过热与低电量模式的处理并入自动
- Reduce the five playback modes to three: Always Play, Automatic (pause when covered) and Always Paused; the old Power Save migrates to Automatic and Power Save Plus to Automatic with the new "Pause all screens when any screen is covered" option; thermal and Low Power handling are part of Automatic
- 播放 / 暂停按钮改为三态：播放中、你已暂停、已自动暂停（附说明）；手动播放不再绕过自动策略，避免「点了播放又被悄悄停掉」
- The play/pause button now has three states: playing, paused by you, and paused automatically (with a hint); manual play no longer bypasses the automatic policy, so playback is not started and then silently stopped again
- 播放模式说明、副标题与「遮挡检测灵敏度」（原「空闲暂停灵敏度」）的文案改为与实际行为一致，并补全法语、西班牙语翻译
- Rewrite the mode descriptions, subtitles and the "Cover Detection Sensitivity" label (formerly "Idle Pause Sensitivity") to match actual behavior, and complete the French and Spanish translations
- 新增「填充屏幕」缩放模式，并作为新屏幕的默认值；已保存的缩放设置保持原含义
- Add a "Fill Screen" scale mode, now the default for screens with no saved setting; existing saved scale settings keep their meaning
- 修复 Retina 屏上自定义缩放把像素当作点：现在「100%」为一个媒体像素对应一个物理像素。注意：已保存的自定义百分比在 Retina 屏上会显示为原来的一半大小
- Fix custom scale treating pixels as points on Retina displays: "100%" now maps one media pixel to one physical pixel. Note: saved custom percentages render at half their previous size on Retina displays
- 播放列表并入壁纸库：连播直接从壁纸库取素材（全部 / 仅视频 / 仅图片），连播设置与「下一个」移到壁纸页；原播放列表内容自动迁入壁纸库
- Merge the playlist into the library: the slideshow now plays from the library (all / videos only / images only), and the slideshow settings and "Next" move to the Wallpaper page; existing playlist items are migrated into the library
- 壁纸库与历史记录拆分为两个独立存储并迁到 Application Support 下的文件，不再作为大块 JSON 存在 UserDefaults；旧数据一次性迁移，文件损坏时先另存备份再写入
- Split the library and the history into two stores kept as files in Application Support instead of large JSON blobs in UserDefaults; old data is migrated once, and a corrupt file is moved aside before anything is written
- 每块屏幕的设置合并为一条配置（上次内容、缩放、音量），旧的零散键一次性迁移；不再写入按屏幕的书签副本，也不再创建在沙盒中重启后无效的非安全作用域书签
- Store each screen's settings as one config value (last content, scale, volume), migrated once from the old scattered keys; stop writing per-screen bookmark copies and non-security-scoped bookmarks that cannot work after relaunch in the sandbox
- 屏保：所有屏幕垫不透明黑底，空屏、图片或缩小的视频不再透出正在工作的窗口；手动启动不再悄悄打开自动屏保，也不再被全屏应用静默拦截；进入时激活应用，键盘与鼠标都能可靠退出；屏保期间拔插显示器会同步增删窗口
- Screensaver: every screen gets an opaque black backing so empty screens, images and scaled-down videos no longer show the windows behind; manual start no longer turns on the idle screensaver or gets silently blocked by full-screen apps; the app activates on entry so keyboard and mouse dismiss it reliably; windows follow display hot-plug while it runs
- 屏保抑制检测不再随壁纸窗口销毁：清除壁纸或新接入显示器后，全屏应用仍能阻止自动屏保
- Screensaver suppression detection no longer disappears with the wallpaper window: full-screen apps still block the idle screensaver after clearing a wallpaper or connecting a new display
- 连播：手动更换壁纸后连播从所选内容继续，不再被旧计时器换掉或卡死；清除壁纸后该屏不再被连播放回内容；图片计时器在遮挡结束后按剩余时间继续；修改图片间隔立即生效；单项循环不再反复重建播放器
- Slideshow: after a manual wallpaper change it continues from the chosen item instead of being replaced by a stale timer or stalling; a cleared screen is no longer refilled; held image timers resume with the remaining time; interval changes apply immediately; a single looping item no longer rebuilds the player each round
- 图片连播的搁置规则改为复用统一的播放策略，不再有第二份语义不同的实现
- Image slideshow holding now reuses the single playback policy instead of a second implementation with different semantics
- 更换壁纸时先校验新文件再拆除旧内容，新文件不可读时保留原壁纸；视频无法播放时按加载失败处理
- Validate the new file before tearing down the old content when changing wallpapers, keeping the current wallpaper if the new file is unreadable; a video that cannot play is handled as a load failure
- 可播放屏幕集合变化（换成图片、清除、断开显示器）后重新评估所有屏幕的播放状态；分辨率变化后图片按新尺寸重新解码
- Re-evaluate every screen's playback when the set of playable screens changes (switch to an image, clear, display removed); re-decode images at the new size after a resolution change
- 网页壁纸：加载失败的错误页不再被当作已加载页面，也不会被存为网站预览图；元素全屏结束后正确冻结；解冻时残留的快照不再短暂盖住新壁纸；启动恢复不再重复写入历史
- Web wallpapers: the load-failure page is no longer treated as a loaded page or stored as the site's preview; pages freeze correctly after element fullscreen ends; a leftover snapshot no longer briefly covers the new wallpaper on unfreeze; launch restore no longer writes history again
- 缩略图：失败记录会过期并在挂载卷或回到前台时清空，外置盘重新接入后自动恢复；磁盘缓存键改为按文件地址，重启后可以命中；条目从壁纸库和历史中移除时同步删除缩略图
- Thumbnails: failure records expire and are cleared on volume mount or app activation, so they recover when an external drive returns; the disk cache is keyed by file location and is hit again after relaunch; thumbnails are deleted when an item leaves both the library and the history
- 壁纸库：达到 1000 项上限时不再静默丢弃最早的条目，改为跳过放不下的新条目并提示数量；导入文件夹时不再漏掉只在历史中出现过的文件；历史的每屏 100 条上限对库内条目同样生效
- Library: at the 1000-item cap it no longer silently drops the oldest items but skips new ones that do not fit and reports how many; folder import no longer misses files that existed only in history; the 100-per-screen history cap now applies to library items too
- 画廊：顶部统一的导入入口（支持多选、文件与文件夹混选），单击即应用壁纸，未找到媒体时给出提示；历史记录可删除单条
- Gallery: one import entry at the top (multiple selection, files and folders mixed), single click applies a wallpaper, and a message appears when no media was found; single history rows can be removed
- 静音：扬声器图标可直接点击切换；全局静音开启时单屏静音控件禁用并显示提示，不再因单屏操作解除全局静音；修复把音量拖到 0 后取消静音只恢复到约 1%
- Mute: the speaker icon toggles mute directly; while global mute is on, per-screen mute is disabled with a hint instead of clearing global mute; fix unmute restoring only about 1% after dragging the volume to 0
- 迷你控制器：注入主题配色，深色外观或「减少透明度」下不再白底白字；外观跟随系统不再依赖主窗口；主窗口可最小化并联动显示迷你控制器，且不会收起用户手动打开的面板
- Mini controller: theme tokens are injected so it is no longer light-on-light in dark appearance or with Reduce Transparency; following the system appearance no longer depends on the main window; the main window can be minimized to show the mini controller, and a manually opened panel is not auto-hidden
- 界面：四个页面统一使用同一种页标题；通用页下拉框改为系统样式；播放模式分段整段可点；窄窗口与长文案下控件自动换行；补充无障碍标签
- UI: all four pages use the same page header; General uses system-style menus; whole playback-mode segments are clickable; controls wrap at narrow widths and with long strings; accessibility labels added
- 移除旧的偏好设置窗口（⌘, 改为打开主窗口的「通用」页）、主窗口首次打开的 1.25 秒延迟及其余未使用代码，清理约 40 个废弃文案词条；修复「关于」窗口图标与两处重复本地化
- Remove the old Preferences window (⌘, now opens the General page of the main window), the 1.25 s first-open delay of the main window and other unused code, and about 40 obsolete string keys; fix the About icon and two double-localized strings
- 结构重构：壁纸管理器拆分为每屏一个会话对象与视频 / 图片 / 网页三种渲染对象，去掉约 27 个按屏幕索引的并行字典；播放策略抽为无副作用的纯函数；屏保、迷你控制器、状态栏菜单从 AppDelegate 拆为独立控制器；界面改为观察每屏状态对象；启动与唤醒路径的多处固定延时改为显式信号
- Restructure: the wallpaper manager is split into one session object per screen with video / image / web renderers, removing about 27 parallel per-screen dictionaries; the playback policy is a side-effect-free pure function; the screensaver, mini controller and status-bar menu are separate controllers instead of living in AppDelegate; views observe a per-screen state object; several fixed delays on the launch and wake paths are replaced by explicit signals
- 退出时同步写入历史、壁纸库、书签与日志，避免刚做的修改丢失
- Flush the history, library, bookmarks and log synchronously at quit so recent changes are not lost
- make-dmg.sh：启用公证时预先检查 Developer ID 签名与 Hardened Runtime，先写临时文件、全部成功后再改名，并显式检查公证结果
- make-dmg.sh: when notarization is enabled it checks Developer ID signing and the hardened runtime up front, writes to a temporary file that is renamed only after everything succeeds, and checks the notarization status explicitly
- 修复合盖或外接屏息屏再唤醒后连播停在同一个视频；连播来源为空时正在播放的视频不再定格在末帧；连播改为通过播放器提供的明确接口切换循环 / 单次播放
- Fix the slideshow sticking on one video after display sleep with the lid closed or an external display; a playing video no longer freezes on its last frame when the slideshow source becomes empty; the slideshow now switches loop / play-once through an explicit player API
- 屏保：系统拒绝激活应用、键盘无法退出时自动结束屏保，不再停在按键会落到下层应用的状态；屏保期间点击不会作用到网页壁纸
- Screensaver: if the system refuses to activate the app so keys could not dismiss it, the screensaver ends itself instead of leaving keystrokes going to the app underneath; clicks no longer reach a web wallpaper while it runs
- 文件所在的卷被卸载时标记为不可用并显示提示，卷重新挂载后自动恢复播放
- When the volume holding a wallpaper file is unmounted the screen is marked unavailable with a hint, and playback resumes automatically once the volume is mounted again
- 迁移旧数据前先把被移除的旧设置完整备份到 Application Support 下的 LegacyDefaultsBackup.plist；部分损坏的旧数据原样导出；文件被移动过时迁移到新位置
- Before migrating, back up every old setting that will be removed to LegacyDefaultsBackup.plist in Application Support; partly corrupt old data is exported as is; a moved file migrates to its new location
- 连播开启时被清除壁纸的屏幕在重启后保持为空；连播切换后几秒内修改的缩放或音量不再被延迟写入覆盖
- A screen cleared while the slideshow is on stays empty after relaunch; scale or volume changed within seconds of a slideshow switch is no longer overwritten by a deferred write
- 新增单元测试 target（Desktop VideoTests，70 个测试）：播放策略真值表、缩放布局、各屏配置与旧数据迁移、文件存储、壁纸库与历史上限、连播顺序
- Add a unit-test target (Desktop VideoTests, 70 tests): playback policy truth table, scale layout, per-screen config and legacy migration, file-backed stores, library and history caps, slideshow ordering
- 单元测试的隔离 UserDefaults 套件改用可复用的固定序号名称并在结束时删除 plist，不再在沙盒 Preferences 目录里越积越多残留文件
- Unit tests now use reusable numbered names for their isolated UserDefaults suites and delete the plist afterwards, so leftover files no longer pile up in the sandbox Preferences folder

### Version 5.0 Preview 1205 (2026-12-05)

- 修复主窗口在前台时整窗发灰、文字难以辨认：整窗玻璃底层误用前景色填充的形状作为玻璃内容（深色外观下为白色），现改为透明占位
- Fix the main window turning into a grey haze with unreadable text while frontmost: the full-window glass base used a foreground-filled shape as glass content (white in dark appearance); it now uses a transparent placeholder
- 修复「跟随系统」外观在深色系统下可能套用浅色配色：主题配色改为取实际生效的明暗，不再依赖启动早期读取的系统值
- Fix the "System" appearance sometimes applying light colors on a dark system: theme tokens now follow the effective color scheme instead of a value read too early at launch
- 侧边栏各项改为图标定宽、左对齐，选中底色改为内缩圆角；主内容区隐藏右侧滚动条
- Sidebar items are now leading-aligned with fixed-width icons and an inset rounded selection; the main content area hides its scroll indicator
- 最低系统版本降至 macOS 14.0；macOS 26 使用原生 Liquid Glass，macOS 14/15 自动退化为系统材质（同形状裁剪 + 细描边），无需用户设置
- Lower the minimum system to macOS 14.0; macOS 26 uses native Liquid Glass and macOS 14/15 automatically fall back to system materials (same shape, hairline border), with no user setting
- 保持 arm64 + x86_64 通用二进制，并通过 LSRequiresNativeExecution 禁止在 Apple 芯片上经 Rosetta 转译运行
- Keep the app a universal arm64 + x86_64 binary and add LSRequiresNativeExecution so it can no longer run translated under Rosetta on Apple silicon
- 版本号改为合法的数字格式 5.0，预览标签单独存放（关于窗口显示「5.0 Preview 1205」）；Build Number 仅在 Archive 时写入，格式 YYYYMMDD.HHMM
- The version is now the valid numeric 5.0 with the preview label stored separately (About shows "5.0 Preview 1205"); the build number is stamped only at Archive time as YYYYMMDD.HHMM
- 移除多余的「用户所选文件读写」权限，仅保留只读；移除空的测试 target 与重复 scheme，合并 Periphery 配置，修正 .gitignore
- Remove the redundant user-selected read-write entitlement (read-only remains); remove the empty test targets and duplicate scheme, merge the Periphery configs and fix .gitignore
- make-dmg.sh 打包前校验架构、原生运行与签名，失败时自动清理，修正卷图标，并支持可选的签名 / 公证
- make-dmg.sh now verifies architectures, native execution and signature before packaging, cleans up on failure, fixes the volume icon and supports optional signing/notarization
- 视频改为直接从文件流式播放，不再整文件读入内存并复制到临时文件；启动时清理旧版本遗留的临时副本；移除无效的「视频缓存上限」设置
- Stream videos directly from the file instead of reading them into memory and copying them to a temp file; clean up temp copies left by older versions; remove the non-functional "Max video cache" setting
- 新增「系统挂起」状态：息屏、睡眠、锁屏或切换用户时所有模式（含总是播放）都暂停，唤醒 / 解锁后按策略恢复
- Add a system-suspended state: every mode, including Always Play, pauses while displays sleep, the Mac sleeps, the screen is locked or the user is switched out, and resumes by policy afterwards
- 播放决策按屏幕独立计算：「自动」只暂停被完全遮挡的屏幕，低电量或过热时按「省电+」处理、严重过热时暂停；「省电」恢复为全部遮挡才暂停；无视频 / 网页或处于浏览模式的屏幕不再影响判断
- Playback is decided per screen: Automatic pauses only fully covered screens, behaves like Power Save Plus in Low Power Mode or when hot and pauses at critical thermal state; Power Save again pauses only when all screens are covered; screens without video/web content or in browse mode no longer affect the decision
- 壁纸视频不再阻止显示器休眠、不再出现在「正在播放」或占用媒体键，静音时停用音轨解码；图片壁纸在后台解码并按屏幕分辨率降采样
- Wallpaper video no longer prevents display sleep, appears in Now Playing or captures media keys, and stops decoding audio while muted; image wallpapers are decoded in the background and downsampled to the screen resolution
- 全局静音改为仅覆盖输出：修复静音后重启再取消静音音量变为 0、静音时调节音量被覆盖，以及从画廊 / 历史 / 连播切换时音量被重置的问题
- Global mute is now an output override only: fix volume becoming 0 after mute + relaunch + unmute, volume changes being overwritten while muted, and gallery/history/slideshow switches resetting the volume
- 自动路径（启动恢复、唤醒、连播）不再弹出文件选择面板，改为在壁纸页显示「需要重新授权」提示与「重新选择」按钮
- Automatic paths (launch restore, wake, slideshow) no longer open a file panel; the Wallpaper page shows a "needs re-authorization" notice with a "Select Again" button instead
- 修复分辨率变化后壁纸 / 遮挡窗口不重新布局、重连显示器后网页壁纸不恢复、部分格式重启后不恢复、迷你控制器播放 / 暂停按钮与图标相反的问题
- Fix wallpaper and occlusion windows not re-laying out after resolution changes, web wallpapers not restoring on display reconnect, some formats not restoring after relaunch, and the mini controller play/pause button doing the opposite of its icon
- 网页壁纸暂停改为真正暂停：挂起所有框架的媒体，并以静态快照替换、隐藏网页视图，使脚本定时器、动画与 WebGL 停止；恢复时只恢复被暂停的媒体
- Pausing a web wallpaper now truly pauses it: media in all frames is suspended and the page is replaced by a still snapshot and hidden, so timers, animations and WebGL stop; resuming only resumes the media that was paused
- 网页音量 / 静音对之后新建的媒体和 iframe 同样生效；断网失败时自动退避重试并在网络恢复时立即重载；内容进程崩溃后自动重载
- Web volume and mute now also apply to media and iframes created later; network failures retry with backoff and reload as soon as the network returns; the page reloads after its content process crashes
- 浏览模式：新窗口链接在当前视图打开，取消下载，拒绝摄像头 / 麦克风请求；双击 Esc 只作用于正在浏览的屏幕；退出后重新应用播放策略；壁纸模式隐藏滚动条
- Browse mode: new-window links open in the same view, downloads are cancelled, camera/microphone requests are denied; double-Esc only affects the browsing screen; the playback policy is re-applied on exit; scrollbars are hidden in wallpaper mode
- 修复从网页壁纸切换到视频 / 图片后旧网页仍在后台运行；移除私有 WebKit 设置；错误页内容转义并本地化；没有网页壁纸时不再清理 WebKit 缓存
- Fix the old web page running in the background after switching to a video or image; remove a private WebKit preference; escape and localize the error page; skip clearing the WebKit cache when no web wallpaper was used
- 屏保不再阻止显示器休眠，息屏、锁屏或切换用户时不会启动；空闲检测改为带容差的一次性计时，修复连播或调节设置时屏保永不启动的问题
- The screensaver no longer prevents display sleep and never starts while displays sleep, the screen is locked or the user is switched out; idle detection uses a one-shot timer with tolerance, fixing the screensaver never starting during slideshows or settings changes
- 进入屏保不再重新加载视频或写入历史，宽限期内有操作或外部应用禁止时不再进入；退出不再闪现系统桌面；时钟整秒刷新、遮罩直接绘制并多屏共用、只保留一层阴影
- Entering the screensaver no longer reloads videos or writes history and is cancelled if the user returns or another app suppresses it during the grace period; exiting no longer flashes the desktop; the clock ticks on whole seconds with a shared, directly drawn mask and a single shadow
- 连播图片计时在挂起、人工暂停、「静止」模式或屏幕被遮挡时暂停；无法播放的项自动跳过，整轮失败后在磁盘挂载、唤醒或「下一个」时重试
- Slideshow image timers hold while suspended, manually paused, in Stationary mode or while covered; unplayable items are skipped, and after a fully failed pass the slideshow retries on volume mount, wake or Next
- 编辑播放列表或切换连播设置时从当前项继续，启动不再重复加载；非循环连播结束后最后的视频转为循环；随机重洗不再紧接重复上一项
- Editing the playlist or slideshow settings continues from the current item and launch no longer loads content twice; a finished non-looping slideshow keeps its last video looping; reshuffling no longer repeats the last item
- 添加文件夹在后台枚举并批量创建书签，只收录普通文件并按路径排序；单文件书签改存独立文件并自动清理；历史记录合并写入并在后台保存
- Adding a folder scans and creates bookmarks in the background, includes only regular files and sorts them by path; per-file bookmarks move to a separate file with automatic cleanup; history writes are coalesced and saved in the background
- 发布版本不再生成调试日志，日志文件超过 1 MB 自动轮转；屏幕标识缓存复用；私有 API 代码（SpaceWallPaperManager）不再参与编译
- Release builds no longer build debug log messages and the log rotates at 1 MB; screen identifiers are cached; the private-API SpaceWallPaperManager is no longer compiled
- 网页预览改用正在运行壁纸的一次性快照（暂停时取冻结画面），不再另开实时 WKWebView；历史列表惰性加载，缩略图在后台解码、同一文件只解码一次
- The web preview uses a one-time snapshot of the running wallpaper (the frozen frame while paused) instead of a second live WKWebView; the history list loads lazily and thumbnails decode in the background, once per file
- 音量、缩放与灵敏度滑块拖动中只实时生效，松手后才保存；墙纸页、历史页与迷你浮窗共用选中显示器；迷你浮窗隐藏时暂停刷新
- Volume, zoom and sensitivity sliders apply live while dragging and save on release; the Wallpaper page, History page and mini controller share the selected display; the mini controller stops updating while hidden
- 切换外观不再重建整个窗口；窗口非活跃或开启「减少透明度」时玻璃改为纯色，降低动态壁纸上的模糊开销
- Changing the appearance no longer rebuilds the whole window; glass turns into a flat fill when the window is inactive or Reduce Transparency is on, cutting blur work over live wallpapers
- 设置：屏保开关与延迟实时生效（延迟限制为 1–1440 分钟）；「登录时启动」即时生效并显示真实状态；默认播放模式、屏保延迟与壁纸库排序修正为「自动」、5 分钟、最近添加
- Settings: the screensaver toggle and delay apply live (delay limited to 1–1440 minutes); Launch at login applies immediately and shows the real status; the defaults are corrected to Automatic, 5 minutes and Recently Added
- 修复界面文字被二次本地化导致的混合语言；补全「静音」「系统默认」「加载失败」等翻译；迷你浮窗、清除、音量、缩放等控件支持 VoiceOver
- Fix mixed languages caused by text being localized twice; add missing translations such as Mute, System Default and Failed to load; the mini controller, Clear, Volume and Zoom controls now work with VoiceOver
- 修复显示图片壁纸会清除该屏幕保存的音量，导致之后连播 / 切换到视频时以 100% 音量播放
- Fix showing an image wallpaper erasing the screen's saved volume, so later slideshow items or video switches played at 100%
- 修复暂停（冻结）中的网页壁纸在重试或崩溃重载成功后仍显示旧快照（如「加载失败」页）；屏保运行中关闭屏保开关会立即退出屏保
- Fix a paused (frozen) web wallpaper keeping a stale snapshot (such as the "Failed to load" page) after a retry or crash reload succeeds; turning the screensaver off while it runs now closes it immediately
- 迷你控制器在 macOS 26 和 14/15 上都保持玻璃效果（非激活面板不再一直显示纯色），旧系统的模糊按圆角 / 圆形裁剪；旧系统卡片在窗口焦点切换时不再明暗跳变；更正「自动」模式说明文字
- The mini controller keeps its glass look on macOS 26 and 14/15 (the non-activating panel no longer always shows the flat fill), legacy blur is clipped to the rounded/circular shape, legacy cards no longer change tone when the window gains or loses focus, and the Automatic mode description is corrected
- make-dmg.sh 的 ad-hoc 签名检测在 pipefail 下不再漏报；忽略 .audit-backup/（工程仍保持 ad-hoc 本地签名，无证书也能构建；分发需另行 Developer ID 签名并公证）
- make-dmg.sh's ad-hoc signature check no longer misses under pipefail; ignore .audit-backup/ (the project keeps ad-hoc local signing so it builds without a certificate; distribution still needs Developer ID signing and notarization)

### Version 5.0 Preview 1025 (2026-10-25)

- 更新 CLAUDE.md：补充连播/播放列表、MediaAccess、主题与 Liquid Glass 架构说明，以及 periphery、DMG 打包命令与当前版本号格式
- Update CLAUDE.md: document slideshow/playlist, MediaAccess, theming and Liquid Glass architecture, plus periphery and DMG packaging commands and the current version-header format

### Version 5.0 Preview 0626 (2026-06-26)

- 图片壁纸不再显示「播放条」：图片为静态画面且无音轨，单屏检查器中隐藏播放/暂停、同步与音量控件，仅保留「清除」按钮
- Image wallpapers no longer show the "playback bar": since images are static with no audio, the single-screen inspector now hides play/pause, sync and volume controls, keeping only the Clear button
- 新增「缩放模式」：每块屏幕可选「适应屏幕」或「自定义」缩放（相对原始尺寸 10%–400%），统一作用于图片、视频与网页壁纸；图片 / 视频按原始宽高比居中缩放（放大超出屏幕部分自动裁剪），网页用 `pageZoom` 缩放并铺满屏幕，导航后自动重应用
- Add a "Zoom mode": each screen can choose "Fit to Screen" or a "Custom" scale (10%–400% of the original size), applied uniformly to image, video and web wallpapers; images/videos scale around their original aspect ratio centered on the display (overflow is clipped), while web uses `pageZoom` and stays full-screen, reapplied after navigation
- 移除旧的「填充屏幕」（拉伸变形）选项，改由「适应屏幕 + 自定义缩放」取代；旧的每屏拉伸偏好统一迁移为「适应屏幕」；画廊 / 历史 / 连播切换壁纸时沿用该屏已设的缩放，不再强制重置
- Remove the old "Fill Screen" (distorting stretch) option in favor of "Fit to Screen + Custom zoom"; existing per-screen stretch preferences migrate to "Fit to Screen", and gallery/history/slideshow now keep each screen's chosen zoom instead of resetting it
- 修复网页壁纸大预览总是加载失败/空白：预览用的 WKWebView 现在通过导航代理上报加载完成/失败，仅在真正 `didFinish` 后才标记完成；加载中与失败时回退到「地球」占位而非空白，失败原因写入日志；WebView 嵌入自适应容器避免初始 0×0 帧导致渲染空白，切换网址时安全重载并忽略被取消的旧导航
- Fix the web wallpaper large preview always failing/blanking: the preview WKWebView now reports load success/failure via a navigation delegate and is marked done only after `didFinish`; while loading or on failure it falls back to the globe placeholder instead of a blank tile, with the failure reason logged; the web view is embedded in an auto-resizing container to avoid the initial 0×0 frame rendering blank, and reloads safely on URL changes while ignoring cancelled prior navigations
- 修复 `Localizable.xcstrings` 末尾多出一个右花括号导致本地化文件无法解析、构建失败的问题
- Fix a stray trailing closing brace in `Localizable.xcstrings` that made the localization file fail to parse and broke the build
- 修复「总是播放」偶发失效：将每屏播放决策统一收敛到 `applyPlaybackPolicy`（同时处理视频与网页），使同名视频同步、播放器复用、网页加载完成等生命周期路径都按当前模式恢复；切到「总是播放」后，除人工暂停 / 播放外的任何自动策略都不会再让该屏残留为暂停
- Fix "Always Play" intermittently failing: unify each screen's playback decision into `applyPlaybackPolicy` (handling both video and web) so same-name video sync, player reuse, and web page-load paths all restore playback per the current mode; after switching to Always Play, only manual pause/play keeps a screen paused — no automatic policy leaves it stuck paused
- 新增浏览模式「连按两次 Esc 退出」：首个 Esc 仍透传给网页（如退出网页全屏），仅当在 1 秒内再次按下 Esc 才退出浏览模式，避免单次误触退出
- Add "press Esc twice to exit" in browse mode: the first Esc still passes through to the web page (e.g. to exit web fullscreen), and only a second Esc within 1 second leaves browse mode, preventing accidental single-press exits
- 浏览模式下让主控制窗口浮于可交互的网页壁纸之上，方便随时操作；当没有任何屏幕处于浏览模式时自动恢复普通层级
- Keep the main control window above the interactive web wallpaper while in Browse Mode for easy access, and restore its normal window level once no screen is in Browse Mode
- App 现在同时在程序坞（Dock）和顶部菜单栏显示图标；移除「仅在菜单栏显示」开关，并把老用户的该偏好迁移回显示 Dock 图标
- The app now shows its icon in both the Dock and the top menu bar; remove the "Show only in menu bar" toggle and migrate existing users back to showing the Dock icon
- 修复 YouTube 等网页壁纸无法全屏的问题：为网页壁纸的 WKWebView 开启 WebKit 原生元素全屏（`isElementFullscreenEnabled`），并在退出浏览模式或移除网页壁纸时关闭遗留的全屏媒体呈现
- Fix web wallpapers (e.g. YouTube) unable to go fullscreen: enable WebKit native element fullscreen (`isElementFullscreenEnabled`) on the web-wallpaper WKWebView, and close leftover fullscreen media presentations when leaving browse mode or removing the web wallpaper
- 新增「人工暂停优先」：在控制器中手动暂停某屏后，自动播放策略（遮挡解除、系统/屏幕唤醒、屏保退出、总是播放、同名视频同步等）不再自动恢复该屏的视频或网页，直到用户手动播放或清除该屏壁纸
- Add "manual pause priority": once a screen is manually paused in the controller, automatic playback (occlusion clearing, system/display wake, screensaver exit, Always Play, same-name video sync, etc.) no longer resumes that screen's video or web wallpaper until the user presses Play or clears the wallpaper
- 人工暂停现在会一并冻结该屏的连播推进：清除待触发的图片切换计时器与视频结束观察者；手动恢复播放后按当前内容重新装载触发器，连播继续
- Manual pause now also freezes that screen's slideshow advance: the pending image-switch timer and video end observer are cleared; pressing Play reloads the triggers for the current item and the slideshow continues
- 新增「迷你控制器」悬浮小球：可在任意桌面悬浮、拖动摆放，点按展开为控制面板，支持选择显示器、播放/暂停、下一项（按播放列表顺序，连播未开启时手动循环切换）、音量与静音，并可一键打开完整控制器；最小化主窗口、菜单栏菜单或「⌥⌘M」均可唤出，屏保期间自动隐藏
- Add a floating "Mini Controller" ball: hovers over any desktop and is draggable; tap to expand into a panel with a display picker, play/pause, next (through the playlist; manual looping when slideshow is off), volume and mute, plus a one-tap shortcut to open the full controller; summon it by minimizing the main window, from the menu-bar menu, or with ⌥⌘M, and it auto-hides during the screensaver

### Version 5.0 Preview 0618 (2026-06-18)

- 修复切回「壁纸」页时折叠画廊仍实例化全部缩略图导致闪烁与 CPU 瞬时升高的问题；折叠行现在只加载前 6 项，并在磁贴重建时同步复用内存缩略图
- Fix thumbnail flicker and CPU spikes when returning to Wallpaper: collapsed gallery rows now instantiate only the first 6 items and tiles synchronously reuse in-memory thumbnails when rebuilt
- 新增侧边栏导航按钮点击日志，记录目标页面、上一个页面与是否发生切换
- Add sidebar navigation click logging with the target page, previous page, and whether the selection changed

### Version 5.0 Preview 0617 (2026-06-17)

- 修复主窗口标题栏透明、与主界面明暗不一致的问题：标题栏区域改用 within-window 的 `.titlebar` 材质，并同步窗口 `NSAppearance`
- Fix the main window title bar appearing transparent and mismatched with the UI: the title bar now uses a within-window `.titlebar` material and the window `NSAppearance` is synced
- 修复「外观 → 跟随系统」不生效的问题：监听系统明暗变化、同步窗口 `NSAppearance`，并在跟随系统时用解析后的明暗驱动 token 刷新
- Fix Appearance → Follow System not working: observe system light/dark changes, sync window `NSAppearance`, and refresh tokens from the resolved scheme when following the system
- 播放页「图片切换间隔」改为「标签 + 输入框 + 秒」同一行布局，去掉标签中的「(秒)」
- Playback: place the image-interval field inline between the label and “seconds”, removing “(seconds)” from the label
- 加强标题栏修复：在 NSWindow frame 层铺设 within-window 材质（替代 SwiftUI 安全区估算），窗口缩放时同步更新
- Strengthen title bar fix: lay within-window material on the NSWindow frame (replacing SwiftUI safe-area guessing) and refresh on resize
- 加强「跟随系统」：始终用解析后的 `resolvedColorScheme` 驱动 SwiftUI，不再传 `nil`
- Strengthen Follow System: always drive SwiftUI with the resolved `resolvedColorScheme` instead of passing `nil`
- 最低系统要求提升至 macOS 26；主界面改用原生 Liquid Glass（`.glassEffect`、 `GlassEffectContainer`、`backgroundExtensionEffect`），移除旧版 NSVisualEffectView 模拟实现
- Raise minimum macOS to 26; adopt native Liquid Glass for the main UI (`.glassEffect`, `GlassEffectContainer`, `backgroundExtensionEffect`) and remove the legacy NSVisualEffectView simulation
- 播放页「自动连播 / 播放列表」改用 `GridRow` 等宽等高并排；「图片切换间隔」输入框置于标签与「秒」之间（去掉 Stepper 以保持左右卡片尺寸一致）
- Playback: lay out Auto-advance and Playlist in equal-width/height `GridRow` columns; place the image-interval field between the label and “seconds” (Stepper removed so both cards stay the same size)
- 统一全部 Liquid Glass 为 `.regular` 变体（含整窗底层与标题栏）
- Unify all Liquid Glass to the `.regular` variant (including the window background and title bar)

### Version 5.0 Preview 0616 (2026-06-16)

- 修复启动或重新激活 App 时偶发出现两个主窗口的问题：SwiftUI 主窗口创建后会立即注册到 `AppDelegate`，手动打开路径增加 pending 防重入，并阻止 AppKit 默认 reopen 行为再额外创建 `WindowGroup` 窗口
- Fix the intermittent duplicate main window on app launch/reopen: the SwiftUI-created main window is now adopted by `AppDelegate` as soon as it appears, manual opening is protected by a pending guard, and the default AppKit reopen path no longer creates an extra `WindowGroup` window
- 修复 `Localizable.xcstrings` 末尾重复的 `"version"` 片段导致本地化文件无法解析的问题
- Fix duplicated trailing `"version"` fragments in `Localizable.xcstrings` that made the localization file fail to parse
- 清理 AppIcon 资源：移除 iOS / watchOS 图标槽位及 30 个未使用的 PNG，仅保留 macOS 所需的 7 个尺寸（16–1024px），修复 Xcode「20 unassigned children」警告
- Clean up AppIcon assets: remove iOS / watchOS icon slots and 30 unused PNGs, keeping only the 7 macOS sizes (16–1024px), fixing the Xcode "20 unassigned children" warning

### Version 5.0 Preview 0615 (2026-06-15)

- 「通用」页把「外观」从分段控件改为可点开的下拉菜单，与下方「壁纸库排序」「语言」一致；三者改用统一的自绘下拉组件 `CenteredMenuPicker`：框内文字居中（原生 Picker(.menu) 只能左对齐）、统一宽度（200pt，容纳最长的本地化选项）、右对齐，菜单项仍用内联 Picker 保留「选中打勾」语义
- General: change "Appearance" from a segmented control to a pop-up menu, matching the "Library sort order" and "Language" rows below it; all three now use one custom dropdown component (`CenteredMenuPicker`) with the selected text centered in the box (the native Picker(.menu) only left-aligns it), a shared width (200pt, sized for the longest localized option) and right alignment, while the menu items still use an inline Picker to keep the native "checkmark on selected" behavior
- 修复上一条改动经审查发现的回归：(1) 灵敏度默认值此前只改了 `AppState` 与「恢复默认」两处，遗漏了 `AppDelegate.applicationDidFinishLaunching` 里的 `register(defaults:)`（仍为 40），导致全新安装时新默认 50% 不生效——现统一为 50%（同时把旧偏好窗口 `PreferencesView` 里的 40 残留也对齐为 50）。(2) 修复「屏保 / 视频缓存」并排为半宽卡片后，在最小窗口宽度（620）下多语言文本被截断的问题：屏保卡改用短标题 `ScreenSaverTitle`（「屏幕保护」），卡片标题与拨动开关标题改为缩放而非截断（`minimumScaleFactor`），设置行长标题改为换行而非截断
- Fix regressions found by review of the previous entry: (1) the sensitivity default was changed only in `AppState` and "Restore Defaults" but the `register(defaults:)` call in `AppDelegate.applicationDidFinishLaunching` was missed (still 40), so the new 50% default never took effect on fresh installs — all three sources are now 50% (the stale 40 literals in the legacy `PreferencesView` were reconciled to 50 too). (2) Fix multi-locale text truncation at the minimum window width (620) after the Screen Saver / video-cache cards became half-width side-by-side: the screensaver card uses a short title (`ScreenSaverTitle`, "Screen Saver"), card titles and toggle labels now scale down instead of truncating (`minimumScaleFactor`), and long setting-row titles wrap instead of truncating
- 优化「自动暂停灵敏度」滑块与「通用」页布局：把灵敏度默认值由 40% 改为 50%；将原生 Slider 换成自绘的磁吸滑块（`SnappingSlider`），在 0% / 25% / 50% / 75% / 100% 设置磁吸档位，拖动到档位附近会自动吸附，并修复原生 Slider 因拇指内缩量未知导致「值为 50% 时拇指与 50% 标签对不齐」的问题——新滑块自绘轨道 / 拇指 / 刻度 / 标签，档位标签与拇指中心严格对齐。「通用」页把「全局静音」与「登录时启动」并排为一排两个；把「将壁纸设为屏保」与「视频缓存上限」并排为左右两张卡片（屏保开关移至卡片头部、缓存卡只保留右对齐输入框，避免半宽并排时标题重复）
- Refine the "Idle pause sensitivity" slider and the General page layout: change the sensitivity default from 40% to 50%; replace the native Slider with a custom magnetic-snap slider (`SnappingSlider`) that traps at 0% / 25% / 50% / 75% / 100% — dragging near a tick snaps to it — and fix the native Slider's "thumb doesn't line up with the 50% label at value 50%" caused by its undisclosed knob inset (the new slider draws its own track/thumb/ticks/labels so the tick labels align exactly with the thumb center). On General, "Global Mute" and "Launch at Login" are placed side by side (two per row), and "Set Wallpaper as Screen Saver" and "Max video cache" become two side-by-side cards (the screensaver toggle moved into the card header, and the cache card keeps only a right-aligned field to avoid repeating the title at half width)
- 将外观系统重构为统一的 liquid glass 设计：把当天早先的「经典 / 玻璃深色」两套主题预设合并为同一套半透明玻璃界面，仅由「外观」开关（跟随系统 / 浅色 / 深色）驱动明暗，在「通用」设置里以分段控件实时切换、无需重启（旧的 `selectedTheme` 值自动迁移：classic→跟随系统、glassDark→深色）。主窗口改为整窗半透明 + 透明标题栏，底层用 behind-window 的 `NSVisualEffectView`（`WindowBlur`）模糊透出桌面 / 壁纸，卡片叠 within-window 磨砂材质形成层次；颜色仍以系统语义色为主、随 `.preferredColorScheme` 自动适配，外观切换对全部页面（壁纸 / 播放 / 历史 / 通用）生效（真正的系统级 Liquid Glass API 需 macOS 26，此处用材质模拟同等观感）
- Rework the appearance system into one unified liquid-glass design: the two earlier theme presets ("Classic" / "Glass Dark") shipped the same day are merged into a single translucent-glass UI driven only by an Appearance switch (System / Light / Dark), toggled live via a segmented control in General settings with no restart (the legacy `selectedTheme` value is migrated automatically: classic→System, glassDark→Dark). The main window becomes fully translucent with a transparent title bar, backed by a behind-window `NSVisualEffectView` (`WindowBlur`) that blurs the desktop/wallpaper through, with within-window frosted materials layered on the cards; colors remain system-semantic and adapt via `.preferredColorScheme`, and the appearance applies to every page (Wallpaper / Playback / History / General). (The real system-level Liquid Glass API requires macOS 26; this simulates the same look with materials.)
- 重新设计「播放」与「通用」页面：左对齐大标题 + 副标题 + 右上角动作区（`PageHeader`）。播放页保留全部 5 个播放模式（新的分段式 `PlaybackModeSelector`）、带百分比读数的遮挡阈值滑块，并把「自动连播」与「播放列表」拆为左右两张玻璃卡片，新增「恢复默认设置」一键重置播放与连播相关项（实时生效）。`CardSection` 重做为「图标徽章 + 左对齐标题 + 可选配件槽」的玻璃卡片，使全 App 卡片观感统一；通用页的开关改用拨动开关样式
- Redesign the Playback and General pages: a left-aligned large title + subtitle + top-right actions (`PageHeader`). Playback keeps all 5 playback modes (the new segmented `PlaybackModeSelector`), a threshold slider with a percentage readout, and splits "Auto-advance" and "Playlist" into two side-by-side glass cards, plus a "Restore Defaults" action that resets the playback/slideshow preferences live. `CardSection` is rebuilt as a glass card with an "icon badge + left-aligned title + optional accessory slot" so all cards across the app look consistent; General's toggles now use the switch style
- 新增可切换的应用主题系统：把颜色、材质、强调色、内容类型色、圆角、边框/选中色抽象为一组「设计 token」（`ThemeTokens`），界面组件通过 SwiftUI 环境 `@Environment(\.theme)` 读取，与具体配色彻底解耦。内置两套主题——「经典」（当前外观，跟随系统明暗）与「玻璃深色」（半透明玻璃卡片 + 发光蓝 + 更圆的卡片，强制深色），在「通用」设置里下拉选择即可**实时切换、无需重启**。架构上复用 `LanguageManager` / `AppState` 的单例 + `@Published` + UserDefaults 持久化模式（`ThemeManager`），新增主题只需在 `AppTheme` 注册表中加一个 case 与对应 token 预设。多数语义色（`.primary`/`.secondary`/系统背景色/材质）仍交由 `.preferredColorScheme` 自动适配明暗，token 只承载非自适应的差异部分
- Add a switchable app theme system: colors, materials, accent, content-type colors, corner radii and border/selection colors are abstracted into a set of design tokens (`ThemeTokens`) that UI components read via the SwiftUI environment (`@Environment(\.theme)`), fully decoupling the views from any specific palette. Two built-in themes ship — "Classic" (the current look, follows the system light/dark) and "Glass Dark" (translucent glass cards + a glowing blue accent + rounder corners, forced dark) — selectable from a dropdown in General settings and **applied live, no restart required**. It reuses the singleton + `@Published` + UserDefaults pattern of `LanguageManager` / `AppState` (`ThemeManager`); adding a new theme is just one more case in the `AppTheme` registry plus its token preset. Most semantic colors (`.primary`/`.secondary`/system backgrounds/materials) still adapt to light/dark automatically via `.preferredColorScheme`, so tokens only carry the non-adaptive deltas
- 缩略图增加磁盘持久化缓存：内存 `NSCache` 会被系统驱逐、重启即清，导致切回「墙纸」页仍可能全量重解。现在缩略图生成后以 PNG 落盘到沙盒 `Caches/Thumbnails`（文件名为缓存键的 SHA256），命中顺序为内存 → 磁盘 → 解码生成，扛住内存驱逐并跨重启复用；磁盘缓存设 128MB 上限，超限时按修改时间从旧到新清理，写入在后台串行队列以免阻塞主线程
- Add a persistent on-disk thumbnail cache: the in-memory `NSCache` gets evicted under pressure and is cleared on relaunch, so returning to the Wallpaper page could still re-decode everything. Thumbnails are now written as PNG to the sandbox `Caches/Thumbnails` (filename = SHA256 of the cache key); lookup order is memory → disk → decode, surviving eviction and reuse across launches. The disk cache is capped at 128MB and pruned oldest-first when exceeded, with writes on a background serial queue to avoid blocking the main thread
- 缩略图增加负缓存与可访问性预检：画廊磁贴此前直接调缩略图生成，对无权限/已移动的文件每次切页都重复触发 AVFoundation/ImageIO 并刷出权限错误日志。现在缓存未命中时先做 `MediaAccess.isAccessible` 预检，不可读则记入负缓存直接跳过（解码失败同样记入），避免反复昂贵调用与日志刷屏；负缓存在 `WallpaperContentDidChange`（重新授权后必触发）时清空，使恢复可读的文件能重新生成
- Add a negative cache and accessibility pre-check for thumbnails: gallery tiles previously called thumbnail generation directly, so inaccessible/moved files re-triggered AVFoundation/ImageIO on every page switch and spammed permission errors in the log. On a cache miss it now runs a `MediaAccess.isAccessible` pre-check and, if unreadable, records the key in a negative cache and skips (decode failures are recorded too), avoiding repeated expensive calls and log spam; the negative cache is cleared on `WallpaperContentDidChange` (always fired after re-authorization) so files that become readable again get regenerated
- 优化缩略图缓存：此前历史行、墙纸画廊磁贴、墙纸大预览各自按不同尺寸（128×96 / 264×168 / 480×300）请求缩略图，缓存键含尺寸维度，导致同一文件被解码并缓存最多 3 次，切换侧边栏页面（如「设置/播放」→「墙纸」）时缩略图全量重新生成、耗资源耗时。现统一为单一 `canonicalSize`（480×300，各界面最大需求）解码一次、各界面显示时用 `.resizable()` 缩放，缓存键去掉尺寸维度，同一文件全程只解码一张并复用；NSImage 逻辑尺寸改用 CGImage 实际像素尺寸以保留真实宽高比、避免拉伸变形
- Optimize thumbnail caching: previously the history row, gallery tile and large preview each requested thumbnails at different sizes (128×96 / 264×168 / 480×300) and the cache key included the size, so the same file was decoded and cached up to 3 times and switching sidebar pages (e.g. Settings/Playback → Wallpaper) regenerated all thumbnails — costly and slow. Unified to a single `canonicalSize` (480×300, the largest need) decoded once and scaled per view via `.resizable()`, with the size dimension dropped from the cache key so each file is decoded once and reused everywhere; the NSImage logical size now uses the CGImage's actual pixel dimensions to preserve the true aspect ratio and avoid stretching
- 自动清理网页壁纸遗留的 WebKit 缓存：此前网页壁纸的 WKWebView 使用默认持久化数据存储，HTTP 网络缓存会无限堆积在 `~/Library/Containers/<bundle>/Data/Library/Caches/WebKit/NetworkCache`（实测已达约 98MB）且从不清理。现新增 `clearWebCache()`，在 App 启动时（清理历史/上次会话遗留）以及最后一个网页壁纸被移除时自动清掉网络/磁盘/离线缓存，保留 cookies 与 localStorage 使浏览模式登录态可跨启动保留，把缓存增长限制在网页壁纸活跃期间
- Auto-clear leftover WebKit cache from web wallpapers: web-wallpaper WKWebViews previously used the default persistent data store, so the HTTP network cache grew without bound in `~/Library/Containers/<bundle>/Data/Library/Caches/WebKit/NetworkCache` (~98MB observed) and was never cleared. Added `clearWebCache()`, invoked on app launch (purging legacy/previous-session leftovers) and when the last web wallpaper is removed, clearing network/disk/offline caches while preserving cookies and localStorage so browse-mode logins persist across launches — bounding cache growth to the period a web wallpaper is active

### Version 5.0 Preview 0614 (2026-06-14)

- 历史记录改为按屏幕区分：每块屏幕各自保留自己的使用历史，切换「历史记录」界面的显示器选择器即切换对应历史列表；「清除历史」只清当前所选屏幕。升级时把旧历史（无屏幕归属）一次性归入当前主显示器，使按屏切换可见生效
- Make history per-screen: each display keeps its own usage history, switching the display selector in the History view now switches the corresponding list, and "Clear History" clears only the selected screen. On upgrade, legacy history (no screen attribution) is migrated once to the current main display so per-screen switching takes visible effect
- 修复「墙纸」大预览的重复加载/闪烁：切换侧边栏页面（墙纸/历史/通用）来回时预览会重建并重新解码缩略图；现在视图重建时同步复用内存缓存中的缩略图（首帧即显示），且遮挡、空闲暂停、静音等高频刷新只要内容未变就不再清空重解码
- Fix the Wallpaper large preview reloading/flickering: switching sidebar pages (Wallpaper/History/General) and back rebuilt the preview and re-decoded the thumbnail; the preview now synchronously reuses the in-memory cached thumbnail on view recreation (shown on the first frame), and frequent refreshes (occlusion, idle pause, mute) no longer clear and re-decode while the content is unchanged
- 修复「墙纸」画廊视频/图片缩略图变空白（只显示占位图标）的问题：缩略图取数书签解析此前仅尝试安全作用域、失败即退回不可读的原始 URL，现改为与可访问性判定一致的双分支解析（安全作用域 + 非安全作用域回退），并在失败路径补充诊断日志
- Fix Wallpaper gallery video/image thumbnails rendering blank (placeholder only): the thumbnail bookmark resolution previously tried security-scope only and fell back to an unreadable raw URL on failure; it now uses the same dual-branch resolution as the accessibility check (security-scoped + non-scoped fallback), with diagnostic logging on the failure paths
- 将「墙纸」控件中的「播放」「暂停」两个按钮合并为单一的播放/暂停切换按钮（播放中显示暂停、暂停中显示播放）
- Merge the separate "Play" and "Pause" buttons in the Wallpaper controls into a single play/pause toggle (shows pause while playing, play while paused)
- 修复「墙纸」画廊与「历史记录」混用同一数据源的问题：画廊仅显示壁纸库快捷入口（inLibrary），历史仅显示真正使用过的壁纸（played）；使用后库中条目仍保留
- Fix Wallpaper gallery and History sharing the same data source: the gallery now shows only library shortcuts (inLibrary), History shows only wallpapers actually used (played); library items remain after use
- 壁纸库按 URL 去重，并在「通用」设置中新增排序选项：名称 A–Z / Z–A、最近添加、最近使用
- Deduplicate library items by URL and add sort options in General settings: name A–Z / Z–A, recently added, recently used
- 进一步优化墙纸分区 UI，将控件整合至独立的圆角区域，以完美匹配 macOS 系统偏好设置
- Refine Wallpaper UI by grouping controls into a standalone rounded box to perfectly match macOS System Settings
- 将“添加文件”和“输入网址”磁贴重新设计并内嵌到各个分类的首位
- Redesign "Choose File" and "Input Web URL" tiles and embed them at the beginning of each category grid
- 优化屏保时钟标签的尺寸计算：改为用离屏 host 仅在日期变化时测量并缓存复用，不再每秒在已加入窗口的 NSHostingView 上读取 fittingSize，规避潜在的 AppKit 布局递归告警（_NSDetectedLayoutRecursion）
- Optimize screensaver clock label sizing: measure on an off-window host only when the date changes and reuse the cached size, instead of reading fittingSize on the on-window NSHostingView every second — avoids a potential AppKit layout-recursion warning (_NSDetectedLayoutRecursion)
- 增强内存视频管线健壮性：AVDataAsset 写临时文件失败时记录并向上抛出（不再静默吞错），showVideo 增加空数据防御，并观察 AVPlayerItem 播放状态以在失败时记录错误
- Harden the in-memory video pipeline: AVDataAsset now logs and propagates temp-file write failures (no longer silently swallowed), showVideo guards against empty data, and AVPlayerItem playback status is observed to log errors on failure
- 新增网页壁纸 WKWebView 数量的调试日志，便于核对各屏网页视图与 WebKit 辅助进程的对应关系
- Add a debug log of the active WKWebView count for web wallpapers, to help correlate per-screen web views with WebKit helper processes

#### 自动连播、文件夹、网页预览与重新授权 Slideshow, Folders, Web Preview & Re-authorization

- 新增「自动连播」：在「播放」分区维护一个播放列表（可加入单个文件或整个文件夹），支持顺序/随机、循环开关、图片切换间隔；视频播完自动切下一项、图片按间隔切换，**每块屏幕各自独立**遍历列表
- Add "Slideshow": a playlist in the Playback section (single files or whole folders) with sequential/random order, a loop toggle and an image interval; videos advance when finished, images switch on the interval, and **each screen advances independently**
- 网页壁纸大预览改为用实时 WKWebView 渲染：按屏幕宽高比离屏渲染整页再整体缩放铺进预览框（桌面级窗口的 takeSnapshot 常返回空白，故弃用截图方案），并在画廊/历史中显示正确网址（host），不再因 lastPathComponent 为「/」而显示不出网址
- Render the web wallpaper large preview with a live WKWebView (off-screen full-page render at the screen aspect ratio, scaled to fit), replacing the snapshot approach that often returned blank for desktop-level windows; the correct URL (host) is shown in the gallery/history instead of failing because lastPathComponent is "/"
- 「添加」区将「选择文件」与「选择文件夹」合并为单一入口「选择文件或文件夹…」：同一面板中选中文件即作为壁纸应用，选中文件夹则把其中所有图片/视频批量加入壁纸库（自动保存 per-URL 书签）
- Merge "Choose File" and "Choose Folder" into a single "Choose File or Folder…" entry: in one panel, picking a file applies it as the wallpaper, while picking a folder bulk-imports all its images/videos into the wallpaper library (saving per-URL bookmarks)
- 区分「壁纸库」与「历史记录」：批量添加（如文件夹）的条目只出现在「壁纸」画廊供挑选，不再立刻进入「历史记录」；只有真正被设为壁纸的内容才计入历史。历史与库分别限量（各 100 / 1000 条），避免一次性添加大文件夹把真实历史挤出上限；「清除历史」只清历史、保留库；画廊右键菜单对库存项显示「从壁纸库移除」而非「从历史移除」
- Separate the "wallpaper library" from "History": bulk-added items (e.g. folders) now appear only in the Wallpaper gallery for picking and no longer land in History immediately — only items actually set as wallpaper count as history. History and library are capped independently (100 / 1000) so adding a large folder won't evict real history, "Clear History" clears history only, keeping the library, and the gallery context menu shows "Remove from Library" (not "Remove from history") for library items
- 当视频/图片因被移动、删除或权限丢失而无法显示时，仅在历史记录界面叠加灰色警告标志并显示「请重新授权」；墙纸界面不再叠加该提示，仅回退到占位图标
- When a video/image can't be displayed (moved, deleted, or access lost), show a gray warning icon with "Re-authorize" only in the History view; the Wallpaper view no longer overlays this hint and simply falls back to a placeholder icon
- 应用历史/画廊条目前若文件不可访问，先弹窗请求重新授权，**授权成功后再切换壁纸**；用户取消则保留当前壁纸
- Before applying a history/gallery item, if the file is inaccessible, prompt re-authorization first and **switch the wallpaper only after access is granted**; keep the current wallpaper if cancelled
- 去掉「墙纸」主界面的「屏幕保护程序…」按钮（屏保仍可在偏好设置与菜单栏中启动）
- Remove the "Screen Saver…" button from the Wallpaper main view (the screensaver is still available from Preferences and the menu bar)
- 新增相关多语言文案（中/英/法/西/繁体中文）
- Add localized strings for the new features (zh-Hans/en/fr/es/zh-Hant)

#### 对抗式评审修复 Adversarial Review Fixes

- 修复屏幕断开后连播状态（计时器/播放结束观察者）残留泄漏：`syncScreens` 增加孤儿状态清理
- Fix leaked slideshow state (timer / end observer) for disconnected screens: clean up orphaned states in syncScreens
- 修复连播视频结束观察者被重复设置时旧 token 丢失导致的泄漏与重复切项：重设前先移除旧观察者
- Fix slideshow leaking and double-advancing when the video end observer is set twice: remove the old observer before re-registering
- 文件夹批量导入/加入播放列表时显式持有文件夹安全作用域再枚举，避免受限位置枚举为空；空文件夹不再入列
- Hold the folder's security scope before enumerating during bulk import / playlist add, so restricted locations don't enumerate empty; empty folders are no longer added
- 单项播放列表在「循环」开关切换后可重新开始：`slideshowLoop` 变更联动重启连播
- A single-item playlist can restart after toggling "Loop": the loop setting now re-applies the slideshow
- 视频文件被移动/删除（而非仅权限不足）时也会触发重新授权，与图片一致
- A moved/deleted video file (not just permission loss) now triggers re-authorization, consistent with images
- 重新授权面板按原内容类型过滤（图片只选图片、视频只选视频），避免重选成错误类型
- The re-authorization panel is filtered by the original content type, preventing re-selecting the wrong type
- 修复 per-URL 书签非安全作用域回退分支未释放旧访问导致的状态不一致
- Fix the per-URL bookmark non-scoped fallback not releasing prior access, keeping active-access state consistent

### Version 5.0 Preview 0613 (2026-06-13)

#### 壁纸界面重做为 Apple「墙纸」风格 Redesign Wallpaper UI to Match Apple Wallpaper

- 将「墙纸」分区重做为 macOS「系统设置 > 墙纸」面板样式：顶部为当前壁纸大预览 + 控件检查器（填充模式、播放/暂停/清除、音量与静音、网页浏览），下方为按内容类型分类的缩略图画廊
- Redesign the Wallpaper section to mirror the macOS System Settings > Wallpaper pane: a large current-wallpaper preview with an inspector (display mode, play/pause/clear, volume & mute, web browse) above a categorized thumbnail gallery
- 画廊提供「选择文件…」「输入网址…」添加磁贴，并从历史记录按类型派生「视频 / 图片 / 网页」三行，支持「显示全部」展开为网格
- The gallery offers "Choose File…" and "Input Web URL" add tiles, plus "Videos / Images / Web" rows derived from history by content type, with "Show All" expanding into a grid
- 沿用双击应用壁纸 + 1 秒冷却防抖的既有约定，当前壁纸显示强调色选中描边
- Keep the existing double-click-to-apply convention with a 1-second cooldown; the active wallpaper shows an accent-colored selection ring
- 保留应用侧边栏导航（壁纸 / 播放 / 历史 / 通用），仅重做「墙纸」分区
- Preserve the app's sidebar navigation (Wallpaper / Playback / History / General); only the Wallpaper section is restyled
- 多显示器时在预览上方提供显示器选择器，沿用 dv_displayUUID 与断开自动重选逻辑
- For multi-display setups, a display selector sits above the preview, reusing dv_displayUUID and reselect-on-disconnect logic
- 为 ThumbnailGenerator 增加内存缓存，避免画廊滚动时反复解码视频帧
- Add an in-memory cache to ThumbnailGenerator to avoid re-decoding video frames while scrolling the gallery
- 适当增大主窗口最小尺寸以容纳预览与画廊
- Increase the main window's minimum size to fit the preview and gallery
- 新增相关多语言文案（中/英/法/西/繁体中文）
- Add localized strings for the new UI (zh-Hans/en/fr/es/zh-Hant)

#### 重构评审修复 Redesign Review Fixes

- 修复从画廊「选择文件…」新建视频时未沿用每屏本地静音与当前音量（双层静音回归），及网址应用丢失每屏网页音量
- Fix "Choose File…" not honoring per-screen local mute / current volume when starting a new video, and web-URL apply losing per-screen web volume
- 修复视频缩略图按 4 倍分辨率解码（调用方与生成器重复放大）；为缩略图缓存增加按字节的内存上限并修复同路径文件替换后返回旧图的问题
- Fix video thumbnails decoding at 4× resolution (caller + generator double-scaling); add a byte-based memory cap to the thumbnail cache and invalidate stale entries when a file at the same path is replaced
- 修复切换屏幕/壁纸时预览短暂残留上一张缩略图；修复多屏选择器在保存的屏幕断开后无选中项
- Fix the preview briefly showing the previous thumbnail when switching screen/wallpaper; fix the multi-display picker having no selection when the saved display is disconnected
- 修复分类展开后条目减少仍无法收起；修复音量滑块在内容刷新后触发冗余写入；修复网址输入弹窗重开时残留旧错误
- Fix an expanded category not collapsing after entries drop below the limit; avoid a redundant volume write on content refresh; clear stale error text when reopening the web-URL popover

### Version 4.2 Preview 0312 (2026-03-12)

#### 修复历史记录无法打开旧视频 Fix History Unable to Open Old Videos

- 启用 App Sandbox，使 security-scoped bookmark 能正常创建和解析，修复权限错误 (Code 257)
- Enable App Sandbox so security-scoped bookmarks work correctly, fixing permission errors (Code 257)
- 修复 per-URL 书签解析仅尝试 security-scoped 模式的问题，增加 non-scoped 回退兼容旧书签
- Fix per-URL bookmark resolution only attempting security-scoped mode; add non-scoped fallback for legacy bookmarks
- 视频和图片加载因权限不足失败时，自动弹出 NSOpenPanel 让用户重新授权
- When video or image loading fails due to insufficient permissions, automatically show NSOpenPanel for user re-authorization
- 添加重新授权提示的多语言翻译（中/英/法/西/繁体中文）
- Add localized strings for re-authorization prompt (zh-Hans/en/fr/es/zh-Hant)

### Version 4.2 Preview 0307 (2026-03-07)

#### 运行时日志改善 Runtime Logging Improvements

- 为所有 `evaluateJavaScript` 调用添加错误处理，JS 执行失败时输出 `errorLog` 日志
- Add error handling to all `evaluateJavaScript` calls, logging failures via `errorLog`
- 为私有 API `allowFileAccessFromFileURLs` 添加注释说明
- Add comment noting `allowFileAccessFromFileURLs` as a private API

#### 网页壁纸 Web Wallpaper

- 新增网页壁纸功能：支持通过 URL 加载任意网页作为桌面壁纸，可播放 YouTube、Bilibili 等平台视频
- Add web wallpaper support: load any web page as desktop wallpaper via URL, enabling playback of YouTube, Bilibili and other platform videos
- 使用 WKWebView 渲染网页，支持自动播放媒体内容
- Use WKWebView to render web pages with automatic media playback support
- 网页壁纸支持持久化：退出并重启应用后自动恢复网页壁纸
- Web wallpaper persistence: automatically restore web wallpapers after app restart
- 历史记录支持网页条目，使用紫色标签和地球图标区分
- History supports web entries with purple badge and globe icon
- 遮挡暂停支持网页中的视频和音频元素
- Occlusion-based pause/resume works with video and audio elements in web pages
- 网页壁纸现在显示完整的音量、静音、缩放控件，与本地视频一致
- Web wallpaper now shows full volume, mute, and stretch controls, consistent with local video
- 网页壁纸音量和缩放设置支持持久化，重启后自动恢复
- Web wallpaper volume and stretch settings are persisted and restored after restart

#### 浏览模式 Browse Mode

- 新增浏览模式：可直接与网页壁纸交互（点击链接、滚动、输入等）
- Add browse mode: interact directly with web wallpaper (click links, scroll, type, etc.)
- 按 ESC 键或点击控制面板按钮退出浏览模式
- Press ESC or click the control panel button to exit browse mode
- 修复浏览模式无法交互的问题：进入浏览模式时窗口提升至 normal 层级以接收鼠标/键盘事件，退出时恢复桌面层级
- Fix browse mode interaction: elevate window to normal level for mouse/keyboard input on enter, restore desktop level on exit
- 进入浏览模式时窗口置于其他窗口之下，不再遮挡已打开的应用
- Browse mode window now stays behind other windows, no longer covering open apps
- 进入浏览模式时显示 "已进入浏览模式" 提示，3 秒后自动消失
- Show "Entering Browse Mode" toast for 3 seconds on activation

#### 修复 Bug Fixes

- 移除网页壁纸的拉伸功能（本地视频/图片拉伸不受影响）
- Remove stretch feature for web wallpaper (local video/image stretch is unaffected)
- 修复控制面板滑块输入框透明的问题
- Fix transparent slider input field in control panel
- 修复部分网站提示浏览器版本过低的问题（设置现代 Chrome User-Agent）
- Fix websites reporting outdated browser (set modern Chrome User-Agent)
- 修复网页壁纸滚动条透明的问题，添加可见的滚动条轨道背景
- Fix transparent scrollbar in web wallpaper by adding visible scrollbar track
- 修复切换网页/视频壁纸时音量设置未正确应用的问题
- Fix volume settings not applied when switching between web and video wallpaper

### Version 4.1 (2026-03-02)

#### 屏保 Screensaver

- 屏保时钟改为 Liquid Glass 风格：文字本身即毛玻璃，可透视背后视频内容，贴近 macOS Tahoe 锁屏设计
- Screensaver clock now uses Liquid Glass style with frosted-glass text showing video behind, matching macOS Tahoe lock screen
- 无视频时屏保显示黑屏+时钟，不再依赖媒体内容作为启动前置条件
- Screensaver now works without video: shows black background with white clock on screens without wallpaper
- 提升时钟可读性：增强文字不透明度和阴影层，确保在亮色视频背景下清晰可见
- Improve clock readability: increase text opacity and strengthen shadows for visibility on bright backgrounds
- 改进日期格式为区域感知模板，自动适配不同语言
- Use locale-aware date format template for proper internationalization

#### 壁纸历史记录 Wallpaper History

- 新增壁纸历史记录功能，自动记录每次壁纸选择并支持按屏幕查看
- Add wallpaper history feature with per-screen viewing and automatic logging
- 新增历史记录界面，支持缩略图预览、双击快速应用壁纸
- Add history UI with thumbnail previews and double-click to reapply wallpaper
- 新增视频和图片缩略图自动生成器
- Add automatic thumbnail generator for videos and images

#### 书签与权限 Bookmarks & Permissions

- 全面修复沙盒环境下安全作用域书签的创建、解析和访问，修复视频/图片恢复时的权限错误 (Code 257)
- Comprehensive fix for security-scoped bookmark creation, resolution, and access under sandbox, fixing permission errors (Code 257)
- 新增 ensureFileAccess 机制与 per-URL 书签存储，历史视频不再因屏幕书签被覆盖而丢失权限
- Add ensureFileAccess mechanism and per-URL bookmark storage so history videos retain sandbox access
- 检测到过期书签时自动刷新，防止书签逐渐失效
- Automatically refresh stale bookmarks to prevent gradual degradation

#### 播放模式 Playback Modes

- 修复省电/省电+模式的遮挡检测，修复两种省电模式完全无效的问题
- Fix powerSave/powerSavePlus occlusion detection — both modes were previously non-functional
- 自动模式新增低电量模式检测：正常电量→省电模式，低电量→省电+模式
- Add Low Power Mode detection to automatic mode: normal power → PowerSave, low power → PowerSave+

#### 性能与稳定性 Performance & Stability

- 降低 CPU 占用：移除恢复播放时多余的精确帧 seek，仅在播放状态真正变化时发送通知
- Reduce CPU usage: remove unnecessary precise-frame seek on resume, only post notifications when pause state changes
- 修复切换视频后仍播放旧视频、启动时主窗口打开两次、日志并发写入丢失等问题
- Fix video not switching after selection, main window opening twice at launch, and concurrent log write losses
- 消除 VKCImageAnalyzerRequest 报错（macOS 14+）
- Fix VKCImageAnalyzerRequest errors on macOS 14+

#### 窗口管理与代码质量 Window Management & Code Quality

- 实现窗口重新分配逻辑，修复唤醒/屏幕变更后窗口停留在错误显示器的问题
- Implement window reassignment so windows return to correct displays after wake/screen changes
- 清除壁纸时同时移除回退数据，防止壁纸意外恢复
- Purge fallback data when clearing wallpaper to prevent unintended restoration
- 重构 AppDelegate 中的重复代码，提取可复用工具方法
- Refactor duplicated code in AppDelegate into reusable utilities
- 构建时自动将 Build Number 更新为当前日期
- Automatically update build number to current date on every build

### Version 4.0 hot-fix 2 (2025-10-03)

- 修复显示器唤醒后未重新评估遮挡状态导致视频在被遮挡时仍继续播放的问题
- Ensure playback modes re-evaluate occlusion after a display wakes so covered videos stay paused

### Version 4.0 hot-fix 1 (2025-09-17)

- 修复播放设置中切换全局静音会造成死循环的问题
- 恢复原有的屏保窗口与轮询逻辑，继续在检测到全屏窗口时暂停轮询
- 保留屏保日期标签，改为在创建时立即填充文本避免首秒空白
- 当没有视频播放时，禁用菜单栏的“启动屏幕保护程序”按钮并阻止快捷键误触发
- 提升屏保日期/时间标签的显示层级并增加半透明背景，保证在播放视频时清晰可见
- Fix the infinite loop triggered by toggling global mute from the playback settings card
- Restore the original screensaver window flow and periodic checks, still pausing when a full-screen app is detected
- Keep the screensaver date label but populate its text immediately so it appears as soon as the overlay shows
- Raise the screensaver date/time overlays above the player and add translucent backgrounds so they remain legible over video playback

### Version 4.0 (2025-09-16)

- 修改了UI设计，现在的UI设计更加好看
- 修复了因为UI修改带来的bug
- 添加了 macOS 26 Tahoe 支持
- 更多修改请见 Preview 版本
- Much Better UI
- Fix bug because of the new UI.
- Added support for macOS 26 Tahoe
- For more changes, please look at the Preview versions in the changelog.

### Version 4.0 Preview 0915 (2025-09-15)

- 统一窗口管理入口，确保每块屏幕仅创建一次壁纸窗口与菜单栏覆盖层
- Centralize window orchestration so each display keeps a single wallpaper and menu bar overlay window
- 提升菜单栏镜像面板层级并改为事件驱动刷新，移除 500 ms 轮询
- Raise the mirrored menu bar panel above the status bar and refresh it through space/screen/app events, removing the 500 ms polling timer
- 清理未使用代码并为后续保留项添加 periphery 标记
- Remove unused sources and annotate reserved declarations with periphery directives
- 修复应用启动时会弹出两个主窗口的问题，统一复用 SwiftUI 创建的主控制窗口
- Fix the duplicate main window shown at launch by reusing the SwiftUI-hosted controller window
- 移除菜单栏覆盖层实现与相关窗口调度逻辑，简化多屏幕管理
- Remove the menu bar overlay implementation and related window orchestration logic to simplify multi-display management
- 删除状态栏视频设置与界面组件，同时保留视频拉伸覆盖菜单栏的能力
- Delete the status bar video setting and UI components while keeping the video stretch-to-menu-bar capability intact

### Version 4.0 Preview 0914 (2025-09-14)

- 使用 `@MainActor` 注解 `SharedWallpaperWindowManager`，修复 `tearDownWindow` 并发编译错误
- Annotate `SharedWallpaperWindowManager` with `@MainActor` to fix `tearDownWindow` concurrency build errors
- 清理重复的覆盖层移除逻辑，防止窗口状态不一致
- Remove duplicate overlay cleanup to avoid inconsistent window state

### Version 4.0 Preview 0913 (2025-09-13)

- 在菜单栏显示视频并支持 Split 形状
- 强化 WallpaperWindow 生命周期管理，防止 Zombie 崩溃
- Show wallpaper video in menu bar with split shape overlay
- Stabilize WallpaperWindow lifetime to avoid zombie crashes

### Version 4.0 Preview 0912 (2025-09-12)

- 修复添加或移除视频时出现的死循环崩溃
- Fix crash caused by infinite loop when adding or removing videos
- 更新贡献指南以适配新的目录结构
- Update contribution guide to match new folder layout
- 移除跨屏视频自动同步，改为手动同步
- Remove automatic cross-screen video sync; synchronization is now manual
- 使用内存缓存视频数据以减少磁盘读取
- Use in-memory video data caching to reduce disk reads
- 修复内存播放视频缺少扩展名导致黑屏的问题
- Fix black screen when temporary video files missed extensions
- 修复恢复播放从头开始的问题
- Fix video restarting instead of resuming playback
- 修复恢复播放时的黑屏闪烁
- Fix black screen flash when resuming playback
- 修复移除视频时的内存错误崩溃
- Fix memory error crash when removing videos
- 修复更换视频时的内存峰值问题，适配多屏场景
- Fix memory spike when switching videos across multiple screens

### Version 4.0 Preview 0911 (2025-09-11)

- 改用内存映射加载视频以降低磁盘读写
- 移除临时文件写入与内存视频缓存
- Use memory-mapped video loading to reduce disk I/O
- Remove temporary file writes and in-memory video cache

### Version 4.0 Preview 0910 (2025-09-10)

- 新增在状态栏显示视频的开关
- 全屏时状态栏背景仅显示壁纸视频上缘且不遮挡菜单文字
- 修复无法清除视频的问题
- 修复状态栏不显示视频的问题
- 修复“拉伸以填充”设置无效的问题
- 将“在状态栏显示视频”选项移动至通用设置
- 在状态栏中按正确比例显示视频背景
- Added toggle to show video in status bar
- Status bar background crops to the top edge of the wallpaper video and stays behind menu text in full screen
- Fix issue where clearing video failed
- Fix issue where video did not appear in status bar
- Fix stretch-to-fill setting not applying
- Move “Show video in status bar” option to General settings
- Keep status bar video at correct aspect ratio

### Version 4.0 Preview 0909 (2025-09-09)

- 移除 GitHub 更新检查以避免沙盒环境下的网络错误
- 避免对壁纸窗口调用 makeKeyWindow 以消除系统警告
- 使用 OSLog 将调试输出标记为 Debug 级别
- 当仅连接外接显示器时自动恢复上次壁纸，避免黑屏
- Remove GitHub update check to prevent sandbox network errors
- Avoid calling makeKeyWindow on wallpaper window to eliminate system warnings
- Mark debug output using OSLog so it shows as Debug in console
- Automatically restore last wallpaper when only external displays are connected to avoid black screen

### Version 4.0 Preview 0905 (2025-09-05)

- 修复命名问题
- 修复重复加载或卸载视频导致无法播放的问题
- 修复同步视频到其他屏幕后崩溃并出现内存溢出的错误
- 限制 `windowScreenDidChange` 事件触发频率
- 视频切换后延迟 1 秒重新评估是否需要暂停
- Fix typo
- Fix failure when repeatedly loading or unloading videos
- Fix OOM crash when syncing video to additional screens
- Throttle `windowScreenDidChange` to avoid rapid triggering
- Reevaluate pause state one second after switching videos

### Version 4.0 Preview 0904 (2025-09-04)

- 修复屏幕保护程序计时器不启动的问题
- 修复同步屏幕时未正确移除旧视频的问题
- 修复切换显示器时“正在播放”未正确更新的问题
- 修复多屏幕相同视频时切换其中一屏视频导致的死循环
- 新增 Control+Command+H 快捷键以启动屏幕保护程序，并预留统一管理位置
- 在设置界面显示当前播放文件名
- 尝试修复屏保播放时偶尔出现黑屏闪烁的问题
- 新增同步按钮，将当前屏幕的视频同步到所有屏幕
- Fix issue where screensaver timer failed to start
- Add Control+Command+H shortcut to launch screensaver with centralized binding
- Show now playing file name in settings UI
  Fix intermittent black flashes during screensaver by reloading media without clearing
- Fix issue where the "Now Playing" label didn't update when switching screens
- Fix issue where synced screens kept the previous video when replacing it
- Prevent dead loop when changing video on one screen when both screens share the same video
- Add button to sync the current screen's video to all screens

### Version 4.0 Preview 0903 (2025-09-03)

- 在多屏幕环境中添加选择框以指定连接的显示器
- 下拉框中显示显示器名称
- 记住上次选择的显示器并在启动时恢复
- 屏保运行时保持系统唤醒，确保视频持续播放
- 所有视频均从内存加载，移除直接磁盘播放路径
- 使用 BookmarkStore 保存并恢复每个显示器的视频选择和音量
- 清除壁纸时同时移除相关书签
- 自动检查 GitHub 新版本并提示更新
- 主窗口尺寸增大时同步放大文本和图标
- Add a selection box to choose the display when multiple screens are available
- Show the display name inside the dropdown
- Remember the last chosen display and restore it on launch
- Keep system awake during screensaver so videos keep running
- Load all videos from memory and remove direct disk playback
- Persist video selections and volume per display using BookmarkStore
- Remove bookmark data when clearing wallpapers
- Automatically check GitHub releases for updates and prompt to upgrade
- Scale text and icons when enlarging main window

### Version 4.0 Preview 0902 hot-fix 1 (2025-09-02)

- 本地化单屏幕与设置页面字符串
- 恢复关于对话框原始内容
- Localize single-screen and settings page strings
- Restore original About dialog text

### Version 4.0 Preview 0902 (2025-09-02)

- 为主控制器侧边栏添加本地化支持
- 补全缺失的多语言翻译
- 在主界面调整通用设置时加入重启提示
- 将音量滑块与输入框结合为功率计样式
- 为播放模式提供详细说明
- 新增音量与空闲暂停灵敏度输入框并追加静音复选框
- Add localization support for main controller sidebar
- Complete missing translations in resource file
- Prompt restart when changing general settings in main interface
- Combine volume slider and input box into a power-meter control
- Add descriptions for playback modes
- Add input fields for volume and idle-pause sensitivity with a mute checkbox

### Version 4.0 Preview 0901 (2025-09-01)

- 改善多显示器列表更新逻辑
- 移除调试遮挡窗口以避免桌面切换闪烁
- 修复控制面板初始状态不同步的问题
- 修复“仅在菜单栏显示”选项未立即生效的问题
- 缩小偏好设置窗口尺寸以更好匹配字体大小
- 修复语言选择器未正确显示所选语言的问题
- 新增繁體中文、法语和西班牙语等语言选项
- Improve multi-display list refresh
- Remove debug overlay to prevent flashes when switching desktops
- Sync initial control values in the settings page
- Fix issue where "Show only in menu bar" didn't apply immediately
- Fix language picker not showing the selected language
- Add language options for Traditional Chinese, French, and Spanish

### Version 4.0 Preview 0814 (2025-08-14)

- 引入基于 SwiftUI的现代化窗口界面框架，
- 添加可扩展侧边栏与卡片式设置布局
- Added SwiftUI-based preference window framework
- Introduced extensible sidebar and card layout for settings
- 归档多余文件并整理目录结构
- 把 Desktop Video 项目文件集中到 `desktopVideo/`
- Archived non-Xcode files and organized directory structure
- Consolidated Desktop Video project files under `desktopVideo/`

### Version 3.1 hot-fix 1 (2025-07-01)

- 替换“自动暂停”开关为全新的播放模式选择
- 将播放模式选项移动到空闲暂停灵敏度之前
- 更新本地化字符串
- Replace *IdlePauseEnabled- toggle with a new playback mode picker
- Moved the picker above the idle pause sensitivity setting
- Updated localization strings
- 将空闲暂停灵敏度迁移到 AppState
- 修复沙盒环境下应用无法重启的问题
- Moved idle pause sensitivity into AppState
- Fixed restart logic for sandboxed environment
- 增强中文翻译并添加更多中文注释
- Improved Chinese localization and added detailed Chinese comments

### Version 3.1 (2025-06-28)

- 新增手动启动屏保菜单项
- 自动检测并重新分配被系统移到错误显示器的窗口
- 更稳定地恢复黑屏窗口
- Added menu option to start the screensaver manually
- Automatically reassign windows that macOS moves to the wrong display
- More robust recovery when wallpaper windows disappear

### Version 3.0 hot-fix 1 (2025-06-27)

- 强绑定显示器 UUID，避免 PID 变化导致错绑
- 修复新增或移除显示器后壁纸黑屏的问题
- 修复新增或移除显示器后壁纸不显示的问题
- 检测黑屏并自动从书签恢复
- 当视频名称超过 30 个字符时，自动截取前后两半以保证正确显示
- Use stable screen UUID to prevent window misalignment
- Fix bug when screens do not exist when displays are added or removed
- Fix rare black screen when displays are added or removed
- Detect black screens and reload from bookmarks
- Better Appearence when the name of the video is longer than 30 characters

### Version 3.0 (2025-06-25)

- 更新闲置暂停逻辑，更智能，更节能
- 修复闲置暂停开关无法生效的问题
- 改进显示器热插拔处理，移除黑屏窗口
- 新连接显示器时同步当前视频并保持时间戳
- 优化视频读取逻辑，优先从内存加载
- 添加屏保功能
- 为单桌面控制预留了接口 (currently unavailable because of Apple's settings)
- 修复了一些 bug
- Update idle-pause; smarter and more energy-efficient
- Fix the issue where the idle-pause toggle
- Improve hot-plug handling for displays and eliminate black-screen windows
- Sync the current video and preserve its timestamp when a new display is connected
- Optimize video loading to prioritize in-memory playback
- Add screen-saver
- Add potential code for single space wallpaper control (currently unavailable because of Apple's settings)
- Fix some bugs

### Version 3.0 Beta hot-fix 3 (2025-06-20)

- 优化 dlog 日志，新增日志级别
- 添加中文注释并改进本地化
- Improve dlog logging with level support
- Add Chinese comments and localization updates

### Version 3.0 Beta hot-fix 2 (2025-06-18)

- 添加全屏遮挡检测窗口，完全被遮挡时不进入屏保
- Add full-screen overlay windows; cancel screensaver if fully covered

### Version 3.0 Beta hot-fix 1 (2025-06-15)

- 修复插拔显示器造成的黑屏/内存异常
- 修复屏保启动时视频被误暂停的问题
- 改进遮挡检测，避免随机暂停和恢复
- Fix black screen and memory error
- Fix issue where videos paused when screensaver started
- Improve occlusion handling to prevent random pauses

### Version 3.0 Beta (2025-06-11)

- 更新闲置暂停逻辑，更智能，更节能
- 修复闲置暂停开关无法生效的问题
- 改进显示器热插拔处理，移除黑屏窗口
- 新连接显示器时同步当前视频并保持时间戳
- 优化视频读取逻辑，优先从内存加载
- 添加屏保功能
- Update idle-pause; smarter and more energy-efficient
- Fix the issue where the idle-pause toggle
- Improve hot-plug handling for displays and eliminate black-screen windows
- Sync the current video and preserve its timestamp when a new display is connected
- Optimize video loading to prioritize in-memory playback
- Add screen-saver

### Version 2.5 生日特辑 (2025-05-30)

- 增加了更多语言支持
- 支持了自动暂停以降低能耗
- 改进自动暂停逻辑，使用检测窗口判断遮挡
- 使用四个检测窗口进一步优化暂停触发判断
- 屏保模式下隐藏检测窗口，保持播放并降低资源占用
- 清理未使用的函数和属性，精简代码
- 增加了彩蛋
- 移除了HIM
- More Language
- Auto Pause to lower energe consumpsion
- Improve auto pause logic with overlay windows
- Further refine pause triggers using four overlay windows
- Happy Birthday to myself!
- /kill HIM

### Version 2.4 (2025-05-28)

- 新增了 Preference 页面
- 支持了最新系统 Sequoia 15.5
- Add Preference Page
- Support Sequoia 15.5

### Version 2.3.2 (2025-05-28)

- 添加了多语言支持
- Support Multiple Language (Currently Chinese-Simplified and English)

### Version 2.3.1 (2025-05-13)

- 修改了一个更好看的 menubar icon
- Better menubar icon

### Version 2.3 (2025-05-10)

- 新增了静音按钮
- 现在视频可以通过拖拽的方式添加
- 修复了一些 bug
- Add a mute button
- Now you can drag and drop media
- Fix some bugs
- 注：全局设置只在打开软件的时候会更新，所以要更改全局设置请重启软件

### Version 2.2 (2025-05-05)

- 新增了开机自启动
- 新增了视频恢复功能
- 修复了一些 bug
- add start at launch
- able to recover videos
- bugs fixed

### Version 2.1 (2025-05-03)

- 优化单显示器体验
- 修复多显示器下的显示异常问题
- 新增显示器热插拔支持
- 新增显示器同步及自动同步新显示器功能
- 优化磁盘空间占用
- 修复了一些 bug
- Improved single-display experience
- Fixed display issues in multi-display setups
- Added support for hot-plugging monitors
- Added display synchronization and automatic sync for new monitors
- Optimized disk space usage
- Bug fixed

### Version 2.0 (2025-04-26)

- 支持多显示屏
- 支持菜单栏图标显示
- 修复了一些 bug
- Multiple screen support
- Menubar Item support
- Fix bugs

### Version 1.0 (2025-03-26)

- 支持图片壁纸
- 修复了一些 bug
- You can now add images as wall papers
- Fix some bugs

### alpha 0.2 (2025-03-25)

- 新增了音量控件
- 新增了更改视频按钮
- 修复了一些错误
- Choose your volume! Now you can set the volume of your video
- Close video and change video! Now you can close video or change video
- Fixed some bugs

### alpha 0.1 (2025-03-21)

- 梦开始的地方
- 可以让视频作为 Mac 动态壁纸
- The first version of desktop video
- Users can choose a video as Mac's wallpaper
