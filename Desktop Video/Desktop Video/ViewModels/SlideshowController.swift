import AppKit
import Combine

/// 壁纸自动连播（幻灯片）控制器——「音乐播放器」模型，一切按屏幕独立：
/// - 每块屏幕播放**自己的队列**（`QueueStore`，与壁纸库分离；网页永不入队），
///   连播开关 / 随机 / 循环 / 图片间隔来自该屏的生效设置（`ScreenSettingsStore.effectiveSettings`）。
/// - 视频播完自动切下一个，图片按设定间隔切换；顺序 = 队列顺序，随机 = 该屏队列的一个洗牌顺序；
///   到队列末尾时按「循环」决定重头开始或停止。
/// - 跟随另一块（接入的）屏幕的屏幕不运行自己的连播：由根屏幕驱动，管理器把根屏幕的内容镜像过去。
/// - 编辑队列（追加、移动、移除、清空、「下一首播放」）时当前项继续播放，只改变之后播什么；移除当前项则立即切到下一项。
/// - 图片计时是否搁置统一由 `SharedWallpaperWindowManager.shouldPauseByPolicy(_:)` 决定
///   （与视频 / 网页同一套播放策略）。搁置期间墙钟照常计时，解除后只补剩余时间，已到点则立即切换；
///   人工暂停则冻结计时，恢复后从暂停处继续。
/// - 视频只经管理器的视频接口（单次 / 循环转换、播完与失败回调）使用，不直接接触播放器。
/// - 用户在连播期间手动选择壁纸（`userDidSetContent`，内容装入后才调用）时，把用户的选择当作当前项继续连播。
/// - 用户清除的屏幕退出连播，并持久化在 `ScreenConfig.clearedByUser` 中，重启后同样跳过。
/// - 不可访问 / 无法解码的项自动跳过，一轮全部失败后停下，等待卷挂载、唤醒、队列变化或手动「下一个」。
/// - 可访问性检查在后台线程执行，不阻塞主线程。
@MainActor
final class SlideshowController: ObservableObject {
    static let shared = SlideshowController()

    /// 正由连播驱动（未结束）的屏幕 UUID；界面（`SlideshowStatus`）直接订阅，不再借内容广播防抖猜测。
    @Published private(set) var runningScreenIDs: Set<String> = []
    /// 屏幕 UUID → 该屏当前显示的队列项（生效队列中的 URL 字符串；当前内容不在队列中时没有条目），供队列行高亮。
    @Published private(set) var currentItemByScreen: [String: String] = [:]

    typealias MediaEntry = (url: URL, isVideo: Bool)

    /// 单块屏幕的连播状态
    private final class ScreenState {
        /// 建立 / 重建时的队列快照（可播放项）
        var media: [MediaEntry]
        /// 建立 / 上次同步时应用的设置（设置变化时据此判断需要做什么）
        var settings: EffectiveScreenSettings
        var order: [Int] = []                 // 播放顺序（顺序模式为 0..<n；随机模式为洗牌后的索引）
        var position: Int = 0                 // 当前在 order 中的位置
        var imageTimer: Timer?
        /// 已在当前视频渲染器上装了播完 / 失败回调（清除触发器时移除）
        var observingVideo = false
        /// 触发器代次：每次清除触发器递增，过期的计时器 / 通知 / 后台查找结果据此丢弃（防止重复推进跳项）
        var token: Int = 0
        /// 当前项是否为视频（图片解码为异步，不能用 screenContent 判断）
        var currentIsVideo = false
        /// 图片计时因策略（挂起 / 遮挡 / 静止）被搁置，条件恢复后重新计时
        var imageHeld = false
        /// 非循环连播已播到末尾（停在最后一项）
        var finished = false
        /// 一轮内所有项都不可访问或失败，等待卷挂载、唤醒、队列变化或手动「下一个」
        var stalled = false
        /// 连续失败次数（成功播完 / 展示满一个间隔后清零），超过列表长度即停下
        var consecutiveFailures = 0
        /// 最近显示的媒体索引（随机模式重洗时避免紧接着重复）
        var lastShownIndex: Int?
        /// 当前图片开始显示的时间（搁置解除后据此只补剩余间隔）
        var imageShownAt: Date?
        /// 人工暂停时冻结的图片已显示时长；恢复推进时据此还原 imageShownAt
        var frozenImageElapsed: TimeInterval?
        /// 当前显示的内容不是 order[position]（重建时保留了不在队列中的内容）：下一次推进显示 order[position] 本身
        var startPending = false
        /// 当前显示的是用户手动设置的队列外内容（position 仍指向之前的队列项）：编辑队列时不把 position 所指的项当作「正在显示」
        var currentOffQueue = false
        /// 当前为网页壁纸：不安装任何触发器（只有手动「下一个」会替换）
        var currentIsWeb = false

        init(media: [MediaEntry], settings: EffectiveScreenSettings) {
            self.media = media
            self.settings = settings
        }

        /// order[position] 指向的队列项（越界时为 nil）
        var entryAtPosition: MediaEntry? {
            guard position >= 0, position < order.count else { return nil }
            return media[order[position]]
        }
    }

    private enum StartMode {
        /// 从当前正在显示的项继续（已在显示则不重新加载）
        case fromCurrent
        /// 从当前项的下一项开始（手动「下一个」首次建立连播时）
        case afterCurrent
    }

    private var states: [String: ScreenState] = [:] {
        didSet { publishRunning() }
    }

    /// 手动「下一个」的后台查找代次，连续点击时丢弃过期结果
    private var manualGeneration: [String: Int] = [:]
    /// 「下一首播放」进行中的目标（队列变化回调据此把它排到当前项之后，随机模式同样生效）
    private var pendingPlayNext: [String: String] = [:]
    private var cancellables = Set<AnyCancellable>()
    /// 用户清除了壁纸的屏幕：退出连播，直到用户为它设置新内容、手动「下一个」或关闭该屏的连播。
    /// 与 `ScreenConfig.clearedByUser` 同步（跨启动保持）。
    private var clearedScreens: Set<String>

