//
//  GlassCompat.swift
//  Desktop Video
//
//  Liquid Glass 兼容层（自动「兼容模式」）：
//  - macOS 26+：使用原生 `.glassEffect` / `GlassEffectContainer`；
//  - macOS 14/15：退化为系统材质（NSVisualEffectView / SwiftUI Material），
//    裁剪为同一形状并叠加主题 token 的细描边，尽量保持同一观感。
//  全 App 只能通过本文件的 `dvGlass(in:)` / `DVGlassContainer` / `DVVisualEffectBackground`
//  使用玻璃效果，不要直接调用 macOS 26 专属 API。
//
//  开启「减少透明度」时，玻璃退化为不采样背景的纯色表面。
//  窗口失去焦点时保持玻璃不变（曾经为省电在非活跃时改用纯色，但深色外观下界面会突然变黑）。
//

import SwiftUI
import AppKit

extension ThemeManager {
    /// 当前系统是否支持原生 Liquid Glass（macOS 26+）。其余代码读取此标志即可，无需自行判断版本。
    static let supportsLiquidGlass: Bool = {
        if #available(macOS 26, *) { return true }
        return false
    }()
}

/// 玻璃表面的用途：决定旧系统上的退化材质。
enum DVGlassSurface {
    /// 整窗底层：旧系统用窗口后方模糊（NSVisualEffectView）。
    case window
    /// 窗口内的卡片：叠在整窗玻璃之上，旧系统用窗口内材质。
    case card
    /// 独立悬浮窗口（迷你控制器）：旧系统用窗口后方模糊。
    case floating
}

// MARK: - 单个玻璃表面

/// 兼容玻璃修饰器。内容视图的结构身份在活跃 / 非活跃之间保持不变，
/// 切换焦点不会重置子视图状态（输入框、弹出框等）。
private struct DVGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let surface: DVGlassSurface

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.theme) private var theme

    /// 只要未开启「减少透明度」就保持玻璃：窗口失去焦点时外观不变
    /// （原先非活跃时换成纯色，深色外观下整个界面会突然变黑）。
    private var useGlass: Bool { !reduceTransparency }

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .background { flatFill.opacity(useGlass ? 0 : 1) }
                .glassEffect(useGlass ? .regular : .identity, in: shape)
        } else {
            content
                .background { legacyFill }
        }
    }

    /// 「减少透明度」时的纯色表面：不采样背景。
    private var flatFill: some View {
        ZStack {
            if surface != .card {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            }
            if surface != .window {
                shape.fill(theme.cardBackground)
                shape.stroke(theme.cardBorder, lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }

    /// macOS 14/15 退化：系统材质 + 细描边；「减少透明度」时用纯色。
    @ViewBuilder
    private var legacyFill: some View {
        if useGlass {
            ZStack {
                switch surface {
                case .window:
                    // 状态固定为 active：窗口失去焦点时也保持模糊，外观不跳变
                    DVVisualEffectBackground(material: .underWindowBackground, blendingMode: .behindWindow, state: .active)
                        .clipShape(shape)
                case .card:
                    // 叠加与非活跃纯色表面相同的卡片色调，避免窗口焦点切换时卡片明暗跳变。
                    shape.fill(.regularMaterial)
                    shape.fill(theme.cardBackground)
                case .floating:
                    // 窗口后方模糊不一定受 SwiftUI 图层裁剪约束，额外用 maskImage 按形状裁剪；
                    // 非激活面板不会成为 key，状态固定为 active 才能保持模糊。
                    DVVisualEffectBackground(
                        material: .popover, blendingMode: .behindWindow,
                        state: .active, maskShape: AnyShape(shape))
                        .clipShape(shape)
                }
                if surface != .window {
                    shape.stroke(theme.cardBorder, lineWidth: 1)
                }
            }
            .allowsHitTesting(false)
        } else {
            flatFill
        }
    }
}

extension View {
    /// 兼容玻璃表面：macOS 26 原生 Liquid Glass，旧系统退化为系统材质。
    /// 「减少透明度」时自动改用纯色表面。
    func dvGlass<S: Shape>(in shape: S, surface: DVGlassSurface = .card) -> some View {
        modifier(DVGlassModifier(shape: shape, surface: surface))
    }
}

// MARK: - 纯玻璃形状

/// 只有玻璃、没有内容的形状（整窗底层、迷你控制器小球等）。
/// macOS 26 活跃时与原先 `shape.glassEffect(.regular, in: shape)` 完全一致；
/// 旧系统用透明占位承载材质。
struct DVGlassShape<S: Shape>: View {
    let shape: S
    var surface: DVGlassSurface = .card

    var body: some View {
        // 玻璃下方必须是透明占位：若用 `shape` 自身（默认以前景色填充——深色外观下为白色、
        // 浅色外观下为黑色）作为玻璃内容，整块表面会被染成与文字同色的灰雾，文字几乎不可读。
        Color.clear
            .dvGlass(in: shape, surface: surface)
    }
}

// MARK: - 玻璃容器

/// `GlassEffectContainer` 的兼容包装：macOS 26 合并渲染其中的玻璃，旧系统直接透传内容。
struct DVGlassContainer<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer { content }
        } else {
            content
        }
    }
}

// MARK: - NSVisualEffectView 包装

/// NSVisualEffectView 的 SwiftUI 包装，供旧系统的窗口后方模糊使用。
/// 状态跟随窗口活跃状态：非活跃时系统自动停止模糊，「减少透明度」也由系统处理。
struct DVVisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    var state: NSVisualEffectView.State = .followsWindowActiveState
    /// 非矩形表面的形状：用作 `maskImage`，保证窗口后方模糊不溢出圆角 / 圆形之外。
    var maskShape: AnyShape? = nil

    func makeNSView(context: Context) -> DVMaskedVisualEffectView {
        dlog("DVVisualEffectBackground makeNSView material=\(material.rawValue) masked=\(maskShape != nil)")
        let view = DVMaskedVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.maskShape = maskShape
        return view
    }

    func updateNSView(_ nsView: DVMaskedVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.state != state { nsView.state = state }
        nsView.maskShape = maskShape
    }
}

/// 按形状生成 `maskImage` 的 NSVisualEffectView：仅在尺寸变化时重绘遮罩，不做持续工作。
final class DVMaskedVisualEffectView: NSVisualEffectView {
    var maskShape: AnyShape? {
        didSet { maskSize = .zero; needsLayout = true }
    }
    private var maskSize: CGSize = .zero

    override func layout() {
        super.layout()
        guard let maskShape else {
            if maskImage != nil { maskImage = nil }
            return
        }
        let size = bounds.size
        guard size.width > 0, size.height > 0, size != maskSize else { return }
        maskSize = size
        let path = maskShape.path(in: CGRect(origin: .zero, size: size)).cgPath
        // flipped: true 与 SwiftUI 路径的左上角原点一致
        maskImage = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
        dlog("DVMaskedVisualEffectView mask updated size=\(size)")
    }
}
