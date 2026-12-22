//
//  VideoPreviewSheet.swift
//  Desktop Video
//
//  探索页视频预览支持：
//  - RemotePreviewCache：内存缓存 + 并发去重，加载 HTTPS 缩略图，最后一个使用者离开时取消请求。
//  - VideoPreviewSheet：支持本地已下载视频或轻量 HTTPS 流式循环预览，自动限制缓冲且不阻止休眠。
//

import AppKit
import AVFoundation
import AVKit
import SwiftUI

// MARK: - 远程缩略图与首帧内存缓存

@MainActor
final class RemotePreviewCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()
    private struct Request {
        let task: Task<NSImage?, Never>
        var consumers: Set<UUID> = []
    }

    private static var inflight: [URL: Request] = [:]

    static func cachedImage(for url: URL) -> NSImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    static func loadImage(from url: URL) async -> NSImage? {
        guard !Task.isCancelled, WallpaperSource.https(url.absoluteString) != nil else { return nil }
        if let cached = cachedImage(for: url) { return cached }
        let consumer = UUID()
        if inflight[url] == nil {
            let task = Task<NSImage?, Never> {
                do {
                    let config = URLSessionConfiguration.ephemeral
                    config.timeoutIntervalForResource = 20
                    let cg = try await SourceTransfer.previewImage(url, configuration: config)
                    try Task.checkCancellation()
                    let image = NSImage(cgImage: cg, size: .zero)
                    cache.setObject(image, forKey: url.absoluteString as NSString, cost: cg.bytesPerRow * cg.height)
                    return image
                } catch {
                    if !Task.isCancelled { dlog("Preview failed for \(url.host ?? ""): \(error)") }
                    return nil
                }
            }
            inflight[url] = Request(task: task)
        }
        guard let task = inflight[url]?.task else { return nil }
        inflight[url]?.consumers.insert(consumer)
        defer { release(url, consumer) }
        return await withTaskCancellationHandler {
            let result = await task.value
            return Task.isCancelled ? nil : result
        } onCancel: {
            Task { @MainActor in release(url, consumer) }
        }
    }

    private static func release(_ url: URL, _ consumer: UUID) {
        guard inflight[url]?.consumers.remove(consumer) != nil,
              inflight[url]?.consumers.isEmpty == true else { return }
        dlog("Released last preview consumer for \(url.host ?? "")")
        inflight.removeValue(forKey: url)?.task.cancel()
    }
}

// MARK: - 预览项模型

struct VideoPreviewItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let mediaURL: URL
    let thumbnailURL: URL?
    let license: String?
    let sourceURL: URL?
    let licenseURL: URL?
    let isDownloaded: Bool
}

// MARK: - 视频预览弹层

