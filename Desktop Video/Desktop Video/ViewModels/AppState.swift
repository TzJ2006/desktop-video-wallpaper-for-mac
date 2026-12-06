//
//  AppState.swift
//  Desktop Video
//
//  Created by 汤子嘉 on 7/1/25.
//

import Foundation
import Combine

// MARK: - Global Application State
class AppState: ObservableObject {
    static let shared = AppState()

    /// Global mute switch shared across all players and UI bindings
    @Published var isGlobalMuted: Bool {
        didSet {
            guard oldValue != isGlobalMuted else { return }
            dlog("AppState.isGlobalMuted updated to \(isGlobalMuted)")
            UserDefaults.standard.set(isGlobalMuted, forKey: globalMuteKey)
            let enabled = isGlobalMuted
            Task { @MainActor in
                if enabled {
                    SharedWallpaperWindowManager.shared.muteAllScreens()
                } else {
                    SharedWallpaperWindowManager.shared.restoreAllScreens()
                }
                NotificationCenter.default.post(
                    name: .wallpaperContentDidChange,
                    object: nil
                )
            }
        }
    }

    // MARK: Playback Mode
    /// 播放模式（三种）。原始值沿用旧版编号以兼容已保存的设置：
    /// 旧的 2（省电）/ 3（省电+）已在启动时一次性迁移为「自动」（见 `migrateLegacyPlaybackMode`）。
    enum PlaybackMode: Int, CaseIterable, Identifiable {
        case alwaysPlay = 0      // 总是播放
        case automatic  = 1      // 自动（被遮挡时暂停）
        case stationary = 4      // 静止（始终暂停）

        var id: Int { rawValue }

        var description: String {
            switch self {
            case .alwaysPlay: return L("PlaybackAlways")
            case .automatic:  return L("PlaybackAuto")
            case .stationary: return L("PlaybackStatic")
            }
        }

        /// Detailed description for UI display
        var detail: String {
            switch self {
            case .alwaysPlay: return L("PlaybackAlwaysDesc")
            case .automatic:  return L("PlaybackAutoDesc")
            case .stationary: return L("PlaybackStaticDesc")
            }
        }
    }

    /// 旧版「省电」「省电+」模式的原始值（仅用于迁移）。
    private static let legacyPowerSaveRaw = 2
    private static let legacyPowerSavePlusRaw = 3

    /// 用户选定的播放模式（默认 automatic）；写入 UserDefaults 以便持久化
    @Published var playbackMode: PlaybackMode {
        didSet {
            guard oldValue != playbackMode else { return }
            UserDefaults.standard.set(playbackMode.rawValue, forKey: "playbackMode")
            // 全局模式只作为每屏模式的继承默认值；变化后逐屏重新评估播放策略（单一决策点在 SharedWallpaperWindowManager）
            Task { @MainActor in
                SharedWallpaperWindowManager.shared.applyPlaybackPolicyToAllScreens()
            }
        }
    }

    /// 「自动」模式下：任一屏幕被遮挡时暂停所有屏幕（取代旧版「省电+」）。默认关闭。
    @Published var pauseAllWhenAnyScreenCovered: Bool {
        didSet {
            guard oldValue != pauseAllWhenAnyScreenCovered else { return }
            UserDefaults.standard.set(pauseAllWhenAnyScreenCovered, forKey: Self.pauseAllWhenAnyScreenCoveredKey)
            // 与切换播放模式相同：逐屏重新评估播放策略
            Task { @MainActor in
                SharedWallpaperWindowManager.shared.applyPlaybackPolicyToAllScreens()
            }
        }
    }

    /// 空闲暂停灵敏度 (0~100)，写入 UserDefaults 以便持久化
    @Published var idlePauseSensitivity: Double {
        didSet {
            // 限制在 0...100（在自身 didSet 内赋值不会再次触发观察者）
            let clamped = min(max(idlePauseSensitivity, 0), 100)
            if clamped != idlePauseSensitivity {
                idlePauseSensitivity = clamped
            }
            guard oldValue != idlePauseSensitivity else { return }
            UserDefaults.standard.set(idlePauseSensitivity, forKey: idlePauseSensitivityKey)
            // 灵敏度决定遮挡检测 overlay 的尺寸：立即按新值重设（遮挡变化会经通知重新评估播放）
            Task { @MainActor in
                SharedWallpaperWindowManager.shared.refreshOverlayFrames()
            }
        }
    }

