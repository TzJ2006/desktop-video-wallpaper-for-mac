//
//  SystemSuspensionMonitor.swift
//  Desktop Video
//
//  观察显示器休眠 / 系统睡眠 / 锁屏 / 会话切换，维护「系统挂起原因」集合。
//  只负责记录状态并回调，具体的暂停 / 恢复由所属的 SharedWallpaperWindowManager 处理。
//

import AppKit

@MainActor
final class SystemSuspensionMonitor {
  /// 系统挂起原因。任一原因存在时，所有模式（含「总是播放」）都保持暂停，直到对应的唤醒 / 解锁事件。
  enum Reason: String {
    case displaysAsleep
    case systemSleep
    case screenLocked
    case sessionInactive
  }

  /// 当前生效的挂起原因集合
  private(set) var reasons: Set<Reason> = []

  /// 是否处于系统挂起状态
  var isSuspended: Bool { !reasons.isEmpty }

  /// 某个原因被设置 / 清除后回调：(原因, 是否挂起该原因, 变化前是否处于挂起)。
  var onChange: ((_ reason: Reason, _ suspended: Bool, _ wasSuspended: Bool) -> Void)?

  private var tokens: [(center: NotificationCenter, token: NSObjectProtocol)] = []

  init() {
    let wsnc = NSWorkspace.shared.notificationCenter
    observe(wsnc, NSWorkspace.willSleepNotification) { monitor in
      dlog("system will sleep")
      monitor.set(true, reason: .systemSleep)
    }
    observe(wsnc, NSWorkspace.didWakeNotification) { monitor in
      dlog("handling wake")
      monitor.set(false, reason: .systemSleep)
    }
    observe(wsnc, NSWorkspace.screensDidSleepNotification) { monitor in
      dlog("screens did sleep")
      monitor.set(true, reason: .displaysAsleep)
    }
    observe(wsnc, NSWorkspace.screensDidWakeNotification) { monitor in
      dlog("screens did wake")
      // 与旧逻辑一致：屏幕唤醒同时视为系统已唤醒
      monitor.set(false, reason: .displaysAsleep)
      monitor.set(false, reason: .systemSleep)
    }
    observe(wsnc, NSWorkspace.sessionDidResignActiveNotification) { monitor in
      dlog("session did resign active")
      monitor.set(true, reason: .sessionInactive)
    }
    observe(wsnc, NSWorkspace.sessionDidBecomeActiveNotification) { monitor in
      dlog("session did become active")
      monitor.set(false, reason: .sessionInactive)
    }
    let dnc = DistributedNotificationCenter.default()
    observe(dnc, Notification.Name("com.apple.screenIsLocked")) { monitor in
      dlog("screen locked")
      monitor.set(true, reason: .screenLocked)
    }
    observe(dnc, Notification.Name("com.apple.screenIsUnlocked")) { monitor in
      dlog("screen unlocked")
      monitor.set(false, reason: .screenLocked)
    }
    // 兜底：App 被激活说明用户正在操作（屏幕已亮、已解锁、会话在前台），清除所有挂起原因，
    // 防止漏收某个唤醒 / 解锁通知导致壁纸一直冻结。
    observe(NotificationCenter.default, NSApplication.didBecomeActiveNotification) { monitor in
      monitor.clearAll()
    }
  }

  private func observe(
    _ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping (SystemSuspensionMonitor) -> Void
  ) {
    let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        handler(self)
      }
    }
    tokens.append((center, token))
  }

  /// 设置或清除某个挂起原因并回调（原因集合未变化时也回调，便于重复暂停）。
  func set(_ suspended: Bool, reason: Reason) {
    let wasSuspended = isSuspended
    if suspended {
      reasons.insert(reason)
    } else {
      reasons.remove(reason)
    }
    dlog("system suspension \(reason.rawValue)=\(suspended) -> suspended=\(isSuspended)")
    onChange?(reason, suspended, wasSuspended)
  }

  /// 清除所有挂起原因（App 被激活时的兜底）。
  func clearAll() {
    guard isSuspended else { return }
    dlog("app became active while suspended; clearing suspension reasons \(reasons.map(\.rawValue))")
    for reason in reasons {
      set(false, reason: reason)
    }
  }
}
