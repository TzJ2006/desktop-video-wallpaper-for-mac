//
//  DownloadStorageSheet.swift
//  Desktop Video
//
//  托管下载目录管理：下载位置修改/重置、空间占用详情、安全引用清理，
//  以及已下载视频/图片的列表浏览、预览、应用、定位与单文件删除。
//

import AppKit
import SwiftUI

struct DownloadStorageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @ObservedObject private var displays = ScreenObserver.shared
    @ObservedObject private var settings = ScreenSettingsStore.shared

    private enum MediaFilter: String, CaseIterable, Identifiable {
        case all, video, image
        var id: String { rawValue }
    }

    @State private var summary = DownloadStorageManager.StorageSummary.empty
    @State private var items: [DownloadStorageManager.DownloadedItem] = []
    @State private var mediaFilter = MediaFilter.all
    @State private var message = ""
    @State private var isCustomLocation = DownloadStorageManager.isUsingCustomLocation
    @State private var displayPath = DownloadStorageManager.displayPath
    @State private var itemToDelete: DownloadStorageManager.DownloadedItem?
    @State private var previewItem: VideoPreviewItem?

    private var filteredItems: [DownloadStorageManager.DownloadedItem] {
        switch mediaFilter {
        case .all: return items
        case .video: return items.filter { $0.mediaType == "video" }
        case .image: return items.filter { $0.mediaType == "image" }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部标题栏
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("StorageTitle"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(L("StorageSubtitle"))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button(L("Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            // 下载位置卡片
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(L("DownloadLocation"))
                        .font(.system(size: 12, weight: .semibold))
                    Text(L(isCustomLocation ? "LocationCustomBadge" : "LocationDefaultBadge"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isCustomLocation ? theme.accent : theme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isCustomLocation ? AnyShapeStyle(theme.accent.opacity(0.16)) : theme.controlBackground,
                            in: Capsule()
                        )
                    Spacer()
                }
                HStack(spacing: 8) {
                    Image(systemName: "folder")
                        .foregroundStyle(theme.secondaryText)
                    Text(verbatim: displayPath)
                        .font(.system(size: 12).monospaced())
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button(L("ChangeLocation")) { chooseCustomFolder() }
                        .controlSize(.small)
                    if isCustomLocation {
                        Button(L("ResetDefaultLocation")) { resetLocation() }
                            .controlSize(.small)
                    }
                    Button(L("ShowDownloads")) { openDownloadsFolder() }
                        .controlSize(.small)
                }
            }
            .padding(12)
            .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))

            // 空间统计与批量清理
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    compactStat(title: L("StorageTotal"), bytes: summary.totalBytes, emphasize: true)
                    Divider().frame(height: 24)
                    compactStat(title: L("StorageSubscriptions"), bytes: summary.subscriptionBytes)
                    Divider().frame(height: 24)
                    compactStat(title: L("StorageWallhaven"), bytes: summary.wallhavenBytes)
                    Divider().frame(height: 24)
                    compactStat(title: L("StoragePackages"), bytes: summary.packageBytes)
                    Divider().frame(height: 24)
                    compactStat(title: L("StoragePartial"), bytes: summary.resumeBytes)
                }

                Divider()

                HStack(spacing: 10) {
                    Image(systemName: summary.unreferencedCount > 0 ? "trash.circle" : "checkmark.circle")
                        .foregroundStyle(summary.unreferencedCount > 0 ? Color.orange : Color.green)
                    Text(String(format: L("StorageReclaimable"),
                                DownloadStorageManager.formatBytes(summary.unreferencedBytes),
                                summary.unreferencedCount))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                    Spacer()
                    Button(L("StorageClearPartial")) {
                        let result = DownloadStorageManager.clearResumeCache()
                        message = String(format: L("StorageCleanedResult"),
                                         result.removedCount,
                                         DownloadStorageManager.formatBytes(result.freedBytes))
                        refresh()
                    }
                    .controlSize(.small)
                    .disabled(summary.resumeBytes == 0)

                    Button {
                        let result = MediaStores.purgeUnusedManagedDownloads(clearResume: true)
                        message = String(format: L("StorageCleanedResult"),
                                         result.removedCount,
                                         DownloadStorageManager.formatBytes(result.freedBytes))
                        refresh()
                    } label: {
                        Label(L("StorageCleanUnused"), systemImage: "trash")
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(summary.unreferencedCount == 0 || !MediaStores.isLoadedSafely)
                }
            }
            .padding(12)
            .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))

            // 已下载文件列表
            HStack {
                Picker(L("FilterAll"), selection: $mediaFilter) {
                    Text(L("FilterAll")).tag(MediaFilter.all)
                    Text(L("FilterVideos")).tag(MediaFilter.video)
                    Text(L("FilterImages")).tag(MediaFilter.image)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .controlSize(.small)

                Text(verbatim: "\(filteredItems.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.controlBackground, in: Capsule())

                Spacer()

                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(theme.accent)
                        .lineLimit(1)
                }
            }

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 28))
                        .foregroundStyle(theme.secondaryText)
                    Text(L("DownloadedFilesEmpty"))
                        .font(.callout)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredItems) { item in
                            DownloadedFileRow(
                                item: item,
                                onPreview: {
                                    previewItem = VideoPreviewItem(
                                        id: item.id,
                                        title: item.displayName,
                                        subtitle: DownloadStorageManager.formatBytes(item.bytes),
                                        mediaURL: item.url,
                                        thumbnailURL: nil,
                                        license: nil,
                                        sourceURL: nil,
                                        licenseURL: nil,
                                        isDownloaded: true
                                    )
                                },
                                onApply: { apply(item) },
                                onReveal: {
                                    dlog("Revealing downloaded file \(item.url.lastPathComponent)")
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                },
                                onDelete: { itemToDelete = item }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 180, maxHeight: 300)
            }
        }
        .padding(20)
        .frame(width: 600)
        .frame(minHeight: 520)
        .onAppear(perform: refresh)
        .sheet(item: $previewItem) { selected in
            VideoPreviewSheet(
                item: selected,
                primaryActionTitle: L("Apply"),
                onPrimaryAction: {
                    applyURL(selected.mediaURL, mediaType: "video")
                }
            )
        }
        .confirmationDialog(
            L("DeleteDownloadTitle"),
            isPresented: Binding(
                get: { itemToDelete != nil },
                set: { if !$0 { itemToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("DeleteFile"), role: .destructive) {
                if let target = itemToDelete {
                    itemToDelete = nil
                    let ok = MediaStores.deleteManagedDownload(at: target.url)
                    message = ok
                        ? String(format: L("StorageCleanedResult"), 1, DownloadStorageManager.formatBytes(target.bytes))
                        : L("LocationChangeFailed")
                    refresh()
                }
            }
            Button(L("Cancel"), role: .cancel) {
                itemToDelete = nil
            }
        } message: {
            Text(String(format: L("DeleteDownloadMessage"), itemToDelete?.displayName ?? ""))
        }
    }

    private func compactStat(title: String, bytes: Int64, emphasize: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
            Text(verbatim: DownloadStorageManager.formatBytes(bytes))
                .font(.system(size: emphasize ? 13 : 12, weight: emphasize ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(emphasize ? theme.primaryText : theme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chooseCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = DownloadStorageManager.customDownloadsRoot ?? DownloadStorageManager.defaultDownloadsRoot
        panel.prompt = L("ChangeLocation")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try DownloadStorageManager.setCustomDownloadsRoot(folder)
            message = L("LocationChanged")
            refresh()
        } catch {
            errorLog("Failed setting custom downloads folder: \(error.localizedDescription)")
            message = L("LocationChangeFailed")
        }
    }

    private func resetLocation() {
        DownloadStorageManager.resetDownloadsRootToDefault()
        message = L("LocationChanged")
        refresh()
    }

    private func openDownloadsFolder() {
        guard let root = DownloadStorageManager.downloadsRoot else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
    }

    private func apply(_ item: DownloadStorageManager.DownloadedItem) {
        applyURL(item.url, mediaType: item.mediaType)
    }

    private func applyURL(_ url: URL, mediaType: String) {
        guard let screen = displays.selectedScreen else { return }
        if let leader = settings.activeLeaderID(forScreenID: screen.dv_displayUUID) {
            message = String(format: L("FollowingScreen"),
                             displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        MediaAccess.saveURLBookmark(for: url)
        _ = LibraryStore.shared.add(url: url, contentType: mediaType)
        _ = WallpaperApplier.apply(LibraryItem(url: url, contentType: mediaType), to: screen)
        message = L("SceneApplied")
        refresh()
    }

    private func refresh() {
        dlog("Refreshing download storage summary and file list")
        isCustomLocation = DownloadStorageManager.isUsingCustomLocation
        displayPath = DownloadStorageManager.displayPath
        summary = MediaStores.inspectManagedDownloads()
        items = MediaStores.listManagedDownloads()
    }
}

private struct DownloadedFileRow: View {
    let item: DownloadStorageManager.DownloadedItem
    let onPreview: () -> Void
    let onApply: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: NSImage?
    @Environment(\.theme) private var theme

    private var statusBadge: (text: String, color: Color) {
        if item.isActiveOnScreen {
            return (L("StatusInUse"), theme.accent)
        } else if item.isInLibrary {
            return (L("StatusInLibrary"), .green)
        } else {
            return (L("StatusUnused"), .orange)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.controlBackground)
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: item.mediaType == "video" ? "film" : "photo")
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .frame(width: 64, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                if item.mediaType == "video" {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.88))
                        .shadow(radius: 2)
                }
            }
            .onTapGesture {
                if item.mediaType == "video" { onPreview() }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(verbatim: DownloadStorageManager.formatBytes(item.bytes))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                    Text(verbatim: item.category == .wallhaven ? "Wallhaven" : L("Subscriptions"))
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                    Text(statusBadge.text)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(statusBadge.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(statusBadge.color.opacity(0.14), in: Capsule())
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if item.mediaType == "video" {
                    Button(action: onPreview) {
                        Image(systemName: "play.circle")
                    }
                    .controlSize(.small)
                    .help(L("PreviewVideo"))
                    .accessibilityLabel(L("PreviewVideo"))
                }
                Button(L("Apply"), action: onApply)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(action: onReveal) {
                    Image(systemName: "folder")
                }
                .controlSize(.small)
                .help(L("RevealInFinder"))
                .accessibilityLabel(L("RevealInFinder"))
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
                .help(L("DeleteFile"))
                .accessibilityLabel(L("DeleteFile"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .dvGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: item.url) {
            if let hit = ThumbnailGenerator.cachedImageIfAvailable(for: item.url) {
                thumbnail = hit
                return
            }
            thumbnail = await ThumbnailGenerator.cached(for: item.url, isVideo: item.mediaType == "video")
        }
    }
}
