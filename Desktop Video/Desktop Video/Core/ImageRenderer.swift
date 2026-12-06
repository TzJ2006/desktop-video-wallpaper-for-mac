//
//  ImageRenderer.swift
//  Desktop Video
//
//  图片壁纸：在后台线程用 CGImageSource 缩略图 API 直接降采样到屏幕所需像素（动图保留完整 NSImage）。
//  自定义缩放放大超出已解码分辨率时按需以更高分辨率重新解码，只采用最新一次请求的结果。
//

import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class ImageRenderer: WallpaperRenderer {
  let url: URL
  let screenID: String
  private(set) var scale: WallpaperScaleMode
  var volume: Float
  var contentType: SharedWallpaperWindowManager.ContentType { .image }
  var isPlayable: Bool { false }
  var view: NSView { container }

  let imageView: NSImageView
  let container: ScalingContainerView
  private var scope: SecurityScopedAccess?
  /// 用于按需重新解码的信息（动图为 nil）
  private var decodeInfo: (url: URL, decodedMaxPixel: CGFloat, originalSize: CGSize)?
  /// 重新解码请求序号：只有最新一次的结果可以替换图片
  private var redecodeSequence = 0
  private var invalidated = false

  /// - Parameters:
  ///   - readableURL: 实际读取的 URL（重新解码时使用）
  ///   - scope: 已启动的安全作用域（重新解码需要文件访问），渲染器在 invalidate 时释放
  init(
    url: URL, readableURL: URL, scope: SecurityScopedAccess?, decoded: DecodedImage, scale: WallpaperScaleMode,
    volume: Float, frame: CGRect, screenID: String
  ) {
    self.url = url
    self.scope = scope
    self.scale = scale
    self.volume = volume
    self.screenID = screenID
    let image: NSImage
    if let animated = decoded.animatedImage {
      image = animated
    } else if let cgImage = decoded.cgImage {
      image = NSImage(cgImage: cgImage, size: decoded.originalSize)
    } else {
      image = NSImage()
    }
    imageView = NSImageView(frame: frame)
    imageView.image = image
    // 始终等比缩放：适应屏幕时铺满窗口信箱适应；自定义 / 填充时 frame 已按原始宽高比计算，故填满不变形。
    imageView.imageScaling = .scaleProportionallyUpOrDown
    container = ScalingContainerView(content: imageView)
    container.frame = frame
    container.contentSize = decoded.originalSize
    container.scaleMode = scale
    decodeInfo = decoded.animatedImage == nil
      ? (readableURL, decoded.decodedMaxPixel, decoded.originalSize) : nil
  }

  func applyScale(_ scale: WallpaperScaleMode) {
    self.scale = scale
    container.scaleMode = scale
    container.layoutSubtreeIfNeeded()
    if let screen = NSScreen.screen(forUUID: screenID) {
      redecodeIfNeeded(for: screen)
    }
  }

  func applyOutputVolume() {}

  /// 自定义缩放放大到超出已解码分辨率（或屏幕分辨率变化）时，在后台以更高分辨率重新解码并替换图片。
  /// 每次请求有独立序号，只有最新一次的结果会被采用；失败时回滚解码记录，以便之后重试。
  func redecodeIfNeeded(for screen: NSScreen) {
    guard !invalidated, let info = decodeInfo else { return }
    let originalMax = max(info.originalSize.width, info.originalSize.height)
    let params = Self.decodeParams(for: screen, scale: scale)
    let needed = Self.targetDecodePixels(originalSize: info.originalSize, params: params)
    guard needed > info.decodedMaxPixel * 1.1, info.decodedMaxPixel < originalMax else { return }
    dlog("redecode image for \(screen.dv_localizedName): needed=\(needed) decoded=\(info.decodedMaxPixel)")
    redecodeSequence += 1
    let sequence = redecodeSequence
    let previousInfo = info
    let url = info.url
    // 先记录目标，避免拖动滑块时重复发起解码
    decodeInfo = (url, needed, info.originalSize)
    Task { [weak self] in
      let decoded = await Task.detached(priority: .utility) {
        Self.decodeImage(at: url, params: params)
      }.value
      guard let self, !self.invalidated, self.redecodeSequence == sequence else { return }
      guard let decoded, let cgImage = decoded.cgImage else {
        // 重新解码失败：回滚记录为上一次实际解码的分辨率
        dlog("redecode image failed on screen \(self.screenID); rolling back decode info")
        self.decodeInfo = previousInfo
        return
      }
      self.imageView.image = NSImage(cgImage: cgImage, size: decoded.originalSize)
      self.decodeInfo = (url, decoded.decodedMaxPixel, decoded.originalSize)
    }
  }

  func invalidate() {
    guard !invalidated else { return }
    invalidated = true
    redecodeSequence += 1
    container.removeFromSuperview()
    scope?.release()
    scope = nil
    dlog("image renderer invalidated on screen \(screenID)")
  }

  // MARK: - 解码

  /// 图片解码结果（跨线程传递）。
  struct DecodedImage: @unchecked Sendable {
    /// 降采样后的位图（静态图片）
    let cgImage: CGImage?
    /// 动图（GIF / APNG 等）保留完整 NSImage 以便 NSImageView 播放动画
    let animatedImage: NSImage?
    /// 原始像素尺寸（已按 EXIF 方向校正），用于「100% = 原始尺寸」
    let originalSize: CGSize
    /// 实际解码出的最长边像素数
    let decodedMaxPixel: CGFloat

    /// 是否有可显示的图像
    var hasImage: Bool { cgImage != nil || animatedImage != nil }
  }

  /// 图片解码参数（跨线程传递）：屏幕尺寸（点）、缩放因子与缩放方式。
  struct DecodeParams: Sendable {
    let screenSize: CGSize
    let backingScale: CGFloat
    /// 自定义百分比；nil 表示适应屏幕或填充
    let customPercent: Double?
    /// 是否「填充」（等比铺满裁剪）
    let fill: Bool
  }

  /// 按屏幕与缩放模式生成解码参数。
  static func decodeParams(for screen: NSScreen, scale: WallpaperScaleMode) -> DecodeParams {
    var percent: Double?
    if case .custom(let value) = scale { percent = value }
    return DecodeParams(
      screenSize: screen.frame.size, backingScale: screen.backingScaleFactor,
      customPercent: percent, fill: scale == .fill)
  }

  /// 计算图片解码的目标最长边像素：适应屏幕取屏幕最长边 × 缩放因子；
  /// 填充按「铺满屏幕所需的放大倍数（点 / 像素）× 原图最长边 × 缩放因子」；
  /// 自定义缩放按「原始像素尺寸 × 百分比」（100% = 一个原图像素对应一个物理像素，originalSize 已是像素，
  /// 不再乘缩放因子），并不超过原图。
  nonisolated static func targetDecodePixels(originalSize: CGSize, params: DecodeParams) -> CGFloat {
    let originalMax = max(originalSize.width, originalSize.height)
    let screenMaxPoints = max(params.screenSize.width, params.screenSize.height)
    var target: CGFloat
    if let percent = params.customPercent {
      target = originalMax * CGFloat(WallpaperScaleMode.clamp(percent) / 100.0)
    } else if params.fill, originalSize.width > 0, originalSize.height > 0 {
      let fillScale = max(
        params.screenSize.width / originalSize.width, params.screenSize.height / originalSize.height)
      target = originalMax * fillScale * params.backingScale
    } else {
      target = screenMaxPoints * params.backingScale
    }
    target = max(target, 64)
    return originalMax > 0 ? min(target, originalMax) : target
  }

  /// 在后台线程解码图片：静态图用 CGImageSource 缩略图 API 直接降采样到目标像素（不解码整张原图）；
  /// 动图回退为 NSImage 以保留动画。失败返回 nil。
  nonisolated static func decodeImage(at url: URL, params: DecodeParams) -> DecodedImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          CGImageSourceGetCount(source) > 0 else {
      return nil
    }
    let index = CGImageSourceGetPrimaryImageIndex(source)
    let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
    var width = CGFloat((props?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0)
    var height = CGFloat((props?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0)
    // EXIF 方向 5...8 表示旋转 90°，交换宽高
    if let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue, (5...8).contains(orientation) {
      swap(&width, &height)
    }
    let originalSize = CGSize(width: width, height: height)

    // 动图：保留完整 NSImage 以播放动画（与旧行为一致）
    let typeID = CGImageSourceGetType(source) as String?
    let isAnimatedType = typeID.flatMap { UTType($0) }.map {
      $0.conforms(to: .gif) || $0.conforms(to: .png) || $0.conforms(to: .webP)
    } ?? false
    if isAnimatedType && CGImageSourceGetCount(source) > 1 {
      guard let image = NSImage(contentsOf: url) else { return nil }
      let size = originalSize.width > 0 ? originalSize : intrinsicPixelSize(of: image)
      return DecodedImage(
        cgImage: nil, animatedImage: image, originalSize: size,
        decodedMaxPixel: max(size.width, size.height))
    }

    let target = targetDecodePixels(originalSize: originalSize, params: params)
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: Int(target.rounded(.up)),
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
      return nil
    }
    let decodedSize = CGSize(width: cgImage.width, height: cgImage.height)
    return DecodedImage(
      cgImage: cgImage, animatedImage: nil,
      originalSize: originalSize.width > 0 ? originalSize : decodedSize,
      decodedMaxPixel: max(decodedSize.width, decodedSize.height))
  }

  /// 计算图片的原始像素尺寸（取最大分辨率表示），用于自定义缩放的「100% = 原始尺寸」。
  nonisolated static func intrinsicPixelSize(of image: NSImage) -> CGSize {
    var maxWidth = 0
    var maxHeight = 0
    for rep in image.representations {
      maxWidth = max(maxWidth, rep.pixelsWide)
      maxHeight = max(maxHeight, rep.pixelsHigh)
    }
    if maxWidth > 0, maxHeight > 0 {
      return CGSize(width: maxWidth, height: maxHeight)
    }
    return image.size
  }
}
