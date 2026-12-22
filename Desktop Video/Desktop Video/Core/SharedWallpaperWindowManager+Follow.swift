//
//  SharedWallpaperWindowManager+Follow.swift
//  Desktop Video
//
//  「跟随另一块屏幕」：根屏幕（被跟随且接入的屏幕）的内容变化时，跟随者以自动路径（record:false）显示同一项，
//  缩放与根屏幕一致，视频进度对齐到根屏幕；音量与人工暂停仍按屏独立。
//  跟随关系的解析（链到根、环检测、未接入截断）在 ScreenSettingsStore；连播只由根屏幕驱动（见 SlideshowController）。
//  唯一的镜像钩子是 `commitContent`（所有内容装入都经过它），清除在 `clear(for:)` 中传递。
//  跟随者自己的内容装入同样经过钩子，但跟随者没有跟随者（链都解析到根），因此不会形成反馈循环。
//

import AppKit
import AVFoundation

extension SharedWallpaperWindowManager {

  /// 某屏的跟随设置改变（`ScreenSettingsStore.setFollow` 调用）：重新解析所有跟随关系并镜像 / 解除，
  /// 重新应用播放策略（生效模式可能改变），再让连播逐屏同步（跟随者停止自己的连播，解除跟随的屏幕按自己的设置运行）。
  func followDidChange(forScreenID sid: String) {
    dlog("follow changed for screen \(sid)")
    reconcileFollowers()
    applyPlaybackPolicyToAllScreens()
    SlideshowController.shared.apply()
    notifyContentChanged()
  }

  /// 重新解析接入屏幕的跟随关系：每个跟随者镜像其根屏幕的当前内容（根屏幕尚无内容时保持不动）；
  /// 不再跟随（解除跟随 / 根屏幕断开）的屏幕保留当前内容，缩放恢复为它自己保存的缩放。
  /// 收敛（屏幕增删 / 唤醒）、跟随变化与启动恢复完成后调用。
  func reconcileFollowers() {
    let settings = ScreenSettingsStore.shared
    var leaders: [String: String] = [:]
    for screen in NSScreen.screens {
      let sid = screen.dv_displayUUID
      if let leader = settings.activeLeaderID(forScreenID: sid) { leaders[sid] = leader }
    }
    for (sid, _) in activeLeaderByFollower where leaders[sid] == nil {
      dlog("screen \(sid) no longer follows; back to its own scale and playbackRate")
      applyMirroredScale(WallpaperScaleMode.persisted(forScreenID: sid), toScreenID: sid)
      let ownRate = VideoRenderer.clampPlaybackRate(ScreenConfigStore.load(sid)?.playbackRate ?? 1.0)
      applyMirroredPlaybackRate(ownRate, toScreenID: sid)
    }
    activeLeaderByFollower = leaders
    for (follower, leader) in leaders {
      mirrorContent(fromScreenID: leader, toScreenID: follower)
    }
  }

  /// 内容装入后安排镜像（同一轮主循环内的多次装入合并为一次）。在装入路径完成其余步骤
  /// （持久化、开始观察、策略）之后再镜像，避免在根屏幕自己的加载过程中重入。
  func scheduleMirrorToFollowers(of sid: String) {
    guard !ScreenSettingsStore.shared.followerIDs(ofScreenID: sid).isEmpty else { return }
    let wasIdle = pendingMirrorLeaders.isEmpty
    pendingMirrorLeaders.insert(sid)
    guard wasIdle else { return }
    DispatchQueue.main.async { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        let leaders = self.pendingMirrorLeaders
        self.pendingMirrorLeaders.removeAll()
        for leader in leaders {
          for follower in ScreenSettingsStore.shared.followerIDs(ofScreenID: leader) {
            self.mirrorContent(fromScreenID: leader, toScreenID: follower)
          }
        }
      }
    }
  }

  /// 让跟随者显示根屏幕的当前内容（自动路径：不写历史、延迟写配置、不清除人工暂停）。
  /// 已是同一内容时只对齐缩放与视频进度，不重新加载。根屏幕没有内容时不做任何事（清除另经 `clear(for:)` 传递）。
  func mirrorContent(fromScreenID leader: String, toScreenID follower: String) {
    guard let source = sessions[leader]?.renderer, let screen = NSScreen.screen(forUUID: follower) else { return }
    let scale = source.scale
    if let target = sessions[follower]?.renderer, target.contentType == source.contentType,
       MediaAccess.isSameMedia(target.url, source.url) {
      applyMirroredScale(scale, toScreenID: follower)
      if let sourceVideo = sessions[leader]?.video {
        applyMirroredPlaybackRate(sourceVideo.playbackRate, toScreenID: follower)
        alignMirroredVideo(followerID: follower, leaderID: leader)
      }
      return
    }
    dlog("mirror \(source.url.lastPathComponent) from \(leader) to \(screen.dv_localizedName)")
    switch source.contentType {
    case .video:
      // 跟随者的视频总是循环：根屏幕的连播视频播完时由根屏幕的下一项驱动切换
      let leaderRate = sessions[leader]?.video?.playbackRate ?? 1.0
      showVideo(
        for: screen, url: source.url, scale: scale, volume: storedVolume(forScreenID: follower),
        allowReuse: false, loop: true, playbackRate: leaderRate, record: false)
      alignMirroredVideo(followerID: follower, leaderID: leader)
    case .image:
      showImage(for: screen, url: source.url, scale: scale, record: false)
    case .web:
      showWeb(for: screen, url: source.url, volume: storedVolume(forScreenID: follower), record: false)
      applyMirroredScale(scale, toScreenID: follower)
    }
  }

  /// 把缩放应用到某屏当前内容（不写入该屏配置）：跟随者使用根屏幕的缩放，解除跟随时恢复自己的缩放。
  func applyMirroredScale(_ scale: WallpaperScaleMode, toScreenID sid: String) {
    guard let session = sessions[sid], let renderer = session.renderer, renderer.scale != scale else { return }
    renderer.applyScale(scale)
    session.applyPresentation()
    refreshUIState(sid)
  }

  /// 把视频播放倍速应用到跟随者（不写入跟随者自己的配置）。
  func applyMirroredPlaybackRate(_ rate: Float, toScreenID sid: String) {
    guard let video = sessions[sid]?.video else { return }
    let clamped = VideoRenderer.clampPlaybackRate(rate)
    guard video.playbackRate != clamped else { return }
    video.applyPlaybackRate(clamped)
    refreshUIState(sid)
  }

  /// 跟随者的视频就绪后把进度对齐到根屏幕（同文件同步的同一实现）。两边都就绪前每 0.25 秒重试，最多约 5 秒。
  func alignMirroredVideo(followerID: String, leaderID: String, attempt: Int = 0) {
    guard let video = sessions[followerID]?.video, let reference = sessions[leaderID]?.video,
          Self.videoGroupKey(video.url) == Self.videoGroupKey(reference.url) else { return }
    let ready = video.player.currentItem?.status == .readyToPlay
      && reference.player.currentItem?.status == .readyToPlay
    guard ready else {
      guard attempt < 20 else {
        dlog("mirror: video on \(followerID) never became ready for alignment")
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
        MainActor.assumeIsolated {
          self?.alignMirroredVideo(followerID: followerID, leaderID: leaderID, attempt: attempt + 1)
        }
      }
      return
    }
    guard !isSystemSuspended else { return }
    dlog("mirror: aligning video on \(followerID) to \(leaderID)")
    alignVideo(video, to: reference)
  }
}
