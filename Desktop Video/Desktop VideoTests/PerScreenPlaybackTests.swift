import XCTest
@testable import Desktop_Video

/// 每屏播放设置（继承 / 覆盖 / 跟随解析）。配置保存在内存字典中，不触碰真实 UserDefaults。
final class ScreenSettingsStoreTests: XCTestCase {
    private static let global = EffectiveScreenSettings(
        playbackMode: .automatic, slideshowEnabled: true, slideshowRandom: false,
        slideshowLoop: true, slideshowImageInterval: 60)

    @MainActor
    private final class Harness {
        var configs: [String: ScreenConfig] = [:]
        var connected: [String]
        var global = ScreenSettingsStoreTests.global
        lazy var store = ScreenSettingsStore(
            loadConfig: { [unowned self] in self.configs[$0] },
            updateConfig: { [unowned self] sid, body in
                var config = self.configs[sid] ?? ScreenConfig()
                body(&config)
                self.configs[sid] = config
            },
            globalDefaults: { [unowned self] in self.global },
            connectedScreenIDs: { [unowned self] in self.connected })

        init(connected: [String]) { self.connected = connected }
    }

    @MainActor
    func testNilFieldsInheritGlobalAndOverridesArePerScreen() {
        let h = Harness(connected: ["A", "B"])
        XCTAssertEqual(h.store.ownSettings(forScreenID: "A"), Self.global, "no config → legacy global values")

        h.store.setPlaybackMode(.stationary, forScreenID: "A")
        h.store.setSlideshowEnabled(false, forScreenID: "A")
        h.store.setSlideshowRandom(true, forScreenID: "A")
        h.store.setSlideshowLoop(false, forScreenID: "A")
        h.store.setSlideshowImageInterval(1, forScreenID: "A")

        let a = h.store.ownSettings(forScreenID: "A")
        XCTAssertEqual(a.playbackMode, .stationary)
        XCTAssertFalse(a.slideshowEnabled)
        XCTAssertTrue(a.slideshowRandom)
        XCTAssertFalse(a.slideshowLoop)
        XCTAssertEqual(a.slideshowImageInterval, 2, "interval clamped to at least 2 s")
        XCTAssertEqual(h.store.ownSettings(forScreenID: "B"), Self.global, "other screen unaffected")

        // 继承的值跟随全局变化，显式值不变
        h.global.playbackMode = .alwaysPlay
        XCTAssertEqual(h.store.ownSettings(forScreenID: "B").playbackMode, .alwaysPlay)
        XCTAssertEqual(h.store.ownSettings(forScreenID: "A").playbackMode, .stationary)
    }

    @MainActor
    func testRevisionBumpsOnEveryChange() {
        let h = Harness(connected: ["A"])
        let before = h.store.revision
        h.store.setSlideshowLoop(false, forScreenID: "A")
        h.store.setPlaybackMode(.alwaysPlay, forScreenID: "A")
        XCTAssertEqual(h.store.revision, before + 2)
    }

    @MainActor
    func testFollowResolvesToConnectedRoot() {
        let h = Harness(connected: ["A", "B", "C"])
        h.store.setPlaybackMode(.stationary, forScreenID: "A")
        h.store.setSlideshowRandom(true, forScreenID: "A")
        XCTAssertTrue(h.store.setFollow("A", forScreenID: "B"))
        XCTAssertTrue(h.store.setFollow("B", forScreenID: "C"))

        XCTAssertEqual(h.store.followedScreenID(forScreenID: "C"), "B")
        XCTAssertEqual(h.store.activeLeaderID(forScreenID: "C"), "A", "chain resolves to the root")
        XCTAssertEqual(h.store.activeLeaderID(forScreenID: "B"), "A")
        XCTAssertNil(h.store.activeLeaderID(forScreenID: "A"))
        XCTAssertEqual(Set(h.store.followerIDs(ofScreenID: "A")), ["B", "C"])
        XCTAssertEqual(h.store.followerIDs(ofScreenID: "B"), [], "followers of a follower resolve to the root")

        let c = h.store.effectiveSettings(forScreenID: "C")
        XCTAssertEqual(c.playbackMode, .stationary)
        XCTAssertTrue(c.slideshowRandom)
        XCTAssertEqual(h.store.ownSettings(forScreenID: "C"), Self.global, "own values untouched")
    }

