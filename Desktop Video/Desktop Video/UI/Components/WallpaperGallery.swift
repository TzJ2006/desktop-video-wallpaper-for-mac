import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Apple「墙纸」面板风格的壁纸画廊。
/// 顶部为标题行（唯一的「选择文件或文件夹」导入入口，可多选、文件与文件夹混选），其下为按内容类型派生的
/// 「视频 / 图片 / 网页」分类行（网页行保留「输入网址」磁贴）。数据源是壁纸库（快捷切换入口，与历史记录分离）。
/// 所有应用操作作用于传入的目标屏幕：单击即应用（同系统「墙纸」设置），
/// 1 秒冷却只忽略对同一条目的重复点击。
/// 播放队列：视频 / 图片磁贴可拖到连播卡片（加入目标屏幕的队列），右键可「下一个播放」/「加入队列」；
/// 「选择」进入多选模式，单击改为勾选，标题下方出现操作栏（加入队列 / 下一个播放 / 全选 / 完成）。网页不参与队列。
struct WallpaperGallery: View {
    let screen: NSScreen
    /// 目标屏幕当前壁纸的 URL 字符串，用于在画廊中高亮选中项。
    let currentURLString: String?
    /// 目标屏幕播放队列中的条目（磁贴上的「已在队列中」徽标）
    let queuedURLStrings: Set<String>

    @ObservedObject private var store = LibraryStore.shared
    /// 只跟随「壁纸库排序」这一项设置，而非观察整个 AppState（静音、播放模式、灵敏度拖动等
    /// 任何发布都会重绘整个画廊并重新排序）。
    @State private var sortOrder: AppState.LibrarySortOrder = AppState.shared.librarySortOrder
    @Environment(\.theme) private var theme

    /// 最近一次应用的条目及时间：冷却期内只忽略对同一条目的重复点击，点击其它条目立即生效
    @State private var lastApplied: (id: String, at: Date)?
    private let applyCooldown: TimeInterval = 1.0
    @State private var expandedRows: Set<String> = []
    @State private var showWebInput = false
    @State private var webURLString = ""
    @State private var webURLError: String?
    /// 画廊内联临时提示（壁纸库已满 / 所选内容中没有媒体等；不阻塞操作，数秒后自动消失）
    @State private var galleryMessage: String?
    @State private var galleryMessageDismissWork: DispatchWorkItem?
    /// 多选模式与已勾选的条目（urlString）；退出多选模式时清空
    @State private var isSelecting = false
    @State private var checkedURLStrings: Set<String> = []

    /// 折叠状态下横向条目上限，超过则显示「Show All」入口（展开为网格）。
    private let collapsedLimit = 6
    private let gridColumns = [GridItem(.adaptive(minimum: WallpaperTile.tileSize.width), spacing: 12, alignment: .leading)]

    /// 一次排序 + 单遍分组：每次 body 求值只对壁纸库做一次过滤排序（原先三个分类行各排一次）。
    private func partitionedLibrary() -> (videos: [LibraryItem], images: [LibraryItem], web: [LibraryItem]) {
        var videos: [LibraryItem] = []
        var images: [LibraryItem] = []
        var web: [LibraryItem] = []
        for entry in store.items(sortedBy: sortOrder) {
            if entry.isWeb { web.append(entry) } else if entry.isVideo { videos.append(entry) } else { images.append(entry) }
        }
        return (videos, images, web)
    }

