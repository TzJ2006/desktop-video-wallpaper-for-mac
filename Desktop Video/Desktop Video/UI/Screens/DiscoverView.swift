import AppKit
import SwiftUI
import WebKit

struct DiscoverView: View {
    @ObservedObject private var displays = ScreenObserver.shared
    @ObservedObject private var settings = ScreenSettingsStore.shared
    @ObservedObject private var library = LibraryStore.shared
    @Environment(\.theme) private var theme

    private enum Tab: String, CaseIterable {
        case featured, wallhaven, subscriptions, packages
    }

    @State private var tab = Tab.featured
    @State private var showStorageSheet = false
    @State private var selectedCategory = DiscoverCategory.all
    @State private var searchText = ""
    @State private var spotlightScene = OfflineScene.aurora
    @State private var spotlightLive = false
    @State private var hoveredScene: OfflineScene?
    @State private var hoverWorkItem: DispatchWorkItem?
    @State private var detailScene: OfflineScene?
    @State private var statusMessage = ""

    // 精选在线视频（内置目录，卡片出现时加载封面）
    @State private var curatedSource: WallpaperSource? = CuratedCatalog.offlineSnapshot
    @State private var curatedTask: Task<Void, Never>?
    @State private var curatedProgress: Double?
    @State private var curatedActiveID: String?
    @State private var curatedToken = UUID()
    @State private var curatedMessage = ""
    @State private var isRefreshingCatalog = false
    @State private var previewVideoItem: VideoPreviewItem?
    @State private var videoToDelete: (title: String, url: URL)?
    @State private var storageRevision = 0

