//
//  SlideshowStatus.swift
//  Desktop Video
//
//  自动连播的界面状态（墙纸页控件、连播卡片与迷你浮窗共用的唯一实现），按屏幕：
//  该屏生效队列中可播放的项数、「下一个」是否可用，以及哪些屏幕正由连播驱动。
//

import AppKit
import Combine

@MainActor
final class SlideshowStatus: ObservableObject {
    static let shared = SlideshowStatus()

    /// 正由连播驱动的屏幕 UUID 集合（镜像 `SlideshowController.runningScreenIDs`）。
    @Published private(set) var runningScreenIDs: Set<String> = []

    private var cancellables = Set<AnyCancellable>()

    private init() {
        // 队列项数取决于队列、壁纸库成员（库中移除的项不可播放）与跟随关系：任一变化都让界面重新读取
        Publishers.Merge3(
            QueueStore.shared.$queues.map { _ in () },
            LibraryStore.shared.$items.map { _ in () },
            ScreenSettingsStore.shared.$revision.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // 运行状态：直接订阅连播控制器发布的集合（@Published 在 willSet 时发布，使用传入的新值）
        SlideshowController.shared.$runningScreenIDs
            .removeDuplicates()
            .sink { [weak self] running in
                guard let self, self.runningScreenIDs != running else { return }
                self.runningScreenIDs = running
            }
            .store(in: &cancellables)
    }

    /// 该屏生效队列（跟随接入的屏幕时为根屏幕的队列）中可播放的项数（网页与已不在库中的项不计）。
    func queueCount(forScreenID sid: String) -> Int {
        QueueStore.shared.media(forScreenID: sid).count
    }

    /// 「下一个」是否可用：该屏生效队列至少两个可播放项（连播关闭时为手动循环切换）。
    func canGoNext(onScreenID sid: String) -> Bool {
        queueCount(forScreenID: sid) >= 2
    }

    /// 指定屏幕当前是否由连播驱动。
    func isRunning(onScreenID sid: String) -> Bool {
        runningScreenIDs.contains(sid)
    }

    /// 在指定屏幕上切到队列的下一项（墙纸页连播卡片与迷你浮窗共用）。
    func skipNext(on screen: NSScreen) {
        guard canGoNext(onScreenID: screen.dv_displayUUID) else { return }
        dlog("slideshow next on \(screen.dv_localizedName)")
        SlideshowController.shared.skipNext(on: screen)
    }
}
