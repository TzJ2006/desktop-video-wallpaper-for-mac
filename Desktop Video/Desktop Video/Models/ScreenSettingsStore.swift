import AppKit
import Combine

/// 某屏生效的播放设置（已解析继承与跟随）。
struct EffectiveScreenSettings: Equatable {
    var playbackMode: AppState.PlaybackMode
    var slideshowEnabled: Bool
    var slideshowRandom: Bool
    var slideshowLoop: Bool
    var slideshowImageInterval: Double
}

/// 每屏播放设置：播放模式、连播开关 / 随机 / 循环 / 图片间隔，以及「跟随另一块屏幕」。
/// 值保存在各屏的 `ScreenConfig` 可选字段中；nil 表示继承 AppState 中旧的全局值（无需数据迁移）。
/// - `ownSettings`：本屏自己保存的值；`effectiveSettings`：跟随的根屏幕接入时取根屏幕的值。
/// - 跟随链解析到根（带环检测）；链上任一屏幕未接入时，链在它之前截断（之前最后一个接入的屏幕为根）。
/// - 设置改变时递增 `revision`（供 SwiftUI 观察）并调用 `onChange`（单例通知连播与管理器）。
/// 逻辑不依赖单例：读写配置、全局默认值、已接入屏幕都可注入，便于单元测试。
@MainActor
final class ScreenSettingsStore: ObservableObject {
    static let shared = ScreenSettingsStore()

    /// 每次设置 / 跟随 / 屏幕拓扑变化时递增，供 SwiftUI 观察
    @Published private(set) var revision: Int = 0

    /// 设置改变的类别（单例据此决定要重新评估什么）
    enum Change {
        case playbackMode
        case slideshow
        case follow
    }

