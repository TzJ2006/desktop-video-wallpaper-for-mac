import AppKit
import CoreGraphics

/// 几何遮挡判断：补充 `NSWindow.occlusionState`。
///
/// 窗口服务器只把**完全不透明**的窗口算作遮挡：毛玻璃（behind-window 材质）窗口、半透明背景窗口、
/// alpha 小于 1 的窗口盖住检测 overlay 时，`occlusionState` 仍然是可见，自动暂停因此不触发。
/// 这里读取当前屏幕上普通层窗口的位置（只需要 bounds / layer / alpha，不需要屏幕录制权限），
/// 判断它们是否合起来盖住了检测区域。
enum WindowCoverage {
  /// 参与判断的窗口最低 alpha（淡入淡出中或几乎透明的窗口不算）
  static let minimumAlpha: Double = 0.5

  /// `covers` 的并集是否完全盖住 `target`（同一坐标系）。空的 `target` 视为未被遮挡。
  static func isCovered(_ target: CGRect, by covers: [CGRect]) -> Bool {
    guard !target.isEmpty else { return false }
    var remaining = [target]
    for cover in covers {
      guard !remaining.isEmpty else { return true }
      var next: [CGRect] = []
      for rect in remaining { next.append(contentsOf: subtract(cover, from: rect)) }
      remaining = next
    }
    return remaining.isEmpty
  }

  /// `rect` 去掉 `cover` 之后剩下的部分（至多 4 个互不重叠的矩形）。
  static func subtract(_ cover: CGRect, from rect: CGRect) -> [CGRect] {
    let hit = rect.intersection(cover)
    guard !hit.isNull, !hit.isEmpty else { return [rect] }
    var pieces: [CGRect] = []
    if hit.minY > rect.minY {
      pieces.append(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: hit.minY - rect.minY))
    }
    if hit.maxY < rect.maxY {
      pieces.append(CGRect(x: rect.minX, y: hit.maxY, width: rect.width, height: rect.maxY - hit.maxY))
    }
    if hit.minX > rect.minX {
      pieces.append(CGRect(x: rect.minX, y: hit.minY, width: hit.minX - rect.minX, height: hit.height))
    }
    if hit.maxX < rect.maxX {
      pieces.append(CGRect(x: hit.maxX, y: hit.minY, width: rect.maxX - hit.maxX, height: hit.height))
    }
    return pieces
  }

  /// AppKit 全局坐标（左下原点）转为 CoreGraphics 全局坐标（主屏左上原点）。
  static func cgRect(fromAppKit rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
  }

  /// 当前空间里显示着的普通层（layer 0）窗口的 bounds（CoreGraphics 全局坐标）。
  /// 只取普通层：桌面层（壁纸 / 检测 overlay / 桌面图标）在其下；Dock、菜单栏、各类浮动辅助窗口
  /// （常见全屏透明的工具窗口）在其上，都不算遮挡。
  static func onScreenNormalWindowBounds() -> [CGRect] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
    return list.compactMap { info in
      guard (info[kCGWindowLayer as String] as? Int) == 0,
            (info[kCGWindowAlpha as String] as? Double ?? 1) >= minimumAlpha,
            let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
            !bounds.isEmpty else { return nil }
      return bounds
    }
  }
}