    // MARK: - 自动连播（幻灯片）
    // 以下全局值现在只作为每屏设置的继承默认值（ScreenConfig 中对应字段为 nil 的屏幕使用它们），
    // 界面不再写入；每屏设置见 ScreenSettingsStore。变化时让连播控制器逐屏重新同步。

    /// 是否开启自动连播
    @Published var slideshowEnabled: Bool {
        didSet {
            guard oldValue != slideshowEnabled else { return }
            UserDefaults.standard.set(slideshowEnabled, forKey: slideshowEnabledKey)
            Task { @MainActor in SlideshowController.shared.apply() }
        }
    }

    /// 连播顺序：true = 随机，false = 顺序
    @Published var slideshowRandom: Bool {
        didSet {
            guard oldValue != slideshowRandom else { return }
            UserDefaults.standard.set(slideshowRandom, forKey: slideshowRandomKey)
            Task { @MainActor in SlideshowController.shared.apply() }
        }
    }

    /// 播放到列表末尾后是否循环
    @Published var slideshowLoop: Bool {
        didSet {
            guard oldValue != slideshowLoop else { return }
            UserDefaults.standard.set(slideshowLoop, forKey: slideshowLoopKey)
            Task { @MainActor in SlideshowController.shared.apply() }
        }
    }

    /// 图片停留时长（秒），到点切换下一项
    @Published var slideshowImageInterval: Double {
        didSet {
            guard oldValue != slideshowImageInterval else { return }
            UserDefaults.standard.set(slideshowImageInterval, forKey: slideshowImageIntervalKey)
            Task { @MainActor in SlideshowController.shared.apply() }
        }
    }

    /// 旧版连播来源：从壁纸库中选哪些条目参与连播（网页条目永不参与）。
    /// 现在只用于首次运行时从旧的全局连播一次性填充每屏队列（QueueStore）。
    enum SlideshowSource: String {
        case all
        case videos
        case images

        /// 该壁纸库条目是否属于此来源（网页一律不属于）
        func includes(_ item: some WallpaperMediaRef) -> Bool {
            switch self {
            case .all:    return !item.isWeb
            case .videos: return item.isVideo
            case .images: return !item.isWeb && !item.isVideo
            }
        }
    }

    /// 旧版连播来源（默认全部）
    @Published var slideshowSource: SlideshowSource {
        didSet {
            guard oldValue != slideshowSource else { return }
            UserDefaults.standard.set(slideshowSource.rawValue, forKey: slideshowSourceKey)
        }
    }

    // MARK: - 壁纸库排序

    enum LibrarySortOrder: Int, CaseIterable, Identifiable {
        case nameAsc = 0
        case nameDesc = 1
        case recentAdd = 2
        case recentUse = 3

        var id: Int { rawValue }

        var description: String {
            switch self {
            case .nameAsc:    return L("LibrarySortNameAsc")
            case .nameDesc:   return L("LibrarySortNameDesc")
            case .recentAdd:  return L("LibrarySortRecentAdd")
            case .recentUse:  return L("LibrarySortRecentUse")
            }
        }
    }

    /// 壁纸画廊排序方式
    @Published var librarySortOrder: LibrarySortOrder {
        didSet {
            guard oldValue != librarySortOrder else { return }
            UserDefaults.standard.set(librarySortOrder.rawValue, forKey: librarySortOrderKey)
        }
    }

    private static let pauseAllWhenAnyScreenCoveredKey = "pauseAllWhenAnyScreenCovered"
    private let idlePauseSensitivityKey = "idlePauseSensitivity"
    private let globalMuteKey = "globalMute"
    private let slideshowEnabledKey = "slideshowEnabled"
    private let slideshowRandomKey = "slideshowRandom"
    private let slideshowLoopKey = "slideshowLoop"
    private let slideshowImageIntervalKey = "slideshowImageInterval"
    private let slideshowSourceKey = "slideshowSource"
    private let librarySortOrderKey = "librarySortOrder"
    private var userDefaultsCancellable: AnyCancellable?

    // MARK: - 默认值与功耗状态

    /// 设置项默认值的唯一注册点。必须在首次读取这些键之前调用（AppState.init 与
    /// AppDelegate.applicationWillFinishLaunching 都会调用；register 本身可重复调用）。
    /// - 播放模式默认「自动」、屏保延迟默认 5 分钟，与界面展示及「恢复默认」一致。
    /// - 以前未注册时 integer/double 读到 0：播放模式被当成「总是播放」，屏保延迟被当成 1 分钟。
    static func registerDefaults() {
        dlog("AppState.registerDefaults")
        UserDefaults.standard.register(defaults: [
            "idlePauseSensitivity": 50.0,
            "playbackMode": PlaybackMode.automatic.rawValue,
            "pauseAllWhenAnyScreenCovered": false,
            "librarySortOrder": LibrarySortOrder.recentAdd.rawValue,
            "slideshowEnabled": false,
            "slideshowRandom": false,
            "slideshowLoop": true,
            "slideshowImageInterval": 60.0,
            "slideshowSource": SlideshowSource.all.rawValue,
            "screensaverEnabled": false,
            "screensaverDelayMinutes": 5.0,
        ])
    }