    @MainActor
    func testCycleAndSelfFollowAreRejected() {
        let h = Harness(connected: ["A", "B", "C"])
        XCTAssertFalse(h.store.setFollow("A", forScreenID: "A"))
        XCTAssertTrue(h.store.setFollow("A", forScreenID: "B"))
        XCTAssertTrue(h.store.setFollow("B", forScreenID: "C"))
        XCTAssertFalse(h.store.setFollow("C", forScreenID: "A"), "A → C → B → A would be a cycle")
        XCTAssertFalse(h.store.setFollow("B", forScreenID: "A"))
        XCTAssertNil(h.store.followedScreenID(forScreenID: "A"))

        // 环检测沿保存的链进行，即使中间的屏幕未接入
        h.connected = ["A", "C"]
        XCTAssertFalse(h.store.setFollow("C", forScreenID: "A"))

        // 解除跟随
        XCTAssertTrue(h.store.setFollow(nil, forScreenID: "C"))
        XCTAssertNil(h.store.followedScreenID(forScreenID: "C"))
        XCTAssertTrue(h.store.setFollow("C", forScreenID: "A"), "no cycle any more")
    }

    @MainActor
    func testCorruptCycleInStoredDataIsTreatedAsIndependent() {
        let h = Harness(connected: ["A", "B"])
        h.configs["A"] = { var c = ScreenConfig(); c.followsScreenID = "B"; return c }()
        h.configs["B"] = { var c = ScreenConfig(); c.followsScreenID = "A"; return c }()
        XCTAssertNil(h.store.activeLeaderID(forScreenID: "A"))
        XCTAssertNil(h.store.activeLeaderID(forScreenID: "B"))
    }

    @MainActor
    func testDisconnectedLeaderMakesFollowerIndependent() {
        let h = Harness(connected: ["A", "B", "C"])
        h.store.setPlaybackMode(.stationary, forScreenID: "A")
        h.store.setPlaybackMode(.alwaysPlay, forScreenID: "B")
        h.store.setFollow("A", forScreenID: "B")
        XCTAssertEqual(h.store.effectiveSettings(forScreenID: "B").playbackMode, .stationary)

        h.connected = ["B", "C"]
        XCTAssertNil(h.store.activeLeaderID(forScreenID: "B"))
        XCTAssertEqual(h.store.followedScreenID(forScreenID: "B"), "A", "stored follow kept")
        XCTAssertEqual(h.store.effectiveSettings(forScreenID: "B").playbackMode, .alwaysPlay, "own settings apply")
        XCTAssertEqual(h.store.followerIDs(ofScreenID: "A"), [])

        // 链中间断开：在它之前截断
        h.connected = ["A", "C"]
        h.store.setFollow("B", forScreenID: "C")
        XCTAssertNil(h.store.activeLeaderID(forScreenID: "C"))
        h.connected = ["A", "B", "C"]
        XCTAssertEqual(h.store.activeLeaderID(forScreenID: "C"), "A")
    }
}

/// 每屏播放队列（隔离实例：临时目录、注入的壁纸库成员）。
final class QueueStoreTests: XCTestCase {
    private func key(_ i: Int) -> String { URL(fileURLWithPath: "/tmp/dv-tests/q-\(i).mp4").absoluteString }
    private let web = "https://example.com/"
    private let image = URL(fileURLWithPath: "/tmp/dv-tests/q-image.png").absoluteString

    @MainActor
    private func makeStore(_ dir: URL, leader: @escaping (String) -> String? = { _ in nil }) -> QueueStore {
        let videos = Set((0..<10).map(key))
        let image = self.image
        let web = self.web
        return QueueStore(isolatedIn: dir, saveDelay: 60, libraryContentType: { url in
            if videos.contains(url) { return "video" }
            if url == image { return "image" }
            if url == web { return "web" }
            return nil
        }, activeLeader: leader)
    }

