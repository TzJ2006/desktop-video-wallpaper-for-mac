import SwiftUI

@MainActor
private final class SubscriptionStore: ObservableObject {
    private let file = FileBackedStore<[WallpaperSource]>(name: "Subscriptions.json")
    @Published private(set) var sources: [WallpaperSource] = []

    init() {
        if case .loaded(let saved) = file.load() { sources = saved }
        dlog("Loaded \(sources.count) cached subscriptions")
    }

    func update(_ url: URL, with replacement: WallpaperSource?) -> Bool {
        dlog("Updating local subscription index")
        var updated = sources.filter { $0.url != url }
        if let replacement { updated.insert(replacement, at: 0) }
        guard file.writeNow(updated) else { return false }
        sources = updated
        return true
    }
}

struct SubscriptionView: View {
    @StateObject private var store = SubscriptionStore()
    @ObservedObject private var displays = ScreenObserver.shared
    @ObservedObject private var settings = ScreenSettingsStore.shared
    @Environment(\.theme) private var theme

    @State private var address = ""
    @State private var selected: URL?
    @State private var query = ""
    @State private var task: Task<Void, Never>?
    @State private var transferID = UUID()
    @State private var progress: Double?
    @State private var message = ""
    @State private var savedURL: URL?
    @State private var previewVideoItem: VideoPreviewItem?
    @State private var fileToDelete: (title: String, url: URL)?
    @State private var storageRevision = 0

    private var source: WallpaperSource? {
        store.sources.first { $0.url == selected } ?? store.sources.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("SubscriptionPrivacy")).font(.callout).foregroundStyle(.secondary)