struct VideoPreviewSheet: View {
    let item: VideoPreviewItem
    var primaryActionTitle: String? = nil
    var onPrimaryAction: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @State private var player: AVPlayer?
    @State private var poster: NSImage?
    @State private var isReady = false
    @State private var isPlaying = true
    @State private var isMuted = true
    @State private var didFail = false
    @State private var statusObservation: NSKeyValueObservation?
    @State private var endObserver: NSObjectProtocol?
    @State private var posterTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button(L("Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            ZStack {
                Color.black

                if let poster {
                    Image(nsImage: poster)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let player, isReady {
                    PreviewPlayerRepresentable(player: player)
                }

                if !isReady && !didFail {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.regular)
                        Text(L("VideoPreviewLoading"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if didFail {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 22))
                            .foregroundStyle(.orange)
                        Text(L("VideoPreviewFailed"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.9))
                        Button(L("Retry")) { startPreview() }
                            .controlSize(.small)
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // 底部悬浮控制条
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Button {
                            togglePlay()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .disabled(!isReady)
                        .help(L(isPlaying ? "Pause" : "Play"))

                        Button {
                            toggleMute()
                        } label: {
                            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .help(L(isMuted ? "Unmute" : "Mute"))

                        Spacer()

                        Text(L(item.isDownloaded ? "VideoPreviewLocalHint" : "VideoPreviewStreamingHint"))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.72)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    if let license = item.license, !license.isEmpty {
                        Text(verbatim: license)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.controlBackground, in: Capsule())
                    }
                    if let sourceURL = item.sourceURL {
                        Link(L("SourcePage") + " ↗", destination: sourceURL)
                            .font(.caption)
                    }
                    if let licenseURL = item.licenseURL {
                        Link(L("LicensePage") + " ↗", destination: licenseURL)
                            .font(.caption)
                    }
                }
                Spacer()
                if let primaryActionTitle, let onPrimaryAction {
                    Button(primaryActionTitle) {
                        onPrimaryAction()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            loadPoster()
            startPreview()
        }
        .onDisappear {
            teardown()
        }
    }

    private func loadPoster() {
        posterTask?.cancel()
        if item.mediaURL.isFileURL {
            if let cached = ThumbnailGenerator.cachedImageIfAvailable(for: item.mediaURL) {
                poster = cached
                return
            }
        } else if let thumbURL = item.thumbnailURL, let cached = RemotePreviewCache.cachedImage(for: thumbURL) {
            poster = cached
            return
        }
        posterTask = Task {
            if item.mediaURL.isFileURL {
                let image = await ThumbnailGenerator.cached(for: item.mediaURL, isVideo: true)
                if !Task.isCancelled, let image { poster = image }
                return
            }
            if let thumbURL = item.thumbnailURL,
               let image = await RemotePreviewCache.loadImage(from: thumbURL) {
                if !Task.isCancelled { poster = image }
                return
            }

        }
    }

    private func startPreview() {
        teardownPlayerOnly()
        isReady = false
        didFail = false
        isPlaying = true

        guard item.mediaURL.isFileURL || WallpaperSource.https(item.mediaURL.absoluteString) != nil else {
            errorLog("VideoPreviewSheet: rejected non-HTTPS remote preview URL")
            didFail = true
            return
        }

        dlog("VideoPreviewSheet: starting preview for '\(item.title)' (local=\(item.mediaURL.isFileURL))")
        let asset = AVURLAsset(url: item.mediaURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 4.0
        playerItem.canUseNetworkResourcesForLiveStreamingWhilePaused = false

        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.isMuted = isMuted
        newPlayer.preventsDisplaySleepDuringVideoPlayback = false
        newPlayer.allowsExternalPlayback = false
        self.player = newPlayer

        statusObservation = playerItem.observe(\.status, options: [.initial, .new]) { observedItem, _ in
            let currentStatus = observedItem.status
            let errMsg = observedItem.error?.localizedDescription
            Task { @MainActor in
                guard player === newPlayer else { return }
                switch currentStatus {
                case .readyToPlay:
                    isReady = true
                    didFail = false
                    if isPlaying { newPlayer.play() }
                case .failed:
                    errorLog("VideoPreviewSheet: preview failed for '\(item.title)': \(errMsg ?? "unknown")")
                    didFail = true
                    isReady = false
                default:
                    break
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { _ in
            Task { @MainActor in
                guard player === newPlayer, isPlaying else { return }
                newPlayer.seek(to: .zero)
                newPlayer.play()
            }
        }
    }

    private func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        dlog("VideoPreviewSheet: togglePlay isPlaying=\(isPlaying)")
    }

    private func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
        dlog("VideoPreviewSheet: toggleMute isMuted=\(isMuted)")
    }

    private func teardownPlayerOnly() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func teardown() {
        posterTask?.cancel()
        posterTask = nil
        teardownPlayerOnly()
        dlog("VideoPreviewSheet: torn down preview for '\(item.title)'")
    }
}

private struct PreviewPlayerRepresentable: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.updatesNowPlayingInfoCenter = false
        view.allowsVideoFrameAnalysis = false
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}