    @MainActor
    func testAppendDeduplicatesAndRejectsNonLibraryAndWeb() throws {
        let store = makeStore(try makeTemporaryDirectory())
        let notInLibrary = URL(fileURLWithPath: "/tmp/dv-tests/elsewhere.mp4").absoluteString
        XCTAssertEqual(store.append([key(0), key(1), key(0), web, notInLibrary, image], toScreenID: "A"), 3)
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(1), image])
        XCTAssertEqual(store.append([key(1), key(2)], toScreenID: "A"), 1)
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(1), image, key(2)])
        XCTAssertEqual(store.queue(forScreenID: "B"), [], "queues are per screen")

        let media = store.media(forScreenID: "A")
        XCTAssertEqual(media.map(\.url.absoluteString), [key(0), key(1), image, key(2)])
        XCTAssertEqual(media.map(\.isVideo), [true, true, false, true])
    }

    @MainActor
    func testInsertNext() throws {
        let store = makeStore(try makeTemporaryDirectory())
        store.append([key(0), key(1), key(2), key(3)], toScreenID: "A")

        // 已在队列中：移到当前项之后
        store.insertNext(key(3), after: key(0), inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(3), key(1), key(2)])
        // 不在队列中：加入到当前项之后
        store.insertNext(key(5), after: key(1), inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(3), key(1), key(5), key(2)])
        // 当前项为 nil：放到队首
        store.insertNext(key(2), after: nil, inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(2), key(0), key(3), key(1), key(5)])
        // 当前项不在队列中：放到队首
        store.insertNext(key(6), after: key(9), inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A").first, key(6))
        // 与当前项相同 / 网页：不修改
        let before = store.queue(forScreenID: "A")
        store.insertNext(key(0), after: key(0), inScreenID: "A")
        store.insertNext(web, after: key(0), inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), before)
        // 空队列
        store.insertNext(key(7), after: nil, inScreenID: "B")
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(7)])
    }

    @MainActor
    func testInsertAtIndex() throws {
        let store = makeStore(try makeTemporaryDirectory())
        store.append([key(0), key(1), key(2)], toScreenID: "A")

        // 新项按给定顺序插入；已在队列中 / 网页 / 不在库中的项被跳过
        XCTAssertEqual(store.insert([key(5), key(1), web, key(6)], at: 1, inScreenID: "A"), 2)
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(5), key(6), key(1), key(2)])
        // 越界位置夹到两端
        store.insert([key(7)], at: 99, inScreenID: "A")
        store.insert([key(8)], at: -3, inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(8), key(0), key(5), key(6), key(1), key(2), key(7)])
        // 没有新项：不修改
        XCTAssertEqual(store.insert([key(0)], at: 0, inScreenID: "A"), 0)
        // 空队列
        store.insert([key(3)], at: 4, inScreenID: "B")
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(3)])
    }

    @MainActor
    func testPlaceMovesExistingAndInsertsNew() throws {
        let store = makeStore(try makeTemporaryDirectory())
        store.append([key(0), key(1), key(2), key(3)], toScreenID: "A")

        // 已在队列中：移到原第 1 项之前（向后 / 向前）
        XCTAssertTrue(store.place([key(3)], at: 1, inScreenID: "A"))
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(0), key(3), key(1), key(2)])
        XCTAssertTrue(store.place([key(0)], at: 3, inScreenID: "A"))
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(3), key(1), key(0), key(2)])
        // 放到末尾
        XCTAssertTrue(store.place([key(3)], at: 4, inScreenID: "A"))
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(1), key(0), key(2), key(3)])
        // 新项与已有项混合：保持给定顺序
        XCTAssertTrue(store.place([key(5), key(2)], at: 0, inScreenID: "A"))
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(5), key(2), key(1), key(0), key(3)])
        // 网页 / 不在库中：不接受
        XCTAssertFalse(store.place([web], at: 0, inScreenID: "A"))
    }

    @MainActor
    func testMoveRemoveClearAndRemoveEverywhere() throws {
        let store = makeStore(try makeTemporaryDirectory())
        store.append((0..<5).map(key), toScreenID: "A")
        store.append([key(1), key(4)], toScreenID: "B")

        store.move(fromOffsets: IndexSet([0, 2]), toOffset: 4, inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(1), key(3), key(0), key(2), key(4)])
        store.move(fromOffsets: IndexSet([4]), toOffset: 0, inScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(4), key(1), key(3), key(0), key(2)])

        store.remove([key(3), key(9)], fromScreenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(4), key(1), key(0), key(2)])

        store.removeEverywhere(urlString: key(1))
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(4), key(0), key(2)])
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(4)])

        store.clear(screenID: "A")
        XCTAssertEqual(store.queue(forScreenID: "A"), [])
        XCTAssertNil(store.queues["A"], "empty queues are not stored")
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(4)])
    }

    func testMovingMatchesSwiftUIOnMoveSemantics() {
        let list = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(QueueStore.moving(list, fromOffsets: [0], toOffset: 2), ["b", "a", "c", "d", "e"])
        XCTAssertEqual(QueueStore.moving(list, fromOffsets: [4], toOffset: 0), ["e", "a", "b", "c", "d"])
        XCTAssertEqual(QueueStore.moving(list, fromOffsets: [1, 3], toOffset: 5), ["a", "c", "e", "b", "d"])
        XCTAssertEqual(QueueStore.moving(list, fromOffsets: [1, 3], toOffset: 0), ["b", "d", "a", "c", "e"])
        XCTAssertEqual(QueueStore.moving(list, fromOffsets: [2], toOffset: 3), list, "moving onto itself")
    }

    @MainActor
    func testEffectiveQueueUsesLeader() throws {
        let store = makeStore(try makeTemporaryDirectory(), leader: { $0 == "B" ? "A" : nil })
        store.append([key(0), key(1)], toScreenID: "A")
        store.append([key(2)], toScreenID: "B")
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(2)], "own queue kept")
        XCTAssertEqual(store.effectiveQueue(forScreenID: "B"), [key(0), key(1)])
        XCTAssertEqual(store.media(forScreenID: "B").count, 2)
    }

    @MainActor
    func testPersistenceRoundTrip() throws {
        let dir = try makeTemporaryDirectory()
        let store = makeStore(dir)
        store.append([key(2), key(0), key(1)], toScreenID: "A")
        store.append([image], toScreenID: "B")
        store.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Queues.json").path))

        let reloaded = makeStore(dir)
        XCTAssertEqual(reloaded.queues, store.queues)
        XCTAssertTrue(reloaded.isLoadedSafely)
    }

    @MainActor
    func testSeedingWhenLegacySlideshowWasOn() throws {
        let defaults = makeIsolatedDefaults()
        defaults.set(true, forKey: "slideshowEnabled")
        let store = makeStore(try makeTemporaryDirectory())
        store.append([key(9)], toScreenID: "C")   // 已有队列的屏幕不被覆盖
        let legacyList = [key(1), key(0), web, key(1), image]

        XCTAssertTrue(store.seedFromLegacySlideshowIfNeeded(defaults: defaults, screenIDs: ["A", "B", "A", "C"]) { legacyList })
        XCTAssertEqual(store.queue(forScreenID: "A"), [key(1), key(0), image], "deduplicated, web dropped")
        XCTAssertEqual(store.queue(forScreenID: "B"), [key(1), key(0), image])
        XCTAssertEqual(store.queue(forScreenID: "C"), [key(9)])
        XCTAssertTrue(defaults.bool(forKey: QueueStore.seedDoneKey))

        // 第二次运行不再填充
        store.clear(screenID: "A")
        XCTAssertFalse(store.seedFromLegacySlideshowIfNeeded(defaults: defaults, screenIDs: ["A"]) { legacyList })
        XCTAssertEqual(store.queue(forScreenID: "A"), [])
    }

    @MainActor
    func testNoSeedingWhenLegacySlideshowWasOff() throws {
        let defaults = makeIsolatedDefaults()
        let store = makeStore(try makeTemporaryDirectory())
        XCTAssertFalse(store.seedFromLegacySlideshowIfNeeded(defaults: defaults, screenIDs: ["A"]) { [self.key(0), self.key(1)] })
        XCTAssertEqual(store.queues, [:])
        XCTAssertTrue(defaults.bool(forKey: QueueStore.seedDoneKey), "flag set: never seeds later")

        defaults.set(true, forKey: "slideshowEnabled")
        XCTAssertFalse(store.seedFromLegacySlideshowIfNeeded(defaults: defaults, screenIDs: ["A"]) { [self.key(0), self.key(1)] })
        XCTAssertEqual(store.queues, [:])
    }
}

