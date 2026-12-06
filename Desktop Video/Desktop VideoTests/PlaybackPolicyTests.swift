import XCTest
@testable import Desktop_Video

final class PlaybackPolicyTests: XCTestCase {
    private typealias Policy = PlaybackPolicy

    private func decide(_ configure: (inout Policy.Inputs) -> Void) -> Policy.Decision {
        var inputs = Policy.Inputs()
        configure(&inputs)
        return Policy.decide(inputs)
    }

    /// 枚举全部输入组合（3 种模式 × 8 个布尔 = 768 种）。
    private func allInputs() -> [Policy.Inputs] {
        var result: [Policy.Inputs] = []
        for mode in [Policy.Mode.alwaysPlay, .automatic, .stationary] {
            for bits in 0..<(1 << 8) {
                var i = Policy.Inputs()
                i.mode = mode
                i.systemSuspended = bits & 1 != 0
                i.screensaverActive = bits & 2 != 0
                i.pausedByUser = bits & 4 != 0
                i.pauseAllWhenAnyScreenCovered = bits & 8 != 0
                i.powerConstrained = bits & 16 != 0
                i.thermalCritical = bits & 32 != 0
                i.screenOccluded = bits & 64 != 0
                i.anyPlayableScreenCovered = bits & 128 != 0
                result.append(i)
            }
        }
        return result
    }

    func testDefaultInputsPlay() {
        XCTAssertEqual(Policy.decide(Policy.Inputs()), .play, "automatic, nothing covered → play")
    }

    // MARK: - 优先级

    func testSystemSuspendedAlwaysPauses() {
        for var inputs in allInputs() {
            inputs.systemSuspended = true
            XCTAssertEqual(Policy.decide(inputs), .pause, "\(inputs)")
        }
    }

    func testUserPauseWinsOverEverythingButSuspension() {
        for var inputs in allInputs() {
            inputs.pausedByUser = true
            XCTAssertEqual(Policy.decide(inputs), .pause, "\(inputs)")
        }
        // 屏保运行中也不能恢复人工暂停的屏幕
        XCTAssertEqual(decide { $0.pausedByUser = true; $0.screensaverActive = true; $0.mode = .alwaysPlay }, .pause)
    }

    func testScreensaverPlaysInEveryModeUnlessSuspendedOrUserPaused() {
        for var inputs in allInputs() where !inputs.systemSuspended && !inputs.pausedByUser {
            inputs.screensaverActive = true
            XCTAssertEqual(Policy.decide(inputs), .play, "\(inputs)")
        }
        XCTAssertEqual(decide { $0.screensaverActive = true; $0.mode = .stationary }, .play)
        XCTAssertEqual(decide { $0.screensaverActive = true; $0.thermalCritical = true }, .play)
        XCTAssertEqual(decide { $0.screensaverActive = true; $0.systemSuspended = true }, .pause)
    }

    // MARK: - 模式

    func testAlwaysPlayIgnoresOcclusionPowerAndThermal() {
        for inputs in allInputs()
        where inputs.mode == .alwaysPlay && !inputs.systemSuspended && !inputs.pausedByUser {
            XCTAssertEqual(Policy.decide(inputs), .play, "\(inputs)")
        }
    }

    func testStationaryAlwaysPausesWithoutScreensaver() {
        for inputs in allInputs()
        where inputs.mode == .stationary && !inputs.screensaverActive {
            XCTAssertEqual(Policy.decide(inputs), .pause, "\(inputs)")
        }
    }

    func testAutomaticThermalCriticalPausesEverything() {
        XCTAssertEqual(decide { $0.thermalCritical = true }, .pause)
        XCTAssertEqual(decide { $0.thermalCritical = true; $0.powerConstrained = true }, .pause)
        // 只作用于自动模式
        XCTAssertEqual(decide { $0.thermalCritical = true; $0.mode = .alwaysPlay }, .play)
    }

    func testAutomaticPerScreenOcclusion() {
        XCTAssertEqual(decide { $0.screenOccluded = false; $0.anyPlayableScreenCovered = false }, .play)
        XCTAssertEqual(decide { $0.screenOccluded = true }, .pause)
        // 其它屏被遮挡不影响本屏（逐屏规则）
        XCTAssertEqual(decide { $0.anyPlayableScreenCovered = true }, .play)
    }

    func testAutomaticPauseAllWhenAnyScreenCovered() {
        XCTAssertEqual(decide { $0.pauseAllWhenAnyScreenCovered = true }, .play)
        XCTAssertEqual(decide { $0.pauseAllWhenAnyScreenCovered = true; $0.anyPlayableScreenCovered = true }, .pause)
        XCTAssertEqual(decide { $0.pauseAllWhenAnyScreenCovered = true; $0.screenOccluded = true }, .pause)
    }

    func testAutomaticPowerConstrainedBehavesLikeAnyCovered() {
        XCTAssertEqual(decide { $0.powerConstrained = true }, .play)
        XCTAssertEqual(decide { $0.powerConstrained = true; $0.anyPlayableScreenCovered = true }, .pause)
        XCTAssertEqual(decide { $0.powerConstrained = true; $0.screenOccluded = true }, .pause)
    }

    /// 完整真值表：按文档规则独立写出的期望值与实现逐一比较。
    func testFullTruthTable() {
        for inputs in allInputs() {
            let expected: Policy.Decision
            if inputs.systemSuspended || inputs.pausedByUser {
                expected = .pause
            } else if inputs.screensaverActive {
                expected = .play
            } else {
                switch inputs.mode {
                case .alwaysPlay: expected = .play
                case .stationary: expected = .pause
                case .automatic:
                    if inputs.thermalCritical {
                        expected = .pause
                    } else if inputs.screenOccluded {
                        expected = .pause
                    } else if (inputs.pauseAllWhenAnyScreenCovered || inputs.powerConstrained)
                                && inputs.anyPlayableScreenCovered {
                        expected = .pause
                    } else {
                        expected = .play
                    }
                }
            }
            XCTAssertEqual(Policy.decide(inputs), expected, "\(inputs)")
        }
    }
}
