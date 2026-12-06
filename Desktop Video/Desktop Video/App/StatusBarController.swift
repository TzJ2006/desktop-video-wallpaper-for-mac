//
//  StatusBarController.swift
//  desktop video
//

import AppKit

/// 菜单栏图标与其菜单：关于、打开主窗口、偏好设置、启动屏保、迷你控制器、退出。
/// 菜单项以本控制器为 target，动作转发给 AppDelegate / 各控制器。
@MainActor
final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?

    /// 创建菜单栏图标与菜单（重复调用无副作用）。
    func install() {
        guard statusItem == nil else { return }
        dlog("setupStatusBarIcon")
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        guard let button = item.button else { return }
        button.image = NSImage(named: "MenuBarIcon")
        button.image?.isTemplate = true
        item.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        addItem(to: menu, title: L("AboutDesktopVideo"), action: #selector(showAbout))
        menu.addItem(.separator())
        addItem(to: menu, title: L("OpenMainWindow"), action: #selector(openMainWindow))
        addItem(to: menu, title: L("Preferences"), action: #selector(openPreferences))
        let screensaverItem = addItem(to: menu, title: L("StartScreensaver"), action: #selector(startScreensaver),
                                      keyEquivalent: KeyBindings.startScreensaverKey)
        screensaverItem.keyEquivalentModifierMask = KeyBindings.startScreensaverModifiers
        addItem(to: menu, title: L("MiniController"), action: #selector(toggleMiniController))
        let quit = menu.addItem(withTitle: L("QuitDesktopVideo"),
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        return menu
    }

    @discardableResult
    private func addItem(to menu: NSMenu, title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    // MARK: - 菜单动作

    @objc private func showAbout() {
        dlog("showAboutFromStatus")
        desktop_videoApp.shared?.showAboutDialog()
    }

    @objc private func openMainWindow() {
        AppDelegate.shared?.toggleMainWindow()
    }

    @objc private func openPreferences() {
        AppDelegate.shared?.openPreferences()
    }

    @objc private func startScreensaver() {
        ScreensaverController.shared.startManually()
    }

    @objc private func toggleMiniController() {
        MiniControllerWindowController.shared.toggle()
    }
}