/// 清除壁纸时保留每屏播放设置。
final class ScreenConfigPlaybackSettingsTests: XCTestCase {
    private func configWithEverything() -> ScreenConfig {
        var config = ScreenConfig()
        config.setContent(url: URL(fileURLWithPath: "/tmp/dv-tests/a.mp4"), kind: .video)
        config.setScale(.custom(percent: 150))
        config.volume = 0.4
        config.playbackMode = AppState.PlaybackMode.stationary.rawValue
        config.slideshowEnabled = true
        config.slideshowRandom = true
        config.slideshowLoop = false
        config.slideshowImageInterval = 30
        config.followsScreenID = "LEADER"
        return config
    }

    private func assertSettingsKept(_ config: ScreenConfig?, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(config?.playbackMode, AppState.PlaybackMode.stationary.rawValue, file: file, line: line)
        XCTAssertEqual(config?.slideshowEnabled, true, file: file, line: line)
        XCTAssertEqual(config?.slideshowRandom, true, file: file, line: line)
        XCTAssertEqual(config?.slideshowLoop, false, file: file, line: line)
        XCTAssertEqual(config?.slideshowImageInterval, 30, file: file, line: line)
        XCTAssertEqual(config?.followsScreenID, "LEADER", file: file, line: line)
    }

    func testRemovalKeepsOnlyPlaybackSettings() {
        let kept = ScreenConfig.afterRemoval(of: configWithEverything())
        assertSettingsKept(kept)
        XCTAssertNil(kept?.lastURL)
        XCTAssertNil(kept?.lastType)
        XCTAssertNil(kept?.scale)
        XCTAssertNil(kept?.volume)
        XCTAssertNil(kept?.lastCustomPercent)
        XCTAssertNil(ScreenConfig.afterRemoval(of: nil))

        var contentOnly = ScreenConfig()
        contentOnly.setContent(url: URL(fileURLWithPath: "/tmp/dv-tests/a.mp4"), kind: .video)
        XCTAssertNil(ScreenConfig.afterRemoval(of: contentOnly), "no settings → whole config removed as before")
    }

