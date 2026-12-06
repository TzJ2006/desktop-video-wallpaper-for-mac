//
//  desktop_videoApp.swift
//  desktop video
//
//  Created by 汤子嘉 on 3/20/25.
//

import SwiftUI
import AppKit

@main
struct desktop_videoApp: App {
    static var shared: desktop_videoApp?

    // 关联 AppDelegate，所有"打开主窗口"逻辑都在 AppDelegate 中处理（偏好设置即主窗口的「通用」页）
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // periphery:ignore - reserved for future
    @AppStorage("launchAtLogin")     private var launchAtLogin:     Bool = true

    init() {
        Self.shared = self
    }

    var body: some Scene {
        // App 至少需要一个场景；主窗口由 AppDelegate 以 AppKit 创建，这里只保留空的 Settings 场景承载菜单命令。
        // 下方替换了 .appSettings 菜单组，⌘, 不会打开这个空窗口。
        SwiftUI.Settings {
            EmptyView()
        }
        .commands {
            // Replace the About menu item
            CommandGroup(replacing: .appInfo) {
                Button(L("AboutDesktopVideo")) {
                    showAboutDialog()
                }
            }

            // 替换默认的 Settings 菜单项：⌘, 打开主窗口并切到「通用」设置页
            CommandGroup(replacing: .appSettings) {
                Button(L("Preferences")) {
                    AppDelegate.shared?.openPreferences()
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            // Screensaver command with centralised key binding
            CommandGroup(after: .appSettings) {
                Button(L("StartScreensaver")) {
                    ScreensaverController.shared.startManually()
                }
                .keyboardShortcut(KeyEquivalent(KeyBindings.startScreensaverKey.first ?? "s"),
                                   modifiers: eventModifiers(from: KeyBindings.startScreensaverModifiers))

                Button(L("MiniController")) {
                    MiniControllerWindowController.shared.toggle()
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
            }
        }
    }

    /// 切换静音的统一处理（菜单命令也会调用）
    static func applyGlobalMute(_ enabled: Bool) {
        dlog("applyGlobalMute \(enabled)")
        guard AppState.shared.isGlobalMuted != enabled else { return }
        AppState.shared.isGlobalMuted = enabled
    }

    func showAboutDialog() {
        dlog("showAboutDialog")
        let alert = NSAlert()
        alert.messageText = ""
        // 图标位于资源目录的 AppIcon 图标集中，Bundle 里没有独立的 512.png；直接取应用图标
        alert.icon = NSApp.applicationIconImage
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build   = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown"
        // 预览标签单独存放在 Info.plist 的 DVPreviewTag（MARKETING_VERSION 保持纯数字）
        let tag = (Bundle.main.infoDictionary?["DVPreviewTag"] as? String).map { " " + $0 } ?? ""
        alert.informativeText = """
        Desktop Video Wallpaper
        Version \(version)\(tag) (\(build))

        Presented by TzJ
        Created Just For You~
        """
        alert.runModal()
    }
}

// Utility to convert NSEvent.ModifierFlags to SwiftUI EventModifiers
func eventModifiers(from flags: NSEvent.ModifierFlags) -> EventModifiers {
    var modifiers: EventModifiers = []
    if flags.contains(.command) { modifiers.insert(.command) }
    if flags.contains(.option) { modifiers.insert(.option) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    if flags.contains(.control) { modifiers.insert(.control) }
    return modifiers
}

extension desktop_videoApp {
    /// Relaunch the app so new preferences take effect.
    static func restartApplication() {
        dlog("restartApplication")
        let appURL = Bundle.main.bundleURL

        // 必须新建实例：对正在运行的自身调用 openApplication 默认只会激活当前实例，退出后便不会重新启动
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, err in
            if let err = err {
                errorLog("Failed to relaunch app: \(err.localizedDescription)")
            }
            // 新实例已由系统启动（completion 在启动后回调）；稍等片刻再退出，让新实例完成初始化。
            // 等待的是另一个进程，无法显式排序，保留短延迟。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NSApp.terminate(nil)
            }
        }
    }

    /// Show alert prompting user to restart. Executes handlers on confirm or discard.
    static func showRestartAlert(onConfirm: @escaping () -> Void,
                                 onDiscard: @escaping () -> Void) {
        dlog("showRestartAlert")
        let alert = NSAlert()
        alert.messageText = L("RestartRequiredTitle")
        alert.informativeText = L("RestartRequiredMessage")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("RestartNow"))
        alert.addButton(withTitle: L("DiscardChange"))

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            onConfirm()
            restartApplication()
        } else {
            onDiscard()
        }
    }
}