    /// 系统是否处于受限功耗状态：低电量模式，或热状态达到 serious / critical。
    /// 「自动」模式在受限时按「任一屏幕被遮挡即全部暂停」处理。
    static var isPowerConstrained: Bool {
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled
            || info.thermalState == .serious || info.thermalState == .critical
    }

    /// 热状态是否为 critical：「自动」模式此时暂停所有壁纸播放，直到降温。
    static var isThermalCritical: Bool {
        ProcessInfo.processInfo.thermalState == .critical
    }

    private init() {
        Self.registerDefaults()
        Self.migrateLegacyPlaybackMode()
        let raw = UserDefaults.standard.object(forKey: "playbackMode") as? Int
        self.playbackMode = raw.flatMap(PlaybackMode.init(rawValue:)) ?? .automatic
        self.pauseAllWhenAnyScreenCovered =
            UserDefaults.standard.object(forKey: Self.pauseAllWhenAnyScreenCoveredKey) as? Bool ?? false
        let sensitivity = UserDefaults.standard.object(forKey: idlePauseSensitivityKey) as? Double ?? 50.0
        self.idlePauseSensitivity = min(max(sensitivity, 0), 100)
        self.isGlobalMuted = UserDefaults.standard.object(forKey: globalMuteKey) as? Bool ?? false
        self.slideshowEnabled = UserDefaults.standard.object(forKey: slideshowEnabledKey) as? Bool ?? false
        self.slideshowRandom = UserDefaults.standard.object(forKey: slideshowRandomKey) as? Bool ?? false
        self.slideshowLoop = UserDefaults.standard.object(forKey: slideshowLoopKey) as? Bool ?? true
        self.slideshowImageInterval = UserDefaults.standard.object(forKey: slideshowImageIntervalKey) as? Double ?? 60.0
        let sourceRaw = UserDefaults.standard.string(forKey: slideshowSourceKey)
        self.slideshowSource = sourceRaw.flatMap(SlideshowSource.init(rawValue:)) ?? .all
        let sortRaw = UserDefaults.standard.object(forKey: librarySortOrderKey) as? Int
        self.librarySortOrder = sortRaw.flatMap(LibrarySortOrder.init(rawValue:)) ?? .recentAdd
        bindUserDefaults()
    }

    /// 一次性迁移旧版五种播放模式：省电 → 自动；省电+ → 自动 + 「任一遮挡暂停全部」。
    /// 迁移后立即写回新值，因此只会执行一次；其余未知值在读取时回退为「自动」。
    private static func migrateLegacyPlaybackMode() {
        let defaults = UserDefaults.standard
        guard let raw = defaults.object(forKey: "playbackMode") as? Int else { return }
        switch raw {
        case legacyPowerSaveRaw:
            defaults.set(PlaybackMode.automatic.rawValue, forKey: "playbackMode")
            dlog("AppState migrated legacy playback mode powerSave -> automatic")
        case legacyPowerSavePlusRaw:
            defaults.set(PlaybackMode.automatic.rawValue, forKey: "playbackMode")
            defaults.set(true, forKey: pauseAllWhenAnyScreenCoveredKey)
            dlog("AppState migrated legacy playback mode powerSavePlus -> automatic + pause all when any covered")
        default:
            if PlaybackMode(rawValue: raw) == nil {
                // 未知值：写回默认「自动」，避免每次启动都落到回退分支
                defaults.set(PlaybackMode.automatic.rawValue, forKey: "playbackMode")
                errorLog("AppState unknown playback mode \(raw); reset to automatic")
            }
        }
    }

    private func bindUserDefaults() {
        userDefaultsCancellable = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { [weak self] _ -> Bool in
                guard let self else { return false }
                return UserDefaults.standard.object(forKey: self.globalMuteKey) as? Bool ?? false
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] newValue in
                guard let self else { return }
                if self.isGlobalMuted != newValue {
                    dlog("AppState observed external global mute change = \(newValue)")
                    self.isGlobalMuted = newValue
                }
            }
    }
}