    private let spotlightCandidates: [OfflineScene] = [.aurora, .fluid, .rain, .pixelcity]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            switch tab {
            case .featured:
                featuredContent
            case .wallhaven:
                WallhavenSearchView(storageRevision: storageRevision)
            case .subscriptions:
                SubscriptionView()
            case .packages:
                PackagesView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showStorageSheet, onDismiss: {
            storageRevision += 1
        }) {
            DownloadStorageSheet()
        }
        .sheet(item: $previewVideoItem) { preview in
            VideoPreviewSheet(
                item: preview,
                primaryActionTitle: preview.isDownloaded ? L("Apply") : nil,
                onPrimaryAction: preview.isDownloaded ? { applyVideo(preview.mediaURL) } : nil
            )
        }
        .confirmationDialog(
            L("DeleteDownloadTitle"),
            isPresented: Binding(
                get: { videoToDelete != nil },
                set: { if !$0 { videoToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("DeleteFile"), role: .destructive) {
                if let target = videoToDelete {
                    videoToDelete = nil
                    let ok = MediaStores.deleteManagedDownload(at: target.url)
                    if ok {
                        curatedMessage = target.title + " · " + L("DeleteFile")
                        storageRevision += 1
                    } else {
                        curatedMessage = L("LocationChangeFailed")
                    }
                }
            }
            Button(L("Cancel"), role: .cancel) {
                videoToDelete = nil
            }
        } message: {
            Text(String(format: L("DeleteDownloadMessage"), videoToDelete?.title ?? ""))
        }
        .sheet(item: $detailScene) { scene in
            if let screen = displays.selectedScreen {
                DiscoverSceneDetailSheet(scene: scene, screen: screen)
            }
        }
        .onDisappear {
            cancelHoverPreview()
            curatedTask?.cancel()
            curatedTask = nil
        }
    }

    // MARK: - 顶部栏

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageHeader(L("Discover"), subtitle: tab == .featured ? L("SceneSubtitle") : nil) {
                HStack(spacing: 10) {
                    Button {
                        showStorageSheet = true
                    } label: {
                        Label(L("DownloadsManage"), systemImage: "arrow.down.circle")
                    }
                    .controlSize(.small)
                    .help(L("StorageTitle"))
                    .accessibilityLabel(L("DownloadsManage"))

                    Picker(L("Discover"), selection: $tab) {
                        Text(L("DiscoverFeatured")).tag(Tab.featured)
                        Text(verbatim: "Wallhaven").tag(Tab.wallhaven)
                        Text(L("Subscriptions")).tag(Tab.subscriptions)
                        Text(L("Packages")).tag(Tab.packages)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }

            if displays.screens.count > 1 {
                HStack(spacing: 8) {
                    Image(systemName: "display")
                        .foregroundStyle(theme.secondaryText)
                        .font(.caption)
                    Picker(L("Wallpaper"), selection: $displays.selectedScreenID) {
                        ForEach(displays.screens, id: \.dv_displayUUID) { display in
                            Text(display.dv_localizedName).tag(display.dv_displayUUID)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    Spacer()
                }
            }
        }
    }

    // MARK: - 精选首页

    private var featuredContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            heroBanner

            // 搜索与分类筛选条
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField(L("DiscoverSearchPlaceholder"), text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.controlBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(theme.accent)
                            .lineLimit(1)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(DiscoverCategory.allCases, id: \.id) { category in
                            categoryChip(category)
                        }
                    }
                }
            }

            // 内置动态场景网格
            let scenes = filteredScenes
            if !scenes.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("OfflineScenes"))
                            .font(.system(size: 16, weight: .semibold))
                        Text(verbatim: "\(scenes.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.controlBackground, in: Capsule())
                        Spacer()
                        Text(L("HoverPreviewHint"))
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                        ForEach(scenes) { scene in
                            SceneStoreCard(
                                scene: scene,
                                isLivePreviewing: hoveredScene == scene,
                                isActive: isSceneActive(scene),
                                isInLibrary: library.contains(urlString: scene.url.absoluteString),
                                onHoverChanged: { hovering in handleHover(scene: scene, hovering: hovering) },
                                onCustomize: {
                                    cancelHoverPreview()
                                    detailScene = scene
                                },
                                onApply: { apply(scene) }
                            )
                        }
                    }
                }
            }

            // 精选在线动态视频（ESO CC BY 4.0，按需下载）
            let videos = filteredCuratedVideos
            if !videos.isEmpty || selectedCategory == .video {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("CuratedVideosTitle"))
                                .font(.system(size: 16, weight: .semibold))
                            Text(L("CuratedVideosSubtitle"))
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer()
                        Button {
                            refreshCuratedCatalog()
                        } label: {
                            if isRefreshingCatalog {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L("RefreshSource"), systemImage: "arrow.clockwise")
                            }
                        }
                        .controlSize(.small)
                        .disabled(isRefreshingCatalog || curatedTask != nil)
                    }

                    if !curatedMessage.isEmpty {
                        Text(curatedMessage)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }

                    if let progressValue = curatedProgress, curatedActiveID != nil {
                        HStack {
                            ProgressView(value: progressValue)
                            Button(L("Cancel")) {
                                curatedTask?.cancel()
                                curatedTask = nil
                                curatedProgress = nil
                                curatedActiveID = nil
                            }
                            .controlSize(.small)
                        }
                    }

                    if videos.isEmpty {
                        Text(L("NoMatches"))
                            .font(.callout)
                            .foregroundStyle(theme.secondaryText)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                            ForEach(videos) { item in
                                CuratedVideoCard(
                                    item: item,
                                    isDownloading: curatedActiveID == item.id,
                                    isBusy: curatedTask != nil,
                                    onPreview: { variant, localURL in
                                        previewVideoItem = VideoPreviewItem(
                                            id: "\(item.id)-\(variant.label)",
                                            title: item.title,
                                            subtitle: [item.author, variant.label].compactMap { $0 }.joined(separator: " · "),
                                            mediaURL: localURL ?? variant.url,
                                            thumbnailURL: item.thumbnail,
                                            license: item.license,
                                            sourceURL: item.source,
                                            licenseURL: item.licenseURL,
                                            isDownloaded: localURL != nil
                                        )
                                    },
                                    onDownload: { variant in downloadCurated(item: item, variant: variant) },
                                    onApply: { fileURL in applyVideo(fileURL) },
                                    onDelete: { fileURL in videoToDelete = (title: item.title, url: fileURL) }
                                )
                            }
                        }
                        .id(storageRevision)
                    }
                }
            }

            if scenes.isEmpty && videos.isEmpty && selectedCategory != .video {
                Text(L("NoMatches"))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            }
        }
    }

    private func categoryChip(_ category: DiscoverCategory) -> some View {
        let selected = selectedCategory == category
        return Button {
            selectedCategory = category
        } label: {
            Label(category.title, systemImage: category.systemImage)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    selected ? AnyShapeStyle(theme.accent.opacity(0.20)) : theme.controlBackground,
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(selected ? theme.accent : theme.cardBorder, lineWidth: 1)
                )
                .foregroundStyle(selected ? theme.accent : theme.primaryText)
        }
        .buttonStyle(.plain)
    }

    private var heroBanner: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if spotlightLive {
                    ScenePreview(
                        scene: spotlightScene,
                        values: spotlightScene.document(screenID: displays.selectedScreenID).sceneValues,
                        paused: false
                    )
                } else {
                    LinearGradient(
                        colors: spotlightScene.previewColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay(alignment: .center) {
                        Image(systemName: spotlightScene.previewSymbol)
                            .font(.system(size: 72, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.22))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.72)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 210)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(L("SpotlightBadge"))
                        .font(.system(size: 10, weight: .bold))
                        .textCase(.uppercase)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.20), in: Capsule())
                    Text(verbatim: spotlightScene.badgeLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.35), in: Capsule())
                }

                Text(spotlightScene.title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text(spotlightScene.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.86))

                HStack(spacing: 10) {
                    Button {
                        apply(spotlightScene)
                    } label: {
                        Label(L("Apply"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        cancelHoverPreview()
                        detailScene = spotlightScene
                    } label: {
                        Label(L("Customize"), systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .controlSize(.small)

                    Button {
                        spotlightLive.toggle()
                    } label: {
                        Label(L(spotlightLive ? "StopPreview" : "LivePreview"),
                              systemImage: spotlightLive ? "stop.circle" : "sparkles.tv")
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .controlSize(.small)

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(spotlightCandidates) { candidate in
                            Button {
                                spotlightScene = candidate
                            } label: {
                                Circle()
                                    .fill(candidate == spotlightScene ? Color.white : Color.white.opacity(0.38))
                                    .frame(width: candidate == spotlightScene ? 10 : 7,
                                           height: candidate == spotlightScene ? 10 : 7)
                            }
                            .buttonStyle(.plain)
                            .help(candidate.title)
                        }
                    }
                }
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - 数据过滤

    private var filteredScenes: [OfflineScene] {
        OfflineScene.allCases.filter { scene in
            let catMatch = selectedCategory == .all || scene.category == selectedCategory
            return catMatch && scene.matches(searchText)
        }
    }

    private var filteredCuratedVideos: [WallpaperSource.Item] {
        guard let source = curatedSource else { return [] }
        return source.items.filter { item in
            let catMatch = selectedCategory == .all || selectedCategory == .video || item.matchesCategory(selectedCategory)
            return catMatch && item.matches(searchText)
        }
    }

    private func isSceneActive(_ scene: OfflineScene) -> Bool {
        let state = SharedWallpaperWindowManager.shared.uiState(forScreenID: displays.selectedScreenID)
        return state.contentType == .web && state.contentURL == scene.url
    }

    // MARK: - 单实例防抖悬停预览

    private func handleHover(scene: OfflineScene, hovering: Bool) {
        hoverWorkItem?.cancel()
        if hovering {
            let work = DispatchWorkItem {
                hoveredScene = scene
            }
            hoverWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        } else if hoveredScene == scene {
            hoveredScene = nil
        }
    }

    private func cancelHoverPreview() {
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
        hoveredScene = nil
    }

    // MARK: - 操作

    private func apply(_ scene: OfflineScene) {
        guard let screen = displays.selectedScreen else { return }
        let sid = screen.dv_displayUUID
        if let leader = settings.activeLeaderID(forScreenID: sid) {
            statusMessage = String(format: L("FollowingScreen"),
                                   displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        dlog("Applying \(scene.rawValue) on \(sid)")
        let doc = scene.document(screenID: sid)
        scene.save(document: doc, screenID: sid)
        let saved = library.add(url: scene.url, contentType: "web")
        _ = WallpaperApplier.apply(LibraryItem(url: scene.url, contentType: "web"), to: screen)
        statusMessage = saved ? L("SceneApplied") : String(format: L("LibraryFullSkipped"), library.maxItems, 1)
    }

    private func applyVideo(_ fileURL: URL) {
        guard let screen = displays.selectedScreen else { return }
        if let leader = settings.activeLeaderID(forScreenID: screen.dv_displayUUID) {
            curatedMessage = String(format: L("FollowingScreen"),
                                    displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        _ = library.add(url: fileURL, contentType: "video")
        MediaAccess.saveURLBookmark(for: fileURL)
        _ = WallpaperApplier.apply(LibraryItem(url: fileURL, contentType: "video"), to: screen)
        curatedMessage = L("SceneApplied")
    }

    private func refreshCuratedCatalog() {
        guard !isRefreshingCatalog else { return }
        isRefreshingCatalog = true
        curatedMessage = ""
        Task {
            defer { isRefreshingCatalog = false }
            do {
                let refreshed = try await WallpaperSource.load(CuratedCatalog.snapshotURL)
                curatedSource = refreshed
                curatedMessage = L("CuratedRefreshed")
            } catch {
                dlog("Curated catalog refresh failed: \(error.localizedDescription)")
                curatedMessage = L("SourceError")
            }
        }
    }

    private func downloadCurated(item: WallpaperSource.Item, variant: WallpaperSource.Variant) {
        guard curatedTask == nil else { return }
        let full = String(format: L("LibraryFullSkipped"), library.maxItems, 1)
        guard library.count < library.maxItems else { curatedMessage = full; return }
        curatedMessage = ""
        curatedActiveID = item.id
        curatedProgress = 0
        let token = UUID()
        curatedToken = token
        curatedTask = Task {
            defer {
                if curatedToken == token {
                    curatedTask = nil
                    curatedActiveID = nil
                    curatedProgress = nil
                }
            }
            do {
                let file = try await SourceTransfer.download(
                    variant.url,
                    type: item.type,
                    mirrors: item.mirrors ?? [],
                    expectedSHA256: item.sha256
                ) { value in
                    Task { @MainActor in
                        if token == curatedToken { curatedProgress = value }
                    }
                }
                try Task.checkCancellation()
                MediaAccess.saveURLBookmark(for: file)
                if library.add(url: file, contentType: item.type) {
                    storageRevision += 1
                    curatedMessage = item.title + " · " + L("Downloaded")
                } else {
                    curatedMessage = full
                }
            } catch {
                if !Task.isCancelled {
                    curatedMessage = L("DownloadFailed")
                }
            }
        }
    }
}

// MARK: - 场景商店卡片

private struct SceneStoreCard: View {
    let scene: OfflineScene
    let isLivePreviewing: Bool
    let isActive: Bool
    let isInLibrary: Bool
    let onHoverChanged: (Bool) -> Void
    let onCustomize: () -> Void
    let onApply: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                Group {
                    if isLivePreviewing {
                        ScenePreview(
                            scene: scene,
                            values: scene.document(screenID: ScreenObserver.shared.selectedScreenID).sceneValues,
                            paused: false
                        )
                    } else {
                        LinearGradient(
                            colors: scene.previewColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            Image(systemName: scene.previewSymbol)
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fill)
                .clipped()

                HStack {
                    Text(verbatim: scene.badgeLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.45), in: Capsule())
                    Spacer()
                    if isActive {
                        Text(L("ActiveBadge"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                    } else if isInLibrary {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white, Color.green)
                    }
                }
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onHover(perform: onHoverChanged)
            .onTapGesture(perform: onCustomize)

            VStack(alignment: .leading, spacing: 2) {
                Text(scene.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(scene.subtitle)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Button(L("Customize"), action: onCustomize)
                    .controlSize(.small)
                Spacer()
                Button(L("Apply"), action: onApply)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
    }
}

// MARK: - 精选视频卡片

private struct CuratedVideoCard: View {
    let item: WallpaperSource.Item
    let isDownloading: Bool
    let isBusy: Bool
    let onPreview: (WallpaperSource.Variant, URL?) -> Void
    let onDownload: (WallpaperSource.Variant) -> Void
    let onApply: (URL) -> Void
    let onDelete: (URL) -> Void

    @State private var choice = 0
    @State private var coverImage: NSImage?
    @State private var isHovering = false
    @Environment(\.theme) private var theme

    var body: some View {
        let variant = item.variants.indices.contains(choice) ? item.variants[choice] : item.variants[0]
        let localURL = CuratedCatalog.existingLocalFile(for: variant.url)
        let isDownloaded = localURL != nil
        let hasPartial = !isDownloaded && SourceTransfer.hasPartialDownload(for: variant.url)

        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let coverImage {
                        Image(nsImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [Color(red: 0.04, green: 0.06, blue: 0.16), Color(red: 0.12, green: 0.18, blue: 0.36)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            VStack(spacing: 6) {
                                Image(systemName: "film.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(.white.opacity(0.68))
                                if let res = item.resolution {
                                    Text(verbatim: res)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.75))
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fill)
                .clipped()

                // 居中半透明播放按钮（提示点击可预览）
                Color.black.opacity(isHovering ? 0.25 : 0.0)
                    .overlay {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.white.opacity(isHovering ? 0.95 : 0.55))
                            .shadow(radius: 4)
                    }
                    .allowsHitTesting(false)

                if let license = item.license {
                    Text(verbatim: license)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.5), in: Capsule())
                        .padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .onTapGesture { onPreview(variant, localURL) }
            .help(L("PreviewVideo"))

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let author = item.author {
                        Text(verbatim: author).lineLimit(1)
                    }
                    if let source = item.source {
                        Link(L("SourcePage"), destination: source)
                    }
                    if let licenseURL = item.licenseURL {
                        Link(L("LicensePage"), destination: licenseURL)
                    }
                }
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            }

            HStack(spacing: 6) {
                if item.variants.count > 1 {
                    Picker(L("Quality"), selection: $choice) {
                        ForEach(item.variants.indices, id: \.self) { idx in
                            Text(verbatim: item.variants[idx].label).tag(idx)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                }
                Spacer()
                Button {
                    onPreview(variant, localURL)
                } label: {
                    Image(systemName: "play.circle")
                }
                .controlSize(.small)
                .help(L("PreviewVideo"))
                .accessibilityLabel(L("PreviewVideo"))

                if isDownloading {
                    ProgressView().controlSize(.small)
                } else if isDownloaded, let localURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([localURL])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .controlSize(.small)
                    .help(L("RevealInFinder"))
                    .accessibilityLabel(L("RevealInFinder"))

                    Button(role: .destructive) {
                        onDelete(localURL)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .controlSize(.small)
                    .help(L("DeleteFile"))
                    .accessibilityLabel(L("DeleteFile"))

                    Button(L("Apply")) { onApply(localURL) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else {
                    Button(hasPartial ? L("ResumeDownload") : L("SaveWallpaper")) { onDownload(variant) }
                        .disabled(isBusy)
                        .controlSize(.small)
                }
            }
        }
        .padding(12)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        .task(id: localURL ?? item.thumbnail) {
            coverImage = nil
            let image: NSImage?
            if let localURL {
                image = await ThumbnailGenerator.cached(for: localURL, isVideo: true)
            } else if let thumbnail = item.thumbnail {
                image = await RemotePreviewCache.loadImage(from: thumbnail)
            } else {
                return
            }
            guard !Task.isCancelled else { return }
            coverImage = image
        }
    }
}

// MARK: - 详情编辑弹层

private struct DiscoverSceneDetailSheet: View {
    let scene: OfflineScene
    let screen: NSScreen
    @Environment(\.dismiss) private var dismiss
    @State private var document = LivelyPropertiesDocument()
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(scene.title).font(.headline)
                    Text(scene.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            ScenePreview(scene: scene, values: document.sceneValues, paused: false)
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            LivelyPropertiesPanel(
                document: $document,
                onChange: { _, _ in message = "" },
                onReset: {
                    if let idx = document.properties.firstIndex(where: { $0.key == "hue" }),
                       case .slider(let low, let high, _) = document.properties[idx].kind {
                        document.properties[idx].value = .number(min(high, max(low, scene.defaultHue)))
                    }
                    message = ""
                },
                localizedLabels: true
            )

            HStack {
                Text(message).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("AddToLibrary")) {
                    scene.save(document: document, screenID: screen.dv_displayUUID)
                    let saved = LibraryStore.shared.add(url: scene.url, contentType: "web")
                    message = saved ? L("Downloaded") : String(format: L("LibraryFullSkipped"), LibraryStore.shared.maxItems, 1)
                }
                Button(L("Apply")) {
                    let sid = screen.dv_displayUUID
                    scene.save(document: document, screenID: sid)
                    let saved = LibraryStore.shared.add(url: scene.url, contentType: "web")
                    _ = WallpaperApplier.apply(LibraryItem(url: scene.url, contentType: "web"), to: screen)
                    message = saved ? L("SceneApplied") : String(format: L("LibraryFullSkipped"), LibraryStore.shared.maxItems, 1)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear {
            document = scene.document(screenID: screen.dv_displayUUID)
        }
    }
}

// MARK: - 共享离线 WebView 实时预览

struct ScenePreview: NSViewRepresentable {
    let scene: OfflineScene
    let values: [String: Int]
    let paused: Bool

    final class Coordinator: NSObject, WKNavigationDelegate {
        var values: [String: Int] = [:]
        var paused = false

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            dlog("Scene preview loaded")
            OfflineScene.update(webView, values: values, paused: paused)
        }
    }

    func makeCoordinator() -> Coordinator {
        dlog("Creating scene preview coordinator")
        return Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        dlog("Previewing \(scene.rawValue)")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if let package = scene.package {
            config.setURLSchemeHandler(WebPackageSchemeHandler(package: package), forURLScheme: WebWallpaperPackage.scheme)
        }
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        Task { @MainActor [weak view] in
            guard let rules = await WebPackageSchemeHandler.compileOfflineIsolationRuleList(),
                  let view, view.navigationDelegate != nil else { return }
            view.configuration.userContentController.add(rules)
            view.load(URLRequest(url: scene.url))
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.values = values
        context.coordinator.paused = paused
        OfflineScene.update(view, values: values, paused: paused)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        dlog("Stopping scene preview")
        view.stopLoading()
        view.navigationDelegate = nil
    }
}

struct WebPackageLivePreview: NSViewRepresentable {
    let package: WebWallpaperPackage
    let allowInlineScripts: Bool
    let values: LivelyPropertiesDocument

    final class Coordinator: NSObject, WKNavigationDelegate {
        var values: LivelyPropertiesDocument

        init(values: LivelyPropertiesDocument) {
            self.values = values
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let script = values.jsApplyAllScript()
            if !script.isEmpty {
                webView.dv_evaluateJS(script)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(values: values)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(
            WebPackageSchemeHandler(package: package, allowInlineScripts: allowInlineScripts),
            forURLScheme: WebWallpaperPackage.scheme
        )
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        let entry = package.entryURL
        Task { @MainActor [weak view] in
            guard let rules = await WebPackageSchemeHandler.compileOfflineIsolationRuleList(),
                  let view, view.navigationDelegate != nil else { return }
            view.configuration.userContentController.add(rules)
            view.load(URLRequest(url: entry))
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.values = values
        let script = values.jsApplyAllScript()
        if !script.isEmpty {
            view.dv_evaluateJS(script)
        }
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.navigationDelegate = nil
    }
}