    var body: some View {
        let library = partitionedLibrary()
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                titleRow
                if isSelecting {
                    selectionBar(queueable: library.videos + library.images)
                }
                if let galleryMessage {
                    Label(galleryMessage, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundColor(theme.errorText)
                        .transition(.opacity)
                }
            }
            categoryRow(key: "Videos", entries: library.videos)
            categoryRow(key: "Images", entries: library.images)
            categoryRow(key: "Web", entries: library.web, showAddWeb: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(AppState.shared.$librarySortOrder) { newValue in
            if newValue != sortOrder { sortOrder = newValue }
        }
    }

    // MARK: - 标题行

    /// 画廊标题 + 多选入口 + 唯一的导入入口（原先视频行与图片行各有一个相同的「选择文件或文件夹」磁贴）。
    /// 多选模式下右侧只剩「完成」。放不下（较长的本地化文字）时导入按钮只显示图标。
    private var titleRow: some View {
        ViewThatFits(in: .horizontal) {
            titleLine(compactImport: false)
            titleLine(compactImport: true)
        }
    }

    private func titleLine(compactImport: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: L("WallpaperLibrary"))
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 8)
            if isSelecting {
                Button(L("Done"), action: endSelecting)
                    .controlSize(.small)
            } else {
                Button(L("Select")) {
                    dlog("gallery: enter select mode")
                    isSelecting = true
                }
                .controlSize(.small)
                .help(L("SelectHelp"))
                Button(action: chooseFilesOrFolders) {
                    if compactImport {
                        Image(systemName: "doc.badge.plus")
                    } else {
                        Label(L("Choose File or Folder…"), systemImage: "doc.badge.plus")
                    }
                }
                .controlSize(.small)
                .help(L("Choose File or Folder…"))
                .accessibilityLabel(L("Choose File or Folder…"))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 多选模式的操作栏（内联在标题下方）：已选项数 + 加入队列 / 下一个播放 / 全选。
    /// 窄窗口（或较长的本地化文字）时按钮换到下一行。
    private func selectionBar(queueable: [LibraryItem]) -> some View {
        // 按画廊显示顺序（视频在前、图片在后）
        let checked = queueable.map(\.urlString).filter(checkedURLStrings.contains)
        let count = Text(verbatim: String(format: L("SelectedCount"), checked.count))
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit()
            .fixedSize()
        let buttons = HStack(spacing: 8) {
            Button(L("AddToQueue")) { addToQueue(checked) }
                .disabled(checked.isEmpty)
            Button(L("PlayNext")) { playNext(checked) }
                .disabled(checked.isEmpty)
            Button(L("SelectAll")) { checkedURLStrings = Set(queueable.map(\.urlString)) }
                .disabled(queueable.isEmpty || checked.count == queueable.count)
        }
        .controlSize(.small)
        .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                count
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 6) {
                count
                buttons
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.controlBackground))
    }

    private func endSelecting() {
        dlog("gallery: leave select mode")
        isSelecting = false
        checkedURLStrings = []
    }

    private func toggleChecked(_ entry: LibraryItem) {
        guard !entry.isWeb else { return }
        if checkedURLStrings.remove(entry.urlString) == nil { checkedURLStrings.insert(entry.urlString) }
    }

    // MARK: - 队列

    /// 加入目标屏幕的队列末尾（已在队列中的跳过）；多选的操作完成后退出多选模式。
    private func addToQueue(_ urlStrings: [String]) {
        let added = QueueStore.shared.append(urlStrings, toScreenID: screen.dv_displayUUID)
        dlog("gallery: added \(added) item(s) to the queue of \(screen.dv_localizedName)")
        if isSelecting { endSelecting() }
    }

    /// 按给定顺序放到目标屏幕当前项之后（逐个插到当前项之后，所以倒序插入）。
    private func playNext(_ urlStrings: [String]) {
        for key in urlStrings.reversed() {
            SlideshowController.shared.playNext(urlString: key, on: screen)
        }
        dlog("gallery: \(urlStrings.count) item(s) play next on \(screen.dv_localizedName)")
        if isSelecting { endSelecting() }
    }

    // MARK: - 分类行

    private var webInputPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Input Web URL")).font(.system(size: 13, weight: .medium))
            TextField(L("EnterWebURL"), text: $webURLString)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(applyWebURL)
            if let webURLError {
                Text(webURLError).font(.system(size: 11)).foregroundColor(theme.errorText)
            }
            HStack {
                Spacer()
                Button(L("Apply"), action: applyWebURL)
            }
        }
        .padding(14)
    }

    // MARK: - 分类行

    @ViewBuilder
    private func categoryRow(key: String, entries: [LibraryItem], showAddWeb: Bool = false) -> some View {
        if !entries.isEmpty || showAddWeb {
            // 条目数回落到上限以内时强制折叠（此时也不再显示 Show All 入口）
            let expanded = entries.count > collapsedLimit && expandedRows.contains(key)
            let visibleEntries = expanded ? entries : Array(entries.prefix(collapsedLimit))
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader(title: L(key),
                              count: entries.count,
                              key: entries.count > collapsedLimit ? key : nil,
                              expanded: expanded)
                if expanded {
                    LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
                        if showAddWeb { addWebTile }
                        ForEach(entries) { tile($0) }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            if showAddWeb { addWebTile }
                            ForEach(visibleEntries) { tile($0) }
                        }
                        .padding(.bottom, 4)
                    }
                    // `.never`：接鼠标时系统也不强制显示横向滚动条
                    .scrollIndicators(.never)
                }
            }
        }
    }

    private var addWebTile: some View {
        AddWallpaperTile(title: L("Input Web URL"), systemImage: "globe.badge.chevron.backward", action: {
            if !showWebInput { webURLError = nil; webURLString = "" }
            showWebInput.toggle()
        })
        .popover(isPresented: $showWebInput, arrowEdge: .bottom) { webInputPopover }
    }

    @ViewBuilder
    private func tile(_ entry: LibraryItem) -> some View {
        let base = WallpaperTile(
            entry: entry,
            isSelected: entry.urlString == currentURLString,
            isChecked: isSelecting ? checkedURLStrings.contains(entry.urlString) : nil,
            isQueued: queuedURLStrings.contains(entry.urlString)
        ) {
            if isSelecting { toggleChecked(entry) } else { applyEntry(entry) }
        }
        .contextMenu { tileMenu(entry) }
        // 视频 / 图片可拖到连播卡片加入队列（载荷为 urlString）；网页不入队，不可拖
        if entry.isWeb {
            base
        } else {
            base.draggable(entry.urlString)
        }
    }

    @ViewBuilder
    private func tileMenu(_ entry: LibraryItem) -> some View {
        if !entry.isWeb {
            Button(L("PlayNext")) { playNext([entry.urlString]) }
            Button(L("AddToQueue")) { addToQueue([entry.urlString]) }
                .disabled(queuedURLStrings.contains(entry.urlString))
            Divider()
        }
        Button(role: .destructive) {
            store.remove(entry)
        } label: {
            Text(verbatim: L("Remove from library"))
        }
    }

    private func sectionHeader(title: String, count: Int?, key: String?, expanded: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Spacer()
            if let key {
                Button {
                    if expandedRows.contains(key) { expandedRows.remove(key) } else { expandedRows.insert(key) }
                } label: {
                    Text(expanded ? L("Show Less") : "\(L("Show All")) (\(count ?? 0))")
                        .font(.system(size: 12))
                }
                .buttonStyle(.link)
            }
        }
    }

    // MARK: - 应用 / 添加

    /// 单击应用。冷却期内只忽略对同一条目的重复点击（防止连击重复加载），点击其它条目立即生效；
    /// 点击已是当前壁纸且无需重新授权的条目不重新加载。
    private func applyEntry(_ entry: LibraryItem) {
        if let last = lastApplied, last.id == entry.id, Date().timeIntervalSince(last.at) < applyCooldown {
            dlog("gallery ignore repeated click on \(entry.fileName) during cooldown")
            return
        }
        if entry.urlString == currentURLString,
           SharedWallpaperWindowManager.shared.sessions[screen.dv_displayUUID]?.needsReauthorization != true {
            dlog("gallery click on current wallpaper \(entry.fileName); nothing to do")
            return
        }
        guard WallpaperApplier.apply(entry, to: screen) else { return }
        dlog("apply wallpaper from gallery \(entry.fileName) on \(screen.dv_localizedName)")
        lastApplied = (entry.id, Date())
    }

    // 统一的「选择文件 / 文件夹」入口（沿用 NSOpenPanel 以满足沙盒授权），可多选、文件与文件夹混选。
    // 只选了一个文件：加入壁纸库并应用为壁纸（沿用原行为）；
    // 其它情况：把所选文件与文件夹内的所有图片 / 视频批量加入壁纸库（不改变当前壁纸）。
    private func chooseFilesOrFolders() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .image]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        if urls.count == 1, let url = urls.first, !MediaAccess.isDirectory(url) {
            applyFile(url)
        } else {
            importSelection(urls)
        }
    }

    // 把单个文件加入壁纸库并应用到目标屏幕，并保存 per-URL 书签以便后续无授权重开。
    private func applyFile(_ url: URL) {
        dlog("gallery applyFile url=\(url.lastPathComponent)")
        MediaAccess.saveURLBookmark(for: url)
        let contentType = MediaAccess.isVideo(url) ? "video" : "image"
        // 库满时不加入壁纸库，但仍应用为壁纸，并提示用户
        if !LibraryStore.shared.add(url: url, contentType: contentType) {
            showLibraryFull(skipped: 1)
        }
        let scale = SharedWallpaperWindowManager.shared.currentScaleMode(for: screen)
        if MediaAccess.isImage(url) {
            SharedWallpaperWindowManager.shared.showImage(for: screen, url: url, scale: scale)
        } else {
            SharedWallpaperWindowManager.shared.showVideo(
                for: screen, url: url, scale: scale,
                volume: WallpaperApplier.effectiveVideoVolume(for: screen))
        }
    }

    // 把所选文件与文件夹（递归枚举其中所有图片/视频）批量加入壁纸库。
    // 访问权来自 NSOpenPanel，为每个媒体文件保存 per-URL 书签以便后续访问。
    // 递归枚举与逐个创建书签可能涉及上千个文件，放到后台任务执行，避免主线程卡顿；
    // 后台任务内自行持有各文件夹的安全作用域，结果再回主线程写入壁纸库。
    // 所选内容中一个媒体文件都没有时给出内联提示。
    private func importSelection(_ urls: [URL]) {
        dlog("gallery import start: \(urls.count) item(s)")
        Task.detached(priority: .userInitiated) {
            // 枚举与创建子文件书签都需要持有文件夹安全作用域，否则受限位置会枚举为空
            let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
            defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
            let media: [URL] = {
                var result: [URL] = []
                var seen = Set<String>()
                for url in urls {
                    let items = MediaAccess.isDirectory(url) ? MediaAccess.scanFolder(url)
                        : (MediaAccess.isMediaFile(url) ? [url] : [])
                    for item in items where seen.insert(item.absoluteString).inserted {
                        result.append(item)
                    }
                }
                return result
            }()
            guard !media.isEmpty else {
                dlog("gallery import: no media found in selection")
                await MainActor.run { showGalleryMessage(L("NoMediaFound")) }
                return
            }
            // 先按壁纸库剩余容量预筛，只为放得下的文件创建书签
            let selection = await MainActor.run { LibraryStore.shared.selectImportable(media) }
            if !selection.accepted.isEmpty {
                MediaAccess.saveURLBookmarks(for: selection.accepted)
            }
            let items = selection.accepted.map {
                (url: $0, contentType: MediaAccess.isVideo($0) ? "video" : "image")
            }
            await MainActor.run {
                // 预筛与写入之间库可能又有变化：addMany 返回的跳过数一并计入
                let skipped = selection.skipped + LibraryStore.shared.addMany(items)
                dlog("gallery import added \(items.count) items, skipped \(skipped)")
                if skipped > 0 { showLibraryFull(skipped: skipped) }
            }
        }
    }

    /// 显示「壁纸库已满」临时提示。
    private func showLibraryFull(skipped: Int) {
        let limit = LibraryStore.shared.maxItems
        showGalleryMessage(String(format: L("LibraryFullSkipped"), limit, skipped))
    }

    /// 显示画廊内联临时提示，数秒后自动消失。
    private func showGalleryMessage(_ message: String) {
        withAnimation { galleryMessage = message }
        galleryMessageDismissWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation { galleryMessage = nil }
        }
        galleryMessageDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func applyWebURL() {
        webURLError = nil
        var urlString = webURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty else {
            webURLError = L("URLEmpty")
            return
        }
        if !urlString.hasPrefix("http://") && !urlString.hasPrefix("https://") {
            urlString = "https://" + urlString
        }
        guard let url = URL(string: urlString) else {
            webURLError = L("InvalidURL")
            return
        }
        if !LibraryStore.shared.add(url: url, contentType: "web") {
            showLibraryFull(skipped: 1)
        }
        // 沿用目标屏幕保存的音量（与视频一致，全局静音只是输出覆盖），避免重设网址时音量被重置为满音量
        SharedWallpaperWindowManager.shared.showWeb(
            for: screen, url: url,
            volume: SharedWallpaperWindowManager.shared.storedVolume(forScreenID: screen.dv_displayUUID))
        webURLString = ""
        showWebInput = false
    }
}