    func testClearedByUserKeepsPlaybackSettings() throws {
        let cleared = ScreenConfig.clearedByUser(preserving: configWithEverything())
        XCTAssertTrue(cleared.isClearedByUser)
        XCTAssertNil(cleared.lastURL)
        XCTAssertNil(cleared.volume)
        assertSettingsKept(cleared)
        let decoded = try JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(cleared))
        assertSettingsKept(decoded)
        XCTAssertTrue(decoded.isClearedByUser)
    }

    func testOldConfigWithoutSettingsDecodes() throws {
        let json = #"{"lastURL":"file:///tmp/dv-tests/a.mp4","lastType":"video","volume":0.5}"#
        let config = try JSONDecoder().decode(ScreenConfig.self, from: Data(json.utf8))
        XCTAssertNil(config.playbackMode)
        XCTAssertNil(config.slideshowEnabled)
        XCTAssertNil(config.followsScreenID)
        XCTAssertFalse(config.hasPlaybackSettings)
    }

    @MainActor
    func testPlaybackRateRoundTripClampAndRemoval() throws {
        XCTAssertEqual(VideoRenderer.clampPlaybackRate(1.5), 1.5)
        XCTAssertEqual(VideoRenderer.clampPlaybackRate(0.05), 0.25)
        XCTAssertEqual(VideoRenderer.clampPlaybackRate(5.0), 2.0)
        XCTAssertEqual(VideoRenderer.clampPlaybackRate(.nan), 1.0)
        XCTAssertEqual(VideoRenderer.clampPlaybackRate(.infinity), 1.0)

        var config = configWithEverything()
        config.playbackRate = 1.5
        let decoded = try JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(decoded.playbackRate, 1.5)

        let kept = ScreenConfig.afterRemoval(of: config)
        XCTAssertNil(kept?.playbackRate)
    }
}

/// 连播播放顺序中的移动（「下一首播放」/ 点击队列行）。
final class SlideshowOrderMoveTests: XCTestCase {
    func testMoveAfterCurrentKeepsPositionOnCurrent() {
        var order = [10, 11, 12, 13, 14]
        var position = 1   // 11
        let at = SlideshowController.move(14, in: &order, position: &position, to: position + 1)
        XCTAssertEqual(order, [10, 11, 14, 12, 13])
        XCTAssertEqual(position, 1)
        XCTAssertEqual(at, 2)

        // 从当前位置之前移到之后
        let at2 = SlideshowController.move(10, in: &order, position: &position, to: position + 1)
        XCTAssertEqual(order[position], 11)
        XCTAssertEqual(order[at2], 10)
        XCTAssertEqual(at2, position + 1)
    }

    func testMoveToCurrentPositionShiftsCurrent() {
        var order = [10, 11, 12, 13, 14]
        var position = 2   // 12
        let at = SlideshowController.move(10, in: &order, position: &position, to: position)
        XCTAssertEqual(order[position], 12, "position still points at the previous current item")
        XCTAssertEqual(order[at], 10)
        XCTAssertEqual(at + 1, position)

        var order2 = [10, 11, 12, 13, 14]
        var position2 = 2
        let at3 = SlideshowController.move(14, in: &order2, position: &position2, to: position2)
        XCTAssertEqual(order2, [10, 11, 14, 12, 13])
        XCTAssertEqual(order2[position2], 12)
        XCTAssertEqual(at3, 2)
    }

    func testMoveMissingElementIsNoOp() {
        var order = [0, 1, 2]
        var position = 1
        XCTAssertEqual(SlideshowController.move(9, in: &order, position: &position, to: 0), 1)
        XCTAssertEqual(order, [0, 1, 2])
    }
}