    private let loadConfig: (String) -> ScreenConfig?
    private let updateConfig: (String, (inout ScreenConfig) -> Void) -> Void
    private let globalDefaults: () -> EffectiveScreenSettings
    private let connectedScreenIDs: () -> [String]
    /// 设置改变后的回调（屏幕 UUID、类别）；隔离实例为 nil
    private let onChange: ((String, Change) -> Void)?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        loadConfig = { ScreenConfigStore.load($0) }
        updateConfig = { sid, body in ScreenConfigStore.update(sid, body) }
        globalDefaults = { Self.legacyGlobalSettings(AppState.shared) }
        connectedScreenIDs = { NSScreen.screens.map(\.dv_displayUUID) }
        onChange = { sid, change in Self.propagate(change, forScreenID: sid) }
        // 屏幕增删会改变跟随的解析结果：收敛完成后让界面重新读取
        NotificationCenter.default.publisher(for: SharedWallpaperWindowManager.screensDidReconcileNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.revision += 1 }
            .store(in: &cancellables)
    }

    /// 单元测试用的隔离实例。
    init(
        loadConfig: @escaping (String) -> ScreenConfig?,
        updateConfig: @escaping (String, (inout ScreenConfig) -> Void) -> Void,
        globalDefaults: @escaping () -> EffectiveScreenSettings,
        connectedScreenIDs: @escaping () -> [String]
    ) {
        self.loadConfig = loadConfig
        self.updateConfig = updateConfig
        self.globalDefaults = globalDefaults
        self.connectedScreenIDs = connectedScreenIDs
        self.onChange = nil
    }

    /// AppState 中旧的全局设置（每屏字段为 nil 时继承）。
    static func legacyGlobalSettings(_ app: AppState) -> EffectiveScreenSettings {
        EffectiveScreenSettings(
            playbackMode: app.playbackMode,
            slideshowEnabled: app.slideshowEnabled,
            slideshowRandom: app.slideshowRandom,
            slideshowLoop: app.slideshowLoop,
            slideshowImageInterval: app.slideshowImageInterval)
    }

    // MARK: - 读取

    /// 本屏自己保存的设置（nil 字段继承全局值），不考虑跟随。
    func ownSettings(forScreenID sid: String) -> EffectiveScreenSettings {
        var result = globalDefaults()
        guard let config = loadConfig(sid) else { return result }
        if let raw = config.playbackMode, let mode = AppState.PlaybackMode(rawValue: raw) { result.playbackMode = mode }
        if let value = config.slideshowEnabled { result.slideshowEnabled = value }
        if let value = config.slideshowRandom { result.slideshowRandom = value }
        if let value = config.slideshowLoop { result.slideshowLoop = value }
        if let value = config.slideshowImageInterval { result.slideshowImageInterval = value }
        return result
    }

    /// 生效的设置：跟随的根屏幕接入时为根屏幕自己的设置，否则为本屏的设置。
    func effectiveSettings(forScreenID sid: String) -> EffectiveScreenSettings {
        ownSettings(forScreenID: activeLeaderID(forScreenID: sid) ?? sid)
    }

    /// 本屏保存的直接跟随对象（即使该屏幕未接入）。
    func followedScreenID(forScreenID sid: String) -> String? {
        loadConfig(sid)?.followsScreenID
    }

    /// 解析后的根跟随对象：沿跟随链走到底，遇到未接入的屏幕即截断（取之前最后一个接入的屏幕）；
    /// 直接跟随对象未接入、没有跟随或遇到环时为 nil。
    func activeLeaderID(forScreenID sid: String) -> String? {
        activeLeaderID(forScreenID: sid, connected: Set(connectedScreenIDs()))
    }

    private func activeLeaderID(forScreenID sid: String, connected: Set<String>) -> String? {
        var visited: Set<String> = [sid]
        var root: String?
        var current = sid
        while let next = followedScreenID(forScreenID: current) {
            guard connected.contains(next) else { break }
            guard visited.insert(next).inserted else {
                // 存储的数据出现环（正常不会发生，setFollow 拒绝成环）：视为不跟随
                errorLog("screen settings: follow cycle detected from \(sid)")
                return nil
            }
            root = next
            current = next
        }
        return root
    }

    /// 已接入、且解析后的根跟随对象为本屏的屏幕（含间接跟随）。
    func followerIDs(ofScreenID sid: String) -> [String] {
        let ids = connectedScreenIDs()
        let connected = Set(ids)
        return ids.filter { $0 != sid && activeLeaderID(forScreenID: $0, connected: connected) == sid }
    }

    // MARK: - 修改（作用于本屏自己保存的值）

    func setPlaybackMode(_ mode: AppState.PlaybackMode, forScreenID sid: String) {
        write(sid, change: .playbackMode) { $0.playbackMode = mode.rawValue }
    }

    func setSlideshowEnabled(_ enabled: Bool, forScreenID sid: String) {
        write(sid, change: .slideshow) { $0.slideshowEnabled = enabled }
    }

    func setSlideshowRandom(_ random: Bool, forScreenID sid: String) {
        write(sid, change: .slideshow) { $0.slideshowRandom = random }
    }

    func setSlideshowLoop(_ loop: Bool, forScreenID sid: String) {
        write(sid, change: .slideshow) { $0.slideshowLoop = loop }
    }

    /// 图片间隔限制在 2 秒 ~ 1 天。
    func setSlideshowImageInterval(_ interval: Double, forScreenID sid: String) {
        let clamped = min(max(interval, 2), 86_400)
        write(sid, change: .slideshow) { $0.slideshowImageInterval = clamped }
    }

    /// 设置 / 取消跟随。跟随自己或会形成环（沿保存的跟随链，不论屏幕是否接入）时拒绝并返回 false。
    @discardableResult
    func setFollow(_ leaderID: String?, forScreenID sid: String) -> Bool {
        if let leaderID {
            guard canFollow(leaderID, forScreenID: sid) else {
                dlog("screen settings: follow \(sid) -> \(leaderID) rejected (cycle)")
                return false
            }
        }
        guard followedScreenID(forScreenID: sid) != leaderID else { return true }
        write(sid, change: .follow) { $0.followsScreenID = leaderID }
        dlog("screen settings: \(sid) follows \(leaderID ?? "nobody")")
        return true
    }

    /// 本屏能否跟随 `leaderID`（不是自己，且不会形成环）；界面据此列出可选的跟随对象。
    func canFollow(_ leaderID: String, forScreenID sid: String) -> Bool {
        leaderID != sid && !followChainReaches(sid, from: leaderID)
    }

    /// 从 `start` 沿保存的跟随链（含未接入的屏幕）是否会到达 `target`。
    private func followChainReaches(_ target: String, from start: String) -> Bool {
        var visited: Set<String> = []
        var current: String? = start
        while let node = current, visited.insert(node).inserted {
            if node == target { return true }
            current = followedScreenID(forScreenID: node)
        }
        return false
    }

    private func write(_ sid: String, change: Change, _ body: (inout ScreenConfig) -> Void) {
        updateConfig(sid, body)
        revision += 1
        onChange?(sid, change)
    }

    // MARK: - 单例联动

    /// 设置改变后的联动：模式变化重新评估播放策略；连播设置交给连播控制器；跟随变化交给管理器（镜像 / 解除）。
    private static func propagate(_ change: Change, forScreenID sid: String) {
        let manager = SharedWallpaperWindowManager.shared
        switch change {
        case .playbackMode:
            manager.applyPlaybackPolicyToAllScreens()
            SlideshowController.shared.settingsDidChange(forScreenID: sid)
        case .slideshow:
            SlideshowController.shared.settingsDidChange(forScreenID: sid)
        case .follow:
            manager.followDidChange(forScreenID: sid)
        }
    }
}