/// 画廊与历史记录共用的「应用壁纸」入口：沿用目标屏幕的当前音量（含本地静音），
/// 而非一律重置为满音量；文件不可访问时先请求重新授权。
@MainActor
enum WallpaperApplier {
    /// 把库 / 历史条目应用到指定屏幕。返回是否真正发起了切换（用户取消重新授权时为 false）。
    @discardableResult
    static func apply(_ entry: some WallpaperMediaRef, to screen: NSScreen) -> Bool {
        guard let url = entry.url else { return false }
        let manager = SharedWallpaperWindowManager.shared
        if entry.isWeb {
            manager.showWeb(for: screen, url: url, volume: manager.storedVolume(forScreenID: screen.dv_displayUUID))
        } else {
            // 文件不可访问时先弹窗请求重新授权，成功后再切换；用户取消则保留当前壁纸（功能7）
            guard let authorized = manager.ensureAccessibleURL(url, isVideo: entry.isVideo) else {
                dlog("apply cancelled (re-auth declined) for \(entry.fileName) on \(screen.dv_localizedName)")
                return false
            }
            let scale = manager.currentScaleMode(for: screen)
            if entry.isVideo {
                manager.showVideo(for: screen, url: authorized, scale: scale,
                                  volume: effectiveVideoVolume(for: screen))
            } else {
                manager.showImage(for: screen, url: authorized, scale: scale)
            }
        }
        dlog("WallpaperApplier applied \(entry.fileName) on \(screen.dv_localizedName)")
        return true
    }

    /// 新视频的起始音量：沿用目标屏幕保存的音量（本地静音时即为 0），无既有内容时为满音量。
    /// 全局静音只是管理器的输出覆盖，这里不传 0，避免取消静音后音量变成 0。
    static func effectiveVideoVolume(for screen: NSScreen) -> Float {
        SharedWallpaperWindowManager.shared.storedVolume(forScreenID: screen.dv_displayUUID)
    }
}
