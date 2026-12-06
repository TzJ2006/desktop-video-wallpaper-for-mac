//
//  ScreensaverSettings.swift
//  desktop video
//

import Foundation
import Combine

/// 屏保设置（自动屏保开关、空闲延迟分钟）。
/// 与旧版使用相同的 UserDefaults 键；默认值由 `AppState.registerDefaults()` 注册（关闭、5 分钟）。
/// 设置变化经 didSet 直接通知 `ScreensaverController`，不再监听全局 `UserDefaults.didChangeNotification` 推断变化。
@MainActor
final class ScreensaverSettings: ObservableObject {
    static let shared = ScreensaverSettings()

    static let enabledKey = "screensaverEnabled"
    static let delayMinutesKey = "screensaverDelayMinutes"

    /// 自动屏保开关
    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            dlog("screensaver enabled changed \(oldValue) -> \(isEnabled)")
            ScreensaverController.shared.settingsDidChange(wasEnabled: oldValue)
        }
    }

    /// 空闲多少分钟后进入屏保（界面限制 1–1440；读取时另有至少 1 分钟的兜底）
    @Published var delayMinutes: Double {
        didSet {
            guard delayMinutes != oldValue else { return }
            UserDefaults.standard.set(delayMinutes, forKey: Self.delayMinutesKey)
            dlog("screensaver delayMinutes changed \(oldValue) -> \(delayMinutes)")
            ScreensaverController.shared.settingsDidChange(wasEnabled: isEnabled)
        }
    }

    /// 实际使用的空闲延迟（秒），至少 1 分钟。
    var delaySeconds: TimeInterval {
        TimeInterval(max(delayMinutes, 1) * 60)
    }

    private init() {
        // 首次访问发生在 applicationWillFinishLaunching 注册默认值之后，读到的是已注册的默认值
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        delayMinutes = defaults.double(forKey: Self.delayMinutesKey)
    }
}
