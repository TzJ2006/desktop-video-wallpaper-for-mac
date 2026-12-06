//
//  WallpaperScaleMode.swift
//  Desktop Video
//
//  壁纸缩放模式：填充屏幕（裁剪）、适应屏幕，或相对内容原始尺寸的自定义百分比（10%–400%）。
//  取代旧版的「填充 / 适应」布尔开关，统一作用于图片、视频与网页壁纸。
//

import CoreGraphics
import Foundation

/// 壁纸的缩放方式。
enum WallpaperScaleMode: Equatable {
    /// 等比缩放使整张内容在屏幕内完整可见（信箱模式），等同旧版「适应屏幕」。
    case fitToScreen
    /// 等比缩放铺满整个屏幕，超出部分裁剪（视频 `.resizeAspectFill`）。从未保存过缩放设置的屏幕默认使用。
    case fill
    /// 相对内容原始像素尺寸按百分比缩放并居中显示，区间 [10, 400]。
    /// 100 = 内容的一个像素对应屏幕的一个物理像素（Retina 屏上按 backingScaleFactor 换算为点，
    /// 见 ScalingContainerView）；网页则为 `pageZoom` 的百分比。
    case custom(percent: Double)

    static let minPercent: Double = 10
    static let maxPercent: Double = 400
    static let defaultPercent: Double = 100

    /// 把百分比夹紧到合法区间 [10, 400]。
    static func clamp(_ percent: Double) -> Double {
        min(max(percent, minPercent), maxPercent)
    }

    /// 是否为自定义缩放（供 UI 切换显示滑块）。
    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

    /// 当前百分比；适应屏幕回退为 100，便于 UI 滑块取初值。
    var percent: Double {
        switch self {
        case .fitToScreen, .fill: return WallpaperScaleMode.defaultPercent
        case .custom(let value):  return WallpaperScaleMode.clamp(value)
        }
    }

    /// 网页 `WKWebView.pageZoom` 系数；适应屏幕 / 填充等价于正常浏览（1.0）。
    var webPageZoom: CGFloat {
        switch self {
        case .fitToScreen, .fill: return 1.0
        case .custom(let value):  return CGFloat(WallpaperScaleMode.clamp(value) / 100.0)
        }
    }
}

// MARK: - Codable（ScreenConfig 中的存储形式）

extension WallpaperScaleMode: Codable {
    private enum CodingKeys: String, CodingKey {
        case mode
        case percent
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fitToScreen:
            try container.encode("fit", forKey: .mode)
        case .fill:
            try container.encode("fill", forKey: .mode)
        case .custom(let value):
            try container.encode("custom", forKey: .mode)
            try container.encode(WallpaperScaleMode.clamp(value), forKey: .percent)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .mode) {
        case "fill":
            self = .fill
        case "custom":
            let value = try container.decodeIfPresent(Double.self, forKey: .percent) ?? WallpaperScaleMode.defaultPercent
            self = .custom(percent: WallpaperScaleMode.clamp(value))
        default:
            self = .fitToScreen
        }
    }
}

// MARK: - 每屏持久化（基于 ScreenConfig）

extension WallpaperScaleMode {
    /// 读取指定屏幕已保存的缩放模式；从未保存过时默认「填充」。
    /// 旧版扁平键的语义（仅有旧 `stretch` → 适应屏幕；没有任何键 → 填充）在迁移为 ScreenConfig 时保留。
    static func persisted(forScreenID uuid: String) -> WallpaperScaleMode {
        ScreenConfigStore.load(uuid)?.scale ?? .fill
    }

    /// 持久化缩放模式到指定屏幕；自定义百分比同时记为「最近使用的百分比」。
    func persist(forScreenID uuid: String) {
        let mode = self
        ScreenConfigStore.update(uuid) { $0.setScale(mode) }
    }
}
