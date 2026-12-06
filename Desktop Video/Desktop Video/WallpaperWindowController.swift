import Cocoa

@MainActor
final class WallpaperWindowController: NSWindowController {

    init(window: WallpaperWindow) {
        super.init(window: window)
        window.isReleasedWhenClosed = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 把壁纸窗口放到指定屏幕。frame 未变时不重设，避免每次切换内容都触发整窗重绘。
    /// 只在窗口尚未显示（新建 / 首次显示）时置前：每次切换内容都置前会把壁纸窗口抬到
    /// 同层级的屏保时钟之上，浏览模式下还会盖住普通窗口。
    func start(on screen: NSScreen) {
        guard let window = window as? WallpaperWindow else { return }
        if window.frame != screen.frame {
            dlog("WallpaperWindowController.start reframe to \(screen.frame)")
            window.setFrame(screen.frame, display: false)
        }
        if !window.isVisible {
            window.orderFrontRegardless()
        }
    }

    /// 停止并隐藏壁纸窗口，释放对窗口的引用。
    func stop() {
        window?.orderOut(nil)
        window = nil
    }

    deinit {
        assertMainThread()
    }
}
