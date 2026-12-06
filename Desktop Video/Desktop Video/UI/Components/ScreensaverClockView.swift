import SwiftUI
import AppKit

/// 屏保时钟的高光文字层（无模糊，纯装饰）。时钟遮罩由 ScreensaverClockMask 直接用 Core Graphics 绘制，
/// 本视图只负责叠加在模糊层之上的文字。
/// 每秒重绘一次：只保留一层阴影，并先合成为一组再投影，避免每秒对三层大半径阴影重复栅格化。
struct ScreensaverClockHighlight: View {
    var dateText: String
    var timeText: String

    var body: some View {
        VStack(spacing: 8) {
            Text(timeText)
                .font(.system(size: 96, weight: .regular, design: .rounded).monospacedDigit())
            Text(dateText)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .compositingGroup()
        .shadow(color: .black.opacity(0.6), radius: 6, x: 0, y: 3)
        .environment(\.colorScheme, .dark)
    }
}

/// 屏保时钟模糊层的文字遮罩（与 ScreensaverClockHighlight 使用相同字体与排版）。
@MainActor
enum ScreensaverClockMask {
    /// 时钟遮罩使用的字体与段落样式（与 ScreensaverClockHighlight 一致），只创建一次。
    private static let timeFont: NSFont = {
        let base = NSFont.monospacedDigitSystemFont(ofSize: 96, weight: .regular)
        if let desc = base.fontDescriptor.withDesign(.rounded) {
            return NSFont(descriptor: desc, size: 96) ?? base
        }
        return base
    }()
    private static let dateFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 28, weight: .semibold)
        if let desc = base.fontDescriptor.withDesign(.rounded) {
            return NSFont(descriptor: desc, size: 28) ?? base
        }
        return base
    }()
    private static let paragraph: NSParagraphStyle = {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        return para
    }()

    /// Renders clock text into a CGImage for use as a CALayer mask on the blur view.
    /// Uses NSAttributedString drawing instead of SwiftUI snapshot because NSHostingView
    /// renders via CALayer, making cacheDisplay produce a blank bitmap.
    /// 直接绘制到带 alpha 的 CGContext 并 makeImage()，不再经 NSImage → TIFF → NSBitmapImageRep 往返。
    static func render(dateText: String, timeText: String, size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.timeFont, .foregroundColor: NSColor.white, .paragraphStyle: Self.paragraph
        ]
        let dateAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.dateFont, .foregroundColor: NSColor.white, .paragraphStyle: Self.paragraph
        ]

        let timeTextSize = (timeText as NSString).boundingRect(
            with: CGSize(width: size.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: timeAttrs
        ).size
        let dateTextSize = (dateText as NSString).boundingRect(
            with: CGSize(width: size.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: dateAttrs
        ).size

        let spacing: CGFloat = 8
        let totalH = timeTextSize.height + spacing + dateTextSize.height

        // 以所有屏幕中最大的 backing scale 渲染，保证 Retina 屏上遮罩清晰
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let pixelWidth = Int(ceil(size.width * scale))
        let pixelHeight = Int(ceil(size.height * scale))
        guard pixelWidth > 0, pixelHeight > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.scaleBy(x: scale, y: scale)

        // Non-flipped coordinates: y=0 at bottom, time on top, date below
        let centerY = size.height / 2
        let timeY = centerY + totalH / 2 - timeTextSize.height
        let dateY = centerY - totalH / 2

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        (timeText as NSString).draw(
            in: CGRect(x: 0, y: timeY, width: size.width, height: timeTextSize.height),
            withAttributes: timeAttrs
        )
        (dateText as NSString).draw(
            in: CGRect(x: 0, y: dateY, width: size.width, height: dateTextSize.height),
            withAttributes: dateAttrs
        )
        NSGraphicsContext.restoreGraphicsState()

        return context.makeImage()
    }
}