            HStack {
                TextField(L("FeedURL"), text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button(L("Subscribe")) { add() }
                    .buttonStyle(.borderedProminent)
                    .disabled(task != nil)
            }

            // 推荐订阅源预设（用户主动点击才联网）
            if store.sources.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("RecommendedFeeds"))
                        .font(.subheadline.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                        ForEach(CuratedCatalog.recommendedFeeds) { feed in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: feed.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    Text(L(feed.subtitleKey))
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Button(L("Subscribe")) {
                                    address = feed.url.absoluteString
                                    refresh(feed.url)
                                }
                                .controlSize(.small)
                                .disabled(task != nil)
                            }
                            .padding(12)
                            .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
                        }
                    }
                }
            }

            if let source {
                HStack {
                    Picker(L("Subscriptions"), selection: Binding(
                        get: { self.source?.url ?? source.url },
                        set: { selected = $0; query = ""; message = ""; savedURL = nil }
                    )) {
                        ForEach(store.sources) { item in
                            Text(verbatim: item.name + " · " + (item.url.host ?? "")).tag(item.url)
                        }
                    }.labelsHidden()
                    Button(L("RefreshSource")) { refresh(source.url) }
                    Button(L("Unsubscribe")) {
                        guard store.update(source.url, with: nil) else {
                            message = L("SourceSaveError")
                            return
                        }
                        selected = nil
                        savedURL = nil
                        query = ""
                        message = ""
                    }
                }.disabled(task != nil)
                TextField(L("FilterSource"), text: $query)
                    .textFieldStyle(.roundedBorder)
            }

            if task != nil {
                HStack {
                    if let progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button(L("Cancel")) { cancel() }
                        .controlSize(.small)
                }
            }

            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }

            if let directory = SourceTransfer.directory, FileManager.default.fileExists(atPath: directory.path) {
                Button(L("ShowDownloads")) { NSWorkspace.shared.open(directory) }
                    .buttonStyle(.link)
                    .font(.caption)
            }

            if let source {
                let matches = source.items.filter { $0.matches(query) }
                if matches.isEmpty {
                    Text(L("NoMatches")).foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 10) {
                    ForEach(matches) { item in
                        SubscriptionRow(
                            item: item,
                            savedURL: savedURL,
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
                            onSave: { variant in save(item, variant) },
                            onApply: { fileURL in apply(fileURL, type: item.type) },
                            onDelete: { fileURL in fileToDelete = (title: item.title, url: fileURL) }
                        )
                    }
                }
                .id("\(source.url.absoluteString)|\(storageRevision)")
                .disabled(task != nil)
            }
        }
        .onDisappear { cancel() }
        .sheet(item: $previewVideoItem) { preview in
            VideoPreviewSheet(
                item: preview,
                primaryActionTitle: preview.isDownloaded ? L("Apply") : nil,
                onPrimaryAction: preview.isDownloaded ? { apply(preview.mediaURL, type: "video") } : nil
            )
        }
        .confirmationDialog(
            L("DeleteDownloadTitle"),
            isPresented: Binding(
                get: { fileToDelete != nil },
                set: { if !$0 { fileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("DeleteFile"), role: .destructive) {
                if let target = fileToDelete {
                    fileToDelete = nil
                    let ok = MediaStores.deleteManagedDownload(at: target.url)
                    message = ok ? target.title + " · " + L("DeleteFile") : L("LocationChangeFailed")
                    if ok { storageRevision += 1 }
                }
            }
            Button(L("Cancel"), role: .cancel) {
                fileToDelete = nil
            }
        } message: {
            Text(String(format: L("DeleteDownloadMessage"), fileToDelete?.title ?? ""))
        }
    }

    private func cancel() {
        dlog("Stopping subscription transfer")
        transferID = UUID()
        task?.cancel()
        task = nil
        progress = nil
    }

    private func add() {
        dlog("Adding subscription")
        guard task == nil else { return }
        guard let url = WallpaperSource.https(address.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            message = L("SourceError")
            return
        }
        refresh(url)
    }

    private func refresh(_ url: URL) {
        dlog("Refreshing subscription on request")
        message = ""
        savedURL = nil
        task = Task {
            defer { if !Task.isCancelled { task = nil } }
            do {
                let result = try await WallpaperSource.load(url)
                try Task.checkCancellation()
                guard store.update(result.url, with: result) else {
                    message = L("SourceSaveError")
                    return
                }
                selected = result.url
                address = ""
                query = ""
            } catch {
                if Task.isCancelled { return }
                if url == CuratedCatalog.snapshotURL, let fallback = CuratedCatalog.offlineSnapshot {
                    dlog("Curated feed remote load failed; falling back to bundled offline snapshot")
                    guard store.update(fallback.url, with: fallback) else {
                        message = L("SourceSaveError")
                        return
                    }
                    selected = fallback.url
                    address = ""
                    query = ""
                    message = L("SourceError")
                } else {
                    message = L("SourceError")
                }
            }
        }
    }

    private func save(_ item: WallpaperSource.Item, _ variant: WallpaperSource.Variant) {
        dlog("Importing a subscription item")
        let library = LibraryStore.shared
        let full = String(format: L("LibraryFullSkipped"), library.maxItems, 1)
        guard library.count < library.maxItems else { message = full; return }
        message = ""
        savedURL = nil
        let token = UUID()
        transferID = token
        task = Task {
            defer { if !Task.isCancelled { task = nil; progress = nil; transferID = UUID() } }
            do {
                let url: URL
                if item.type == "web" {
                    url = variant.url
                } else {
                    url = try await SourceTransfer.download(
                        variant.url,
                        type: item.type,
                        mirrors: item.mirrors ?? [],
                        expectedSHA256: item.sha256
                    ) { value in
                        Task { @MainActor in
                            if token == transferID { progress = value }
                        }
                    }
                }
                try Task.checkCancellation()
                if url.isFileURL { MediaAccess.saveURLBookmark(for: url) }
                if library.add(url: url, contentType: item.type) {
                    savedURL = variant.url
                    storageRevision += 1
                    message = item.title + " · " + L("Downloaded")
                } else { message = full }
            } catch {
                if !Task.isCancelled { message = L("DownloadFailed") }
            }
        }
    }

    private func apply(_ fileURL: URL, type: String) {
        guard let screen = displays.selectedScreen else { return }
        if let leader = settings.activeLeaderID(forScreenID: screen.dv_displayUUID) {
            message = String(format: L("FollowingScreen"),
                             displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        MediaAccess.saveURLBookmark(for: fileURL)
        _ = WallpaperApplier.apply(LibraryItem(url: fileURL, contentType: type), to: screen)
        message = L("SceneApplied")
    }
}

private struct SubscriptionRow: View {
    let item: WallpaperSource.Item
    let savedURL: URL?
    let onPreview: (WallpaperSource.Variant, URL?) -> Void
    let onSave: (WallpaperSource.Variant) -> Void
    let onApply: (URL) -> Void
    let onDelete: (URL) -> Void
    @State private var choice = 0
    @State private var thumbnail: NSImage?
    @Environment(\.theme) private var theme

    var body: some View {
        let variant = item.variants.indices.contains(choice) ? item.variants[choice] : item.variants[0]
        let localFile = (item.type != "web") ? CuratedCatalog.existingLocalFile(for: variant.url) : nil
        let isDownloaded = localFile != nil
        let hasPartial = !isDownloaded && item.type != "web" && SourceTransfer.hasPartialDownload(for: variant.url)

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.controlBackground)
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: item.type == "web" ? "globe" : item.type == "video" ? "film" : "photo")
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .frame(width: 72, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if item.type == "video" {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.86))
                        .shadow(radius: 2)
                }
            }
            .onTapGesture {
                if item.type == "video" { onPreview(variant, localFile) }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: item.title).lineLimit(1).font(.system(size: 13, weight: .semibold))
                    if let res = item.resolution, !res.isEmpty {
                        Text(verbatim: res)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.controlBackground, in: Capsule())
                    }
                }
                Text(verbatim: [item.author, variant.url.host, item.license].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 10) {
                    if let source = item.source { Link(L("SourcePage"), destination: source) }
                    if let license = item.licenseURL { Link(L("LicensePage"), destination: license) }
                }.font(.caption)
            }
            Spacer()
            if item.variants.count > 1 {
                Picker(L("Quality"), selection: $choice) {
                    ForEach(item.variants.indices, id: \.self) { i in
                        Text(verbatim: item.variants[i].label).tag(i)
                    }
                }.labelsHidden().fixedSize().controlSize(.small)
            } else if !variant.label.isEmpty {
                Text(verbatim: variant.label).font(.caption).foregroundStyle(theme.secondaryText)
            }
            if item.type == "video" {
                Button {
                    onPreview(variant, localFile)
                } label: {
                    Image(systemName: "play.circle")
                }
                .controlSize(.small)
                .help(L("PreviewVideo"))
                .accessibilityLabel(L("PreviewVideo"))
            }
            if isDownloaded, let localFile {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([localFile])
                } label: {
                    Image(systemName: "folder")
                }
                .controlSize(.small)
                .help(L("RevealInFinder"))
                .accessibilityLabel(L("RevealInFinder"))

                Button(role: .destructive) {
                    onDelete(localFile)
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
                .help(L("DeleteFile"))
                .accessibilityLabel(L("DeleteFile"))

                Button(L("Apply")) { onApply(localFile) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else {
                Button(hasPartial ? L("ResumeDownload") : (savedURL == variant.url ? L("Downloaded") : L("SaveWallpaper"))) {
                    onSave(variant)
                }
                .controlSize(.small)
                .disabled(savedURL == variant.url)
            }
        }
        .padding(12)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        .task(id: "\(localFile?.path ?? "")|\(item.thumbnail?.absoluteString ?? "")") {
            if let localFile {
                if let cached = ThumbnailGenerator.cachedImageIfAvailable(for: localFile) {
                    thumbnail = cached
                } else {
                    thumbnail = await ThumbnailGenerator.cached(for: localFile, isVideo: item.type == "video")
                }
                return
            }
            if let thumbURL = item.thumbnail {
                if let cached = RemotePreviewCache.cachedImage(for: thumbURL) {
                    thumbnail = cached
                } else {
                    thumbnail = await RemotePreviewCache.loadImage(from: thumbURL)
                }
            }
        }
    }
}