    private init() {
        clearedScreens = ScreenConfigStore.clearedScreenIDs()
        let center = NotificationCenter.default
        // 屏幕增删：等管理器完成收敛（新屏幕的会话已建立并发起内容恢复）后再同步各屏连播状态
        center.addObserver(
            self, selector: #selector(handleScreensReconciled),
            name: SharedWallpaperWindowManager.screensDidReconcileNotification, object: nil)
        // 系统挂起 / 恢复：挂起时搁置图片计时；恢复时重新计时并重试停下的屏幕
        center.addObserver(
            self, selector: #selector(handleSuspensionChanged),
            name: SharedWallpaperWindowManager.systemSuspensionDidChangeNotification, object: nil)
        // 播放策略 / 人工暂停 / 内容变化后统一刷新图片计时的搁置状态
        center.addObserver(
            self, selector: #selector(handleHoldConditionsChanged),
            name: .wallpaperContentDidChange, object: nil)
        // 遮挡变化引起的策略重新评估（管理器已按遮挡规则防抖；图片屏没有播放器，播放状态不变时不会发内容变化通知）
        center.addObserver(
            self, selector: #selector(handleHoldConditionsChanged),
            name: SharedWallpaperWindowManager.playbackPolicyDidReevaluateNotification, object: nil)
        // 外接 / 网络卷挂载后重试因不可访问而停下的屏幕
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleVolumeMounted),
            name: NSWorkspace.didMountNotification, object: nil)
        // 「任一屏幕被遮挡时暂停全部」开关同样影响搁置判断
        AppState.shared.$pauseAllWhenAnyScreenCovered
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { _ in
                MainActor.assumeIsolated { SlideshowController.shared.refreshHolds() }
            }
            .store(in: &cancellables)
    }

    // MARK: - 每屏设置 / 队列

    private func settings(_ sid: String) -> EffectiveScreenSettings {
        ScreenSettingsStore.shared.effectiveSettings(forScreenID: sid)
    }

    /// 该屏是否正跟随另一块接入的屏幕（跟随者不运行自己的连播）
    private func isFollower(_ sid: String) -> Bool {
        ScreenSettingsStore.shared.activeLeaderID(forScreenID: sid) != nil
    }

    /// 该屏的连播是否开启（跟随者总是 false：由根屏幕驱动）
    private func isEnabled(_ sid: String) -> Bool {
        !isFollower(sid) && settings(sid).slideshowEnabled
    }

    /// 该屏生效队列中可播放的项
    private func queueMedia(_ sid: String) -> [MediaEntry] {
        QueueStore.shared.media(forScreenID: sid)
    }

    private static func key(_ url: URL) -> String { url.absoluteString }

    // MARK: - 外部入口

    /// 逐屏按生效设置与队列启动、停止或更新连播（启动恢复完成、全局继承值变化、跟随变化时调用）。
    /// 已在显示的队列项不会重新加载（避免启动时重复加载）。
    func apply() {
        syncScreens()
    }

    /// 某屏的设置（开关 / 随机 / 循环 / 间隔 / 模式）改变（`ScreenSettingsStore` 调用）。
    /// 跟随该屏的屏幕没有自己的连播状态，无需处理。
    func settingsDidChange(forScreenID sid: String) {
        guard let screen = NSScreen.screen(forUUID: sid) else { return }
        syncScreen(screen)
        publishCurrentItems()
    }

    /// 某屏保存的队列改变（`QueueStore` 调用）：正在连播则保持当前项、只改变之后的顺序；
    /// 队列变为空则停止该屏连播（单次视频转为循环）；连播开着但尚未运行则开始。
    func queueDidChange(forScreenID sid: String) {
        defer { publishCurrentItems() }
        guard let screen = NSScreen.screen(forUUID: sid), !isFollower(sid) else { return }
        guard isEnabled(sid) else { return }
        let media = queueMedia(sid)
        guard !media.isEmpty else {
            dlog("slideshow: queue of \(screen.dv_localizedName) is empty; stopping")
            dropState(sid, loopCurrentVideo: true)
            return
        }
        if let state = states[sid] {
            rebuild(state, with: media, on: screen)
        } else if !clearedScreens.contains(sid) {
            startScreen(screen, mode: .fromCurrent)
        }
    }

    /// 指定屏幕当前是否由连播驱动（供控制器判断图片是否可暂停）。非循环连播结束后返回 false。
    func isRunning(on screen: NSScreen) -> Bool {
        guard let state = states[screen.dv_displayUUID] else { return false }
        return !state.finished
    }

    /// 重新计算并发布 `runningScreenIDs`（状态增删、结束 / 重新开始时调用）。
    private func publishRunning() {
        let running = Set(states.filter { !$0.value.finished }.keys)
        if running != runningScreenIDs { runningScreenIDs = running }
    }

    /// 重新计算并发布 `currentItemByScreen`：各接入屏幕当前显示的内容在其生效队列中对应的项。
    private func publishCurrentItems() {
        let manager = SharedWallpaperWindowManager.shared
        var result: [String: String] = [:]
        for screen in NSScreen.screens {
            let sid = screen.dv_displayUUID
            guard let content = manager.screenContent[sid], content.type != .web else { continue }
            let queue = QueueStore.shared.effectiveQueue(forScreenID: sid)
            let exact = Self.key(content.url)
            if queue.contains(exact) {
                result[sid] = exact
            } else if let match = queue.first(where: { key in
                URL(string: key).map { MediaAccess.isSameMedia($0, content.url) } ?? false
            }) {
                result[sid] = match
            }
        }
        if result != currentItemByScreen { currentItemByScreen = result }
    }

    /// 取消某屏的「已清除」标记（内存与持久化）。返回该屏此前是否被清除。
    @discardableResult
    private func unmarkCleared(_ sid: String) -> Bool {
        guard clearedScreens.remove(sid) != nil else { return false }
        ScreenConfigStore.setClearedByUser(false, for: sid)
        return true
    }

    /// 用户在连播开启时手动为某屏选择了壁纸（画廊 / 历史 / 拖放等）。
    /// 作废该屏旧的计时器 / 回调（递增代次），把用户的内容当作当前项并按其类型重新装载触发器
    /// （视频播完 / 图片间隔）；下一次推进继续队列：内容在队列中则从它的下一项开始，否则从当前位置继续。
    /// 网页内容不装触发器（保留用户选择）。该屏连播关闭（或跟随其它屏幕）时为空操作。
    /// - Note: 管理器在图片 / 视频 / 网页内容都已装入会话之后才调用（图片在后台解码完成后），此时 screenContent 已是新内容。
    func userDidSetContent(forScreenID sid: String) {
        guard isEnabled(sid), let screen = NSScreen.screen(forUUID: sid) else { return }
        if unmarkCleared(sid) {
            // 被清除过的屏幕：用户重新设置内容后重新加入连播，从这项内容继续
            dlog("slideshow: screen \(screen.dv_localizedName) rejoins after its wallpaper was cleared")
            startScreen(screen, mode: .fromCurrent)
            return
        }
        guard let state = states[sid] else { return }
        dlog("slideshow: user set content on \(screen.dv_localizedName)")
        adoptCurrentContent(state, on: screen)
    }

    /// 「下一个」：在指定屏幕上切到队列的下一项。跟随其它屏幕时作用于根屏幕（跟随者镜像根屏幕的内容）。
    /// - 连播进行中：沿用既有顺序推进，并保持自动连播；已播完（非循环）时从头开始；
    /// - 连播未运行：作为普通循环壁纸手动切换（不安装自动切换触发器），重复按下循环遍历队列。
    func skipNext(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        if let leader = ScreenSettingsStore.shared.activeLeaderID(forScreenID: sid),
           let leaderScreen = NSScreen.screen(forUUID: leader) {
            dlog("skipNext on follower \(screen.dv_localizedName) acts on its leader")
            skipNext(on: leaderScreen)
            return
        }
        guard isEnabled(sid) else {
            manualSkipNext(on: screen)
            return
        }
        unmarkCleared(sid)
        guard let state = states[sid] else {
            guard !queueMedia(sid).isEmpty else { dlog("skipNext: queue empty"); return }
            startScreen(screen, mode: .afterCurrent)   // 首次为该屏建立连播并显示下一项
            return
        }
        state.stalled = false
        state.consecutiveFailures = 0
        if state.finished {
            // 手动「下一个」总能循环：已结束的连播从头开始
            state.finished = false
            publishRunning()
            state.startPending = false
            clearTimers(for: sid)
            state.position = 0
            if state.settings.slideshowRandom { state.order = makeOrder(for: state, avoidingFirst: state.lastShownIndex) }
            dlog("skipNext: finished slideshow restarts on \(screen.dv_localizedName)")
            showCurrent(on: screen)
        } else {
            advance(on: screen)   // 已在连播中：推进到下一项
        }
    }

    /// 「下一首播放」：把壁纸库中的某项放到该屏当前项之后——存储的队列中（已在则移动，否则加入），
    /// 连播正在运行时也放到实际播放顺序中当前项之后（随机模式同样生效），所以下一次推进就播它。
    func playNext(urlString: String, on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard QueueStore.shared.isQueueable(urlString) else {
            dlog("playNext: \(urlString) is not a queueable library item")
            return
        }
        let current = currentItemByScreen[sid].flatMap { key in
            QueueStore.shared.queue(forScreenID: sid).contains(key) ? key : nil
        }
        pendingPlayNext[sid] = urlString
        // 同步触发 queueDidChange → rebuild，后者读取 pendingPlayNext 调整实际播放顺序
        QueueStore.shared.insertNext(urlString, after: current, inScreenID: sid)
        pendingPlayNext[sid] = nil
        dlog("playNext: \(urlString) after \(current ?? "start") on \(screen.dv_localizedName)")
    }

    /// 立即播放队列中的某项（用户点击队列行）；不在队列中时先加入队尾。
    /// 连播开启时从这一项继续连播（随机模式把它排到当前位置之后，本轮其余项照常播放）；
    /// 连播关闭时作为用户选择的普通循环壁纸显示（写历史、清除人工暂停）。
    func play(urlString: String, on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard QueueStore.shared.isQueueable(urlString), let url = URL(string: urlString),
              let type = LibraryStore.shared.contentType(forURLString: urlString) else {
            dlog("play: \(urlString) is not a queueable library item")
            return
        }
        if !QueueStore.shared.queue(forScreenID: sid).contains(urlString) {
            QueueStore.shared.append([urlString], toScreenID: sid)
        }
        guard isEnabled(sid) else {
            showDirectly(MediaEntry(url, type == "video"), on: screen, record: true)
            return
        }
        unmarkCleared(sid)
        if states[sid] == nil { startScreen(screen, mode: .fromCurrent) }
        guard let state = states[sid], let mediaIndex = state.media.firstIndex(where: { Self.key($0.url) == urlString })
        else { return }
        clearTimers(for: sid)
        state.finished = false
        publishRunning()
        state.stalled = false
        state.consecutiveFailures = 0
        if state.settings.slideshowRandom {
            let target = state.startPending ? state.position : state.position + 1
            state.position = moveInOrder(state, mediaIndex: mediaIndex, to: target)
        } else if let pos = state.order.firstIndex(of: mediaIndex) {
            state.position = pos
        }
        state.startPending = false
        dlog("slideshow: user plays \(url.lastPathComponent) on \(screen.dv_localizedName)")
        showCurrent(on: screen)
    }

    /// 重新显示该屏的当前项而不推进（黑屏恢复等）。仅对连播管理中（未结束）的屏幕有效。
    /// - 当前显示的就是队列当前项：按连播方式重新加载（单次播放 + 结束观察），不写历史、不清除人工暂停；
    /// - 当前显示的是队列外 / 用户手动选择的内容：原样重新加载该内容（保持其循环方式），再重新接管触发器。
    /// 网页壁纸不处理。
    func reloadCurrent(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard isEnabled(sid), let state = states[sid], !state.finished, !state.currentIsWeb else { return }
        let manager = SharedWallpaperWindowManager.shared
        let content = manager.screenContent[sid]
        let isListItem: Bool = {
            guard let content, !state.startPending, let entry = state.entryAtPosition else { return false }
            return MediaAccess.isSameMedia(entry.url, content.url)
        }()
        state.stalled = false
        if isListItem || content == nil {
            dlog("slideshow reloads current item on \(screen.dv_localizedName)")
            showCurrent(on: screen)
            return
        }
        guard let content, content.type != .web else { return }
        dlog("slideshow reloads off-list content \(content.url.lastPathComponent) on \(screen.dv_localizedName)")
        if content.type == .video {
            // 连播接管的视频都是单次播放；新渲染器保持原有播放方式
            manager.showVideo(
                for: screen, url: content.url, scale: content.scale,
                volume: manager.storedVolume(forScreenID: sid),
                allowReuse: false, loop: manager.isVideoLooping(forScreenID: sid) ?? false, record: false)
            // 新播放器已就位：重新接管触发器（旧渲染器的回调随其释放）
            adoptCurrentContent(state, on: screen)
        } else {
            // 同一张图片：图片计时照常进行，只重新装载视图
            manager.showImage(for: screen, url: content.url, scale: content.scale, record: false)
        }
    }

    /// 暂停指定屏幕的连播推进：清除待触发的图片计时器与视频播完回调。
    /// 仅对正处于连播管理下的屏幕有效（其余为无操作），由手动暂停联动调用。
    func holdAdvance(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard let state = states[sid] else { return }
        // 冻结图片已显示时长（重复暂停不重复冻结）
        if !state.currentIsVideo, state.frozenImageElapsed == nil, let shownAt = state.imageShownAt {
            state.frozenImageElapsed = Date().timeIntervalSince(shownAt)
        }
        clearTimers(for: sid)
        dlog("slideshow advance held on \(screen.dv_localizedName)")
    }

    /// 恢复指定屏幕的连播推进：按当前内容重新装载触发器（视频重挂播完回调，图片重排计时器）。
    /// 视频的播放由管理器的手动播放 / 统一策略负责，这里不直接调用 play()。
    /// 仅在该屏连播开启且受连播管理时有效。
    func resumeAdvance(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard isEnabled(sid), let state = states[sid], !state.finished, !state.stalled, !state.currentIsWeb else { return }
        if state.currentIsVideo {
            observeVideo(sid: sid)
        } else {
            // 人工暂停期间冻结的时长不计入：从暂停处继续计时
            if let frozen = state.frozenImageElapsed {
                state.imageShownAt = Date().addingTimeInterval(-frozen)
                state.frozenImageElapsed = nil
            }
            scheduleImageTimer(on: screen)
        }
        dlog("slideshow advance resumed on \(screen.dv_localizedName)")
    }

    /// 用户清除了某屏壁纸（管理器 `clear(for:)` 调用）：该屏退出连播，清除其计时器 / 回调，
    /// 之后的屏幕同步与队列重建（含重启后）都跳过它，直到用户为它设置新内容、手动「下一个」或关闭该屏连播。
    func screenDidClear(forScreenID sid: String) {
        manualGeneration[sid, default: 0] += 1
        guard isEnabled(sid) else {
            dropState(sid, loopCurrentVideo: false)
            return
        }
        clearedScreens.insert(sid)
        ScreenConfigStore.setClearedByUser(true, for: sid)
        dropState(sid, loopCurrentVideo: false)
        dlog("slideshow: screen \(sid) left the slideshow after its wallpaper was cleared")
    }

    /// 管理器拆除了某屏会话（屏幕断开，含息屏期间外接显示器 / 合盖的暂时断开）：丢弃该屏状态与触发器
    /// （回调挂在已释放的渲染器上）。屏幕重新接入、收敛完成后由 `syncScreens()` 按恢复的内容重新建立。
    func screenDidDetach(forScreenID sid: String) {
        manualGeneration[sid, default: 0] += 1
        guard states[sid] != nil else { return }
        dropState(sid, loopCurrentVideo: false)
        dlog("slideshow: dropped state of detached screen \(sid)")
    }

    // MARK: - 手动「下一个」（该屏连播未开启）

    /// 连播未开启时的手动「下一个」：按该屏生效队列的顺序循环切换为普通壁纸。
    /// 在后台按顺序查找下一个可访问项（最多一轮），找到后回主线程应用。
    private func manualSkipNext(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        let list = queueMedia(sid)
        guard !list.isEmpty else { dlog("skipNext: queue empty"); return }

        // 位置总是由当前正在显示的内容推导（不在队列中则从第一项开始），不保存陈旧索引
        let currentURL = SharedWallpaperWindowManager.shared.screenContent[sid]?.url
        let start = currentURL.flatMap { url in list.firstIndex(where: { MediaAccess.isSameMedia($0.url, url) }) } ?? -1
        // 候选：从下一项开始绕一整轮
        let candidates = (1...list.count).map { (start + $0 + list.count) % list.count }
        let urls = candidates.map { list[$0].url }
        let generation = manualGeneration[sid, default: 0] + 1
        manualGeneration[sid] = generation

        Task { @MainActor [weak self] in
            let found = await MediaAccess.firstAccessibleIndex(in: urls)
            guard let self, self.manualGeneration[sid] == generation, !self.isEnabled(sid) else { return }
            guard let found, let screen = NSScreen.screen(forUUID: sid) else {
                dlog("skipNext: no accessible media in queue")
                return
            }
            let entry = list[candidates[found]]
            let manager = SharedWallpaperWindowManager.shared
            // 单项队列：要切到的正是当前内容，不重建播放器 / 重新解码
            if let current = manager.screenContent[sid], MediaAccess.isSameMedia(current.url, entry.url),
               !Self.needsReauthorization(sid) {
                dlog("skipNext (manual): \(entry.url.lastPathComponent) already shown on \(screen.dv_localizedName)")
                return
            }
            // 由连播控制器发起的切换一律 record:false：不写历史、不清除人工暂停、不回调 userDidSetContent
            self.showDirectly(entry, on: screen, record: false)
            dlog("skipNext (manual) -> \(entry.url.lastPathComponent) on \(screen.dv_localizedName)")
        }
    }

    /// 不经连播状态直接显示某项（循环视频）：手动「下一个」（record:false）与连播关闭时点击队列行（record:true）。
    private func showDirectly(_ entry: MediaEntry, on screen: NSScreen, record: Bool) {
        let manager = SharedWallpaperWindowManager.shared
        let scale = manager.currentScaleMode(for: screen)
        if entry.isVideo {
            manager.showVideo(
                for: screen, url: entry.url, scale: scale,
                volume: manager.storedVolume(forScreenID: screen.dv_displayUUID), record: record)
        } else {
            manager.showImage(for: screen, url: entry.url, scale: scale, record: record)
        }
    }

    // MARK: - 事件

    @objc private func handleScreensReconciled() {
        syncScreens()
    }

    @objc private func handleSuspensionChanged() {
        refreshHolds()
        if !SharedWallpaperWindowManager.shared.isSystemSuspended {
            retryStalled(reason: "system resumed")
        }
    }

    @objc private func handleHoldConditionsChanged() {
        publishCurrentItems()
        guard !states.isEmpty else { return }
        refreshHolds()
    }

    @objc private func handleVolumeMounted() {
        retryStalled(reason: "volume mounted")
    }

    /// 重新评估每个图片屏的计时搁置状态：被阻止则搁置计时器，解除后只补剩余时间（已到点则立即切换）。
    /// 人工暂停（holdAdvance）清除的计时不在此恢复，只能由 resumeAdvance 恢复。
    private func refreshHolds() {
        for (sid, state) in states
        where !state.finished && !state.stalled && !state.currentIsVideo && !state.currentIsWeb {
            let blocked = isAdvanceBlocked(sid)
            if blocked, let timer = state.imageTimer {
                timer.invalidate()
                state.imageTimer = nil
                state.imageHeld = true
                dlog("slideshow image timer held on screen \(sid)")
            } else if !blocked, state.imageHeld, let screen = NSScreen.screen(forUUID: sid) {
                scheduleImageTimer(on: screen)
                dlog("slideshow image timer resumed on screen \(sid)")
            }
        }
    }

    /// 重试因不可访问 / 失败而停下的屏幕（卷挂载、系统恢复时调用）。
    private func retryStalled(reason: String) {
        for (sid, state) in states where state.stalled && isEnabled(sid) {
            guard let screen = NSScreen.screen(forUUID: sid) else { continue }
            state.stalled = false
            state.consecutiveFailures = 0
            dlog("slideshow retry on \(screen.dv_localizedName): \(reason)")
            showCurrent(on: screen)
        }
    }

    /// 图片连播是否应暂停推进：统一委托管理器的播放策略（系统挂起、人工暂停、播放模式、遮挡），
    /// 不再维护一份语义不同的副本。
    private func isAdvanceBlocked(_ sid: String) -> Bool {
        SharedWallpaperWindowManager.shared.shouldPauseByPolicy(sid)
    }

    /// 该屏是否标记为「需重新授权」（文件不可用）
    private static func needsReauthorization(_ sid: String) -> Bool {
        SharedWallpaperWindowManager.shared.sessions[sid]?.needsReauthorization ?? false
    }

    // MARK: - 启停 / 同步

    /// 清理已断开屏幕的孤儿状态，再逐个接入的屏幕同步（启动、收敛、跟随变化、全局继承值变化）。
    private func syncScreens() {
        // 先清理已断开屏幕的孤儿状态，避免遗留的计时器/播放结束观察者泄漏并产生陈旧 advance
        let activeUUIDs = Set(NSScreen.screens.map { $0.dv_displayUUID })
        for sid in Array(states.keys) where !activeUUIDs.contains(sid) {
            dropState(sid, loopCurrentVideo: false)
            dlog("slideshow: cleaned up state for disconnected screen \(sid)")
        }
        for screen in NSScreen.screens { syncScreen(screen) }
        publishCurrentItems()
    }

    /// 让一块屏幕的连播状态与其生效设置 / 队列一致：
    /// - 跟随者、连播关闭或队列为空：停止（单次视频转为循环）；关闭时同时忘记「已清除」标记；
    /// - 正在运行：随机 / 循环变化时从当前项重建（使「已停在末尾」的连播在开启循环后重新开始）；
    ///   间隔变化时按新间隔重新计时；队列内容变化时保持当前项重建；
    /// - 未运行且未被清除：从当前显示的项开始。
    private func syncScreen(_ screen: NSScreen) {
        let sid = screen.dv_displayUUID
        if isFollower(sid) {
            if states[sid] != nil {
                dlog("slideshow: \(screen.dv_localizedName) follows another screen; its own slideshow stops")
                dropState(sid, loopCurrentVideo: true)
            }
            // 跟随后镜像的内容会清掉持久化的「已清除」标记：内存标记一并忘记，停止跟随后该屏的连播才能重新开始
            unmarkCleared(sid)
            return
        }
        let current = settings(sid)
        guard current.slideshowEnabled else {
            dropState(sid, loopCurrentVideo: true)
            // 关闭连播同时忘记「已清除」（含持久化标记），再次开启时该屏重新参与
            unmarkCleared(sid)
            return
        }
        let media = queueMedia(sid)
        guard !media.isEmpty else {
            dropState(sid, loopCurrentVideo: true)
            return
        }
        guard let state = states[sid] else {
            if !clearedScreens.contains(sid) { startScreen(screen, mode: .fromCurrent) }
            return
        }
        let old = state.settings
        state.settings = current
        if old.slideshowRandom != current.slideshowRandom || old.slideshowLoop != current.slideshowLoop {
            dropState(sid, loopCurrentVideo: false)
            startScreen(screen, mode: .fromCurrent)
            return
        }
        if state.media.map({ Self.key($0.url) }) != media.map({ Self.key($0.url) }) {
            rebuild(state, with: media, on: screen)
        }
        if old.slideshowImageInterval != current.slideshowImageInterval, state.imageTimer != nil,
           !state.finished, !state.stalled, !state.currentIsVideo, !state.currentIsWeb {
            // 正在计时的图片立即按新间隔重新计时（新间隔 − 已显示时长）；被搁置 / 人工暂停的在恢复时自然使用新间隔
            scheduleImageTimer(on: screen)
            dlog("slideshow image timer re-armed for new interval on \(screen.dv_localizedName)")
        }
        if old.playbackMode != current.playbackMode { refreshHolds() }
    }

    /// 丢弃某屏的连播状态（清除触发器）。`loopCurrentVideo`：仍在单次播放的视频转为循环
    /// （未播完则播完后无缝接上循环，已停在末帧则从头循环），不会停在末帧。
    private func dropState(_ sid: String, loopCurrentVideo: Bool) {
        guard states[sid] != nil else { return }
        clearTimers(for: sid)
        let manager = SharedWallpaperWindowManager.shared
        if loopCurrentVideo, manager.isVideoLooping(forScreenID: sid) == false {
            manager.setVideoLooping(true, forScreenID: sid)
        }
        states.removeValue(forKey: sid)
    }

    /// 为屏幕建立连播状态。若该屏当前显示的内容就在队列中，则从该项继续：
    /// 已在显示时只装载触发器而不重新加载（启动恢复 / 队列编辑 / 设置切换都不会闪回第一项）。
    /// `.fromCurrent` 下当前内容不在队列中时保留显示并按其类型装载触发器，下一次推进显示队列当前位置；
    /// 网页壁纸（含启动时尚未恢复的网页）不被替换、不装触发器。
    private func startScreen(_ screen: NSScreen, mode: StartMode) {
        let sid = screen.dv_displayUUID
        let media = queueMedia(sid)
        guard !media.isEmpty else { return }
        let state = ScreenState(media: media, settings: settings(sid))
        state.order = makeOrder(for: state, avoidingFirst: nil)
        state.position = 0
        states[sid] = state

        let manager = SharedWallpaperWindowManager.shared
        let current = manager.screenContent[sid]
        // 尚未显示内容（恢复失败 / 外置卷未挂载等）时参考该屏保存的上次内容
        let saved = manager.savedConfig(forScreenID: sid)
        if mode == .fromCurrent,
           current?.type == .web || (current == nil && saved?.lastType == .web) {
            state.startPending = true
            if current != nil {
                adoptCurrentContent(state, on: screen)
            } else {
                state.currentIsWeb = true
            }
            dlog("slideshow keeps web wallpaper on \(screen.dv_localizedName)")
            return
        }
        let currentURL = current?.url ?? saved?.lastContentURL
        guard let currentURL,
              let mediaIndex = media.firstIndex(where: { MediaAccess.isSameMedia($0.url, currentURL) }),
              let pos = state.order.firstIndex(of: mediaIndex) else {
            if mode == .fromCurrent, current != nil, !Self.needsReauthorization(sid) {
                // 当前内容不在队列中：保留显示，按其类型计时 / 等待播完后再进入队列
                state.startPending = true
                adoptCurrentContent(state, on: screen)
                dlog("slideshow keeps off-queue content on \(screen.dv_localizedName)")
                return
            }
            showCurrent(on: screen)
            return
        }
        // 随机模式把当前项换到最前，保证本轮不漏掉其它项
        if state.settings.slideshowRandom {
            state.order.swapAt(0, pos)
            state.position = 0
        } else {
            state.position = pos
        }
        state.lastShownIndex = mediaIndex

        if mode == .afterCurrent {
            advance(on: screen)
            return
        }
        if let current, MediaAccess.isSameMedia(current.url, currentURL), current.type != .web,
           !Self.needsReauthorization(sid) {
            // 已在显示：不重新加载，只装载触发器
            armTriggers(for: state, sid: sid, on: screen, isVideo: current.type == .video)
            dlog("slideshow continues from current item \(currentURL.lastPathComponent) on \(screen.dv_localizedName)")
            return
        }
        showCurrent(on: screen)
    }

    // MARK: - 队列编辑时重建（保持当前项）

    /// 队列内容变化时重建该屏的播放顺序：当前项继续播放、触发器不动，只改变之后的顺序。
    /// - 顺序模式：order 即新队列顺序；随机模式：保留现有洗牌顺序中仍在队列的项，新加入的项随机插到当前项之后。
    /// - 当前项被移除：立即切到原顺序中它之后第一个仍在队列的项（非循环且之后没有项时结束）。
    /// - 「下一首播放」的目标被排到当前项之后（当前内容在队列外时排在当前位置，下一次推进即播放它）。
    /// - 已结束（非循环）的连播在之后有新项时恢复；停下的连播重试。
    private func rebuild(_ state: ScreenState, with media: [MediaEntry], on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        let oldKeys = state.media.map { Self.key($0.url) }
        let newKeys = media.map { Self.key($0.url) }
        var indexByKey: [String: Int] = [:]
        for (i, key) in newKeys.enumerated() where indexByKey[key] == nil { indexByKey[key] = i }
        let oldOrderKeys = state.order.map { oldKeys[$0] }
        let oldPosition = state.position
        let currentKey: String? = state.startPending || state.currentOffQueue || state.currentIsWeb
            || oldPosition >= oldOrderKeys.count
            ? nil : oldOrderKeys[oldPosition]
        let lastShownKey = state.lastShownIndex.flatMap { $0 < oldKeys.count ? oldKeys[$0] : nil }

        // 1. 新的播放顺序
        var order: [Int]
        if state.settings.slideshowRandom {
            var seen = Set<Int>()
            order = oldOrderKeys.compactMap { indexByKey[$0] }.filter { seen.insert($0).inserted }
            // 新项随机插到当前项（或原位置）之后：本轮内仍会播到
            let anchorKey = currentKey ?? (oldPosition < oldOrderKeys.count ? oldOrderKeys[oldPosition] : nil)
            let anchor = anchorKey.flatMap { key in indexByKey[key].flatMap { order.firstIndex(of: $0) } }
            for index in (0..<media.count).filter({ !seen.contains($0) }).shuffled() {
                let lower = min((anchor ?? -1) + 1, order.count)
                order.insert(index, at: Int.random(in: lower...order.count))
            }
        } else {
            order = Array(0..<media.count)
        }

        // 2. 新位置
        var position: Int
        var currentRemoved = false
        if let currentKey, let index = indexByKey[currentKey], let pos = order.firstIndex(of: index) {
            position = pos
        } else if currentKey != nil {
            // 当前项被移除：原顺序中它之后第一个仍在队列的项
            currentRemoved = true
            let successor = oldOrderKeys.dropFirst(oldPosition + 1).first { indexByKey[$0] != nil }
            if let successor, let index = indexByKey[successor], let pos = order.firstIndex(of: index) {
                position = pos
            } else {
                position = state.settings.slideshowLoop ? 0 : max(order.count - 1, 0)
            }
        } else {
            // 当前显示的是队列外内容（startPending）：保持原位置所指的项（已移除则按原下标截断）
            let pendingKey = oldPosition < oldOrderKeys.count ? oldOrderKeys[oldPosition] : nil
            position = pendingKey.flatMap { key in indexByKey[key].flatMap { order.firstIndex(of: $0) } }
                ?? min(oldPosition, max(order.count - 1, 0))
        }

        state.media = media
        state.order = order
        state.position = position
        state.lastShownIndex = lastShownKey.flatMap { indexByKey[$0] }

        // 3. 「下一首播放」
        if let target = pendingPlayNext[sid], target != currentKey, let index = indexByKey[target] {
            let destination = state.startPending || currentRemoved ? state.position : state.position + 1
            let newPosition = moveInOrder(state, mediaIndex: index, to: destination)
            if state.startPending || currentRemoved { state.position = newPosition }
        }
        dlog("slideshow: queue of \(screen.dv_localizedName) rebuilt (\(media.count) item(s), position \(state.position))")

        // 4. 当前项被移除：立即切换
        if currentRemoved {
            let hasSuccessor = state.settings.slideshowLoop
                || oldOrderKeys.dropFirst(oldPosition + 1).contains { indexByKey[$0] != nil }
                || pendingPlayNext[sid] != nil
            clearTimers(for: sid)
            state.stalled = false
            state.consecutiveFailures = 0
            if hasSuccessor {
                state.finished = false
                publishRunning()
                dlog("slideshow: current item removed from the queue; advancing on \(screen.dv_localizedName)")
                showCurrent(on: screen)
            } else {
                finish(state, sid: sid, on: screen, convertVideoToLoop: true)
            }
            return
        }
        // 5. 停下的连播：队列变了，重试
        if state.stalled {
            state.stalled = false
            state.consecutiveFailures = 0
            showCurrent(on: screen)
            return
        }
        // 6. 已结束的连播在之后有新项时恢复（当前视频转回单次播放，播完继续）
        if state.finished, state.position < state.order.count - 1 {
            dlog("slideshow: finished slideshow resumes with new queue items on \(screen.dv_localizedName)")
            adoptCurrentContent(state, on: screen)
        }
    }

    /// 把某媒体索引在 order 中移到 `destination`，保持 position 指向原来的项；返回该项移动后的位置。
    private func moveInOrder(_ state: ScreenState, mediaIndex: Int, to destination: Int) -> Int {
        Self.move(mediaIndex, in: &state.order, position: &state.position, to: destination)
    }

    /// 纯函数版本（可单元测试）：把 `element` 移到 `destination`（移动前数组中的位置坐标，限制在有效范围内），
    /// 调整 `position` 使它仍指向原来的元素；返回 `element` 移动后的下标。`element` 不在数组中时不做修改并返回 position。
    nonisolated static func move(_ element: Int, in order: inout [Int], position: inout Int, to destination: Int) -> Int {
        guard let from = order.firstIndex(of: element) else { return position }
        var target = min(max(destination, 0), order.count)
        order.remove(at: from)
        if from < target { target -= 1 }
        if from < position { position -= 1 }
        target = min(target, order.count)
        order.insert(element, at: target)
        if target <= position { position += 1 }
        return target
    }

    /// 把该屏当前显示的内容（通常是用户手动选择的）接管为连播的当前项并装载触发器。
    /// 在队列中：position 指向它，下一次推进从它的下一项开始；不在队列中：position 不变。
    private func adoptCurrentContent(_ state: ScreenState, on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        let manager = SharedWallpaperWindowManager.shared
        clearTimers(for: sid)
        state.finished = false
        publishRunning()
        state.stalled = false
        state.consecutiveFailures = 0
        state.frozenImageElapsed = nil
        let content = manager.screenContent[sid]
        state.currentIsWeb = content?.type == .web
        state.currentIsVideo = content?.type == .video
        guard let content else {
            dlog("slideshow: no content to adopt on \(screen.dv_localizedName)")
            return
        }
        if let mediaIndex = state.media.firstIndex(where: { MediaAccess.isSameMedia($0.url, content.url) }),
           let pos = state.order.firstIndex(of: mediaIndex) {
            state.position = pos
            state.lastShownIndex = mediaIndex
            state.startPending = false
            state.currentOffQueue = false
        } else {
            state.currentOffQueue = true
        }
        guard content.type != .web else {
            dlog("slideshow: web content on \(screen.dv_localizedName); no triggers")
            return
        }
        armTriggers(for: state, sid: sid, on: screen, isVideo: content.type == .video)
        dlog("slideshow adopted \(content.url.lastPathComponent) on \(screen.dv_localizedName)")
    }

    /// 为当前已在显示的内容装载触发器：视频转为单次播放并观察播完（已停在末帧则直接推进），图片从现在起计时。
    /// 启动恢复 / 唤醒重连 / 用户设置的视频是循环播放的：在这里转为单次播放（不重建播放器），播完才能推进。
    private func armTriggers(for state: ScreenState, sid: String, on screen: NSScreen, isVideo: Bool) {
        state.currentIsVideo = isVideo
        state.currentIsWeb = false
        if isVideo {
            let manager = SharedWallpaperWindowManager.shared
            manager.setVideoLooping(false, forScreenID: sid)
            if manager.videoHasReachedEnd(forScreenID: sid) {
                // 单次视频已播完停在末帧：直接推进
                advance(on: screen)
            } else {
                observeVideo(sid: sid)
            }
        } else {
            state.imageShownAt = Date()
            scheduleImageTimer(on: screen)
        }
    }

    /// 生成播放顺序；随机模式下若首项等于 `avoidingFirst`（上一轮最后显示的项），与其它项交换，避免紧接重复。
    private func makeOrder(for state: ScreenState, avoidingFirst last: Int?) -> [Int] {
        Self.makeOrder(count: state.media.count, random: state.settings.slideshowRandom, avoidingFirst: last)
    }

    /// 纯函数版本（可单元测试）：顺序模式为 0..<count；随机模式为一个排列，且首项尽量不等于 `last`。
    nonisolated static func makeOrder(count: Int, random: Bool, avoidingFirst last: Int?) -> [Int] {
        var indices = Array(0..<count)
        guard random else { return indices }
        indices.shuffle()
        if let last, indices.count > 1, indices[0] == last {
            indices.swapAt(0, Int.random(in: 1..<indices.count))
        }
        return indices
    }

    // MARK: - 切换

    /// 显示 order[position] 指向的媒体；不可访问的项自动跳过（最多一轮）。
    /// 可访问性在后台线程检查；查找期间若触发器代次变化（如用户手动切换），结果作废。
    private func showCurrent(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard let state = states[sid], !state.order.isEmpty else { return }
        clearTimers(for: sid)
        state.startPending = false
        state.currentOffQueue = false
        let count = state.order.count
        let start = min(max(state.position, 0), count - 1)
        var positions = Array(start..<count)
        if state.settings.slideshowLoop { positions += Array(0..<start) }
        let urls = positions.map { state.media[state.order[$0]].url }
        let token = state.token

        Task { @MainActor [weak self] in
            let found = await MediaAccess.firstAccessibleIndex(in: urls)
            guard let self, let current = self.states[sid], current === state, state.token == token else { return }
            guard let found else {
                self.markStalled(state, sid: sid, reason: "no accessible media")
                return
            }
            guard let screen = NSScreen.screen(forUUID: sid) else { return }
            if found > 0 {
                dlog("slideshow: skipped \(found) inaccessible item(s) on \(screen.dv_localizedName)")
            }
            // 查找期间队列可能被编辑（重建不作废代次）：按 URL 在当前顺序中重新定位；已被移除则重新查找
            let foundKey = Self.key(urls[found])
            guard let mediaIndex = state.media.firstIndex(where: { Self.key($0.url) == foundKey }),
                  let pos = state.order.firstIndex(of: mediaIndex) else {
                self.showCurrent(on: screen)
                return
            }
            state.position = pos
            self.applyCurrentMedia(on: screen)
        }
    }

    /// 推进 position；到末尾时按循环开关决定重头或结束。返回 false 表示连播在该屏结束（position 停在最后一项）。
    private func advancePosition(_ state: ScreenState) -> Bool {
        state.position += 1
        if state.position >= state.order.count {
            guard state.settings.slideshowLoop else {
                state.position = max(state.order.count - 1, 0)
                return false
            }
            state.position = 0
            if state.settings.slideshowRandom { state.order = makeOrder(for: state, avoidingFirst: state.lastShownIndex) }
        }
        return true
    }

    /// 应用当前 position 指向的媒体。视频以单次播放加载（播完切换），图片按间隔计时。
    private func applyCurrentMedia(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard let state = states[sid], let entry = state.entryAtPosition else { return }
        state.lastShownIndex = state.order[state.position]
        state.currentIsVideo = entry.isVideo
        state.currentIsWeb = false
        state.frozenImageElapsed = nil
        let token = state.token
        let manager = SharedWallpaperWindowManager.shared
        let scale = manager.currentScaleMode(for: screen)
        let onFailure: () -> Void = {
            Task { @MainActor in SlideshowController.shared.itemFailed(sid: sid, token: token) }
        }
        if entry.isVideo {
            // loop:false 让视频只播放一遍，播完停在末帧并回调后切换；
            // record:false 避免连播把整个队列灌进历史记录；音量沿用该屏保存的音量（全局静音由管理器覆盖输出）。
            manager.showVideo(
                for: screen, url: entry.url, scale: scale, volume: manager.storedVolume(forScreenID: sid),
                allowReuse: false, loop: false, record: false,
                onReady: {
                    Task { @MainActor in SlideshowController.shared.videoReady(sid: sid, token: token) }
                },
                onFailure: onFailure)
        } else {
            manager.showImage(for: screen, url: entry.url, scale: scale, record: false, onFailure: onFailure)
            state.imageShownAt = Date()
            scheduleImageTimer(on: screen)
        }
        dlog("slideshow -> \(entry.url.lastPathComponent) on \(screen.dv_localizedName)")
    }

    /// 由计时器（图片）、播放结束通知（视频）、失败跳过或手动「下一个」触发，切到下一项。
    /// - Parameter fromVideoEnd: 由视频自然播完触发；非循环连播在此结束时把该视频转为循环壁纸。
    private func advance(on screen: NSScreen, fromVideoEnd: Bool = false) {
        let sid = screen.dv_displayUUID
        guard let state = states[sid] else { return }
        clearTimers(for: sid)
        // 当前显示的不是 order[position]（重建时保留的队列外内容）：先显示 position 本身
        if state.startPending {
            state.startPending = false
            showCurrent(on: screen)
            return
        }
        guard advancePosition(state) else {
            finish(state, sid: sid, on: screen, convertVideoToLoop: fromVideoEnd)
            return
        }
        if state.order.count == 1, replayCurrentSingleItem(state, sid: sid, on: screen) { return }
        showCurrent(on: screen)
    }

    /// 单项队列循环：要显示的正是当前内容时不重建播放器 / 不重新解码。
    /// 视频回到开头并经统一策略恢复播放；图片只重新计时。返回 false 表示需要正常加载。
    private func replayCurrentSingleItem(_ state: ScreenState, sid: String, on screen: NSScreen) -> Bool {
        let manager = SharedWallpaperWindowManager.shared
        guard let entry = state.entryAtPosition, let content = manager.screenContent[sid],
              MediaAccess.isSameMedia(content.url, entry.url), !Self.needsReauthorization(sid) else { return false }
        if entry.isVideo {
            guard content.type == .video, manager.isVideoLooping(forScreenID: sid) == false else { return false }
            state.currentIsVideo = true
            observeVideo(sid: sid)
            // 回到开头后只经统一策略恢复播放（人工暂停 / 遮挡 / 挂起均在其中判断）
            manager.restartVideoFromBeginning(forScreenID: sid)
        } else {
            guard content.type == .image else { return false }
            state.currentIsVideo = false
            state.imageShownAt = Date()
            scheduleImageTimer(on: screen)
        }
        dlog("slideshow single item replays \(entry.url.lastPathComponent) on \(screen.dv_localizedName) without reload")
        return true
    }

    /// 非循环连播在该屏结束：停在最后一项。若最后一项是刚播完的视频，转为循环壁纸从头继续播放
    /// （复用同一播放器，不重新加载），避免停在末帧后又被其它路径重建。
    private func finish(_ state: ScreenState, sid: String, on screen: NSScreen, convertVideoToLoop: Bool) {
        state.finished = true
        publishRunning()
        dlog("slideshow finished on \(screen.dv_localizedName)")
        let manager = SharedWallpaperWindowManager.shared
        guard convertVideoToLoop, manager.isVideoLooping(forScreenID: sid) == false else { return }
        dlog("slideshow: last video becomes a looping wallpaper on \(screen.dv_localizedName)")
        manager.setVideoLooping(true, forScreenID: sid)
    }

    /// 停下某屏：一轮内都不可访问或失败。不轮询，等待卷挂载、系统恢复、队列变化或手动「下一个」。
    private func markStalled(_ state: ScreenState, sid: String, reason: String) {
        clearTimers(for: sid)
        state.stalled = true
        errorLog("slideshow stalled on screen \(sid): \(reason); waiting for a volume mount, wake, queue change or manual Next")
    }

    // MARK: - 触发器回调

    /// 图片计时到点：若此刻被阻止则搁置（条件恢复后重新计时），否则推进。
    private func imageTimerFired(sid: String, token: Int) {
        guard let state = states[sid], state.token == token, let screen = NSScreen.screen(forUUID: sid) else { return }
        state.imageTimer = nil
        if isAdvanceBlocked(sid) {
            state.imageHeld = true
            dlog("slideshow image timer fired while blocked on \(screen.dv_localizedName); holding")
            return
        }
        state.consecutiveFailures = 0
        advance(on: screen)
    }

    /// 视频渲染器已装入（以单次播放创建，播完停在末帧，避免切换间隙黑屏）：观察播完 / 失败。
    private func videoReady(sid: String, token: Int) {
        guard let state = states[sid], state.token == token else { return }
        observeVideo(sid: sid)
    }

    /// 视频自然播完：清零失败计数并推进。
    private func videoEnded(sid: String, token: Int) {
        guard let state = states[sid], state.token == token, let screen = NSScreen.screen(forUUID: sid) else { return }
        state.consecutiveFailures = 0
        advance(on: screen, fromVideoEnd: true)
    }

    /// 当前项加载 / 解码 / 播放失败：跳到下一项；连续失败达到队列长度时停下，避免无限循环。
    /// 视频失败只有一路：渲染器每个条目只上报一次，管理器只取出一次失败回调（`showVideo` 的 onFailure 或
    /// `setVideoHandlers` 装上的同一槽位）；回调携带代次，过期的（已推进 / 已切换）被丢弃，
    /// 因此一个失败项只计数一次、只推进一次。
    private func itemFailed(sid: String, token: Int) {
        guard let state = states[sid], state.token == token, let screen = NSScreen.screen(forUUID: sid) else { return }
        state.consecutiveFailures += 1
        dlog("slideshow item failed on \(screen.dv_localizedName) (\(state.consecutiveFailures)/\(state.order.count))")
        if state.consecutiveFailures >= state.order.count {
            markStalled(state, sid: sid, reason: "every item failed")
            return
        }
        advance(on: screen)
    }

    // MARK: - 触发器

    /// 为图片项安排切换计时（单次、带 10% 容差、common 模式）；当前被阻止时只标记搁置。
    /// 计时以 imageShownAt 为起点：搁置解除后只安排剩余时间，已到点则几乎立即切换。
    private func scheduleImageTimer(on screen: NSScreen) {
        let sid = screen.dv_displayUUID
        guard let state = states[sid] else { return }
        state.imageTimer?.invalidate()
        state.imageTimer = nil
        if isAdvanceBlocked(sid) {
            state.imageHeld = true
            dlog("slideshow image timer not armed (blocked) on \(screen.dv_localizedName)")
            return
        }
        state.imageHeld = false
        let interval = max(2.0, state.settings.slideshowImageInterval)
        let shownAt = state.imageShownAt ?? Date()
        state.imageShownAt = shownAt
        let remaining = interval - Date().timeIntervalSince(shownAt)
        if remaining <= 0 {
            dlog("slideshow image interval already elapsed on \(screen.dv_localizedName); advancing")
        }
        // 已到点时用极短的计时器切换（避免在调用方内部重入推进）
        let delay = max(remaining, 0.05)
        let token = state.token
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            Task { @MainActor in SlideshowController.shared.imageTimerFired(sid: sid, token: token) }
        }
        timer.tolerance = remaining > 0 ? min(interval, remaining) * 0.1 : 0
        RunLoop.main.add(timer, forMode: .common)
        state.imageTimer = timer
    }

    /// 在该屏当前视频渲染器上装播完 / 失败回调（经管理器，与条目何时出现无关）。
    /// 回调携带当前代次：之后清除触发器（递增代次）即可作废。
    private func observeVideo(sid: String) {
        guard let state = states[sid] else { return }
        let token = state.token
        SharedWallpaperWindowManager.shared.setVideoHandlers(
            forScreenID: sid,
            onEnd: { SlideshowController.shared.videoEnded(sid: sid, token: token) },
            onFailure: { SlideshowController.shared.itemFailed(sid: sid, token: token) })
        state.observingVideo = true
    }

    /// 清除该屏所有触发器并递增代次，使已排队的回调失效。
    private func clearTimers(for sid: String) {
        guard let state = states[sid] else { return }
        state.token += 1
        state.imageTimer?.invalidate()
        state.imageTimer = nil
        state.imageHeld = false
        if state.observingVideo {
            state.observingVideo = false
            SharedWallpaperWindowManager.shared.setVideoHandlers(forScreenID: sid, onEnd: nil, onFailure: nil)
        }
    }
}
