import XCTest
@testable import Desktop_Video

/// 宿主 App 在测试下不应恢复壁纸 / 打开主窗口（见 AppDelegate.isRunningUnitTests）。
final class HostIsolationTests: XCTestCase {
    @MainActor
    func testHostSkipsLaunchSideEffects() throws {
        XCTAssertTrue(AppDelegate.isRunningUnitTests)
        let delegate = try XCTUnwrap(AppDelegate.shared)
        XCTAssertNil(delegate.window, "main window must not be opened when hosted by tests")
    }
}
