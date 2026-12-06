//
//  ScalingContainerView.swift
//  Desktop Video
//
//  承载图片 / 视频内容视图，按 WallpaperScaleMode 居中布局：
//  - 适应屏幕：内容视图铺满整个窗口，由 imageScaling / videoGravity 完成等比适应（信箱模式）。
//  - 填充：按原始宽高比等比放大到完全覆盖窗口并居中，超出部分裁剪；视频同时使用 `.resizeAspectFill`。
//  - 自定义：按内容原始像素尺寸 × 百分比居中显示，放大超出屏幕的部分按窗口边缘裁剪。
//    「100%」= 内容的一个像素对应屏幕的一个物理像素：布局时按宿主屏幕的 backingScaleFactor
//    把像素换算为点（Retina 2x 屏上 1920 像素宽的内容占 960 点）。
//

import AppKit
import AVKit

/// 居中缩放容器：随窗口尺寸变化在 `layout()` 中重算子视图 frame，使「适应屏幕 / 自定义缩放」生效。
final class ScalingContainerView: NSView {
    /// 内容原始尺寸，单位为**像素**（图片 CGImageSource 像素尺寸 / 视频 `presentationSize`）。
    /// 自定义缩放据此计算 frame（按 backingScaleFactor 换算为点）；
    /// 未知（如视频尚未就绪）时回退铺满，避免空白闪烁。
    var contentSize: CGSize = .zero {
        didSet {
            guard contentSize != oldValue else { return }
            needsLayout = true
        }
    }

    /// 当前缩放模式。
    var scaleMode: WallpaperScaleMode = .fitToScreen {
        didSet {
            guard scaleMode != oldValue else { return }
            applyVideoGravity()
            needsLayout = true
        }
    }

    /// 被承载的实际内容视图（`NSImageView` 或 `AVPlayerView`）。
    let content: NSView

    init(content: NSView) {
        self.content = content
        super.init(frame: .zero)
        wantsLayer = true
        // 放大超过屏幕时按容器（= 屏幕）边缘裁剪，避免内容溢出。
        clipsToBounds = true
        autoresizingMask = [.width, .height]
        addSubview(content)
        applyVideoGravity()
    }

    /// 视频内容的等比方式：填充用 `.resizeAspectFill`（原始尺寸未知前也能铺满），其余用 `.resizeAspect`。
    private func applyVideoGravity() {
        guard let playerView = content as? AVPlayerView else { return }
        let gravity: AVLayerVideoGravity = scaleMode == .fill ? .resizeAspectFill : .resizeAspect
        if playerView.videoGravity != gravity { playerView.videoGravity = gravity }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        // 内容视图不使用 autoresizingMask，改由这里在窗口尺寸变化时重算居中布局。
        relayoutContent()
    }

    override func layout() {
        super.layout()
        relayoutContent()
    }

    /// 窗口移到缩放因子不同的屏幕（如 Retina ↔ 非 Retina）时，自定义缩放的点尺寸随之变化，需重新布局。
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        dlog("scaling container backing scale changed to \(backingScale)")
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    /// 宿主窗口（即所在屏幕）的缩放因子；尚未加入窗口时取主屏，最后回退 1。
    private var backingScale: CGFloat {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        return scale > 0 ? scale : 1
    }

    private func relayoutContent() {
        content.frame = Self.contentFrame(
            mode: scaleMode, contentSize: contentSize, in: bounds, backingScale: backingScale)
    }

    /// 内容视图在容器 `area` 中的 frame（纯函数，可单元测试）。`contentSize` 为像素，`backingScale` 为屏幕缩放因子。
    nonisolated static func contentFrame(
        mode: WallpaperScaleMode, contentSize: CGSize, in area: CGRect, backingScale: CGFloat
    ) -> CGRect {
        switch mode {
        case .fitToScreen:
            // 铺满窗口，由内容视图自身的等比适应（imageScaling / videoGravity）完成信箱布局。
            return area
        case .fill:
            guard contentSize.width > 0, contentSize.height > 0, area.width > 0, area.height > 0 else {
                // 原始尺寸未知前先铺满（视频由 .resizeAspectFill 裁剪），待 contentSize 就绪后重新布局。
                return area
            }
            // 取能完全覆盖窗口的较大倍数，居中后超出部分由 clipsToBounds 裁剪。
            let scale = max(area.width / contentSize.width, area.height / contentSize.height)
            let width = contentSize.width * scale
            let height = contentSize.height * scale
            return CGRect(
                x: (area.width - width) / 2,
                y: (area.height - height) / 2,
                width: width,
                height: height
            )
        case .custom(let percent):
            guard contentSize.width > 0, contentSize.height > 0 else {
                // 原始尺寸未知前先铺满，待 contentSize 就绪后重新布局。
                return area
            }
            // contentSize 为像素：除以缩放因子得到点，使 100% 时一个内容像素 = 一个物理像素
            let scale = WallpaperScaleMode.clamp(percent) / 100.0 / backingScale
            let width = contentSize.width * scale
            let height = contentSize.height * scale
            return CGRect(
                x: (area.width - width) / 2,
                y: (area.height - height) / 2,
                width: width,
                height: height
            )
        }
    }
}
