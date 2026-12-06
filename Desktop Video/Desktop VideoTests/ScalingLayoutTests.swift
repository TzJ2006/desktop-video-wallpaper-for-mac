import XCTest
@testable import Desktop_Video

final class ScalingLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func frame(_ mode: WallpaperScaleMode, _ size: CGSize, scale: CGFloat = 2) -> CGRect {
        ScalingContainerView.contentFrame(mode: mode, contentSize: size, in: screen, backingScale: scale)
    }

    private func assertRect(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.origin.x, b.origin.x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.origin.y, b.origin.y, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.width, b.width, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 1e-6, file: file, line: line)
    }

    // MARK: - 自定义

    func testCustom100OnRetinaMapsPixelsToPoints() {
        // 3840×2160 像素 @2x、100% → 1920×1080 点，正好铺满
        assertRect(frame(.custom(percent: 100), CGSize(width: 3840, height: 2160), scale: 2), screen)
    }

    func testCustom100OnNonRetinaOverflowsCentered() {
        assertRect(frame(.custom(percent: 100), CGSize(width: 3840, height: 2160), scale: 1),
                   CGRect(x: -960, y: -540, width: 3840, height: 2160))
    }

    func testCustom50Centered() {
        assertRect(frame(.custom(percent: 50), CGSize(width: 3840, height: 2160), scale: 2),
                   CGRect(x: 480, y: 270, width: 960, height: 540))
    }

    func testCustomPercentIsClamped() {
        assertRect(frame(.custom(percent: 10_000), CGSize(width: 100, height: 100), scale: 1),
                   frame(.custom(percent: 400), CGSize(width: 100, height: 100), scale: 1))
        assertRect(frame(.custom(percent: 0), CGSize(width: 1000, height: 1000), scale: 1),
                   CGRect(x: 910, y: 490, width: 100, height: 100))
    }

    func testCustomWithUnknownContentSizeFillsArea() {
        assertRect(frame(.custom(percent: 100), .zero), screen)
    }

    // MARK: - 填充

    func testFillCoversAreaForTallerAspect() {
        // 4:3 → 宽度对齐 1920，高度 1440，上下各裁 180
        let rect = frame(.fill, CGSize(width: 1600, height: 1200))
        assertRect(rect, CGRect(x: 0, y: -180, width: 1920, height: 1440))
    }

    func testFillCoversAreaForWiderAspect() {
        // 21:9 2560×1080 → 高度对齐 1080，宽度 2560，左右各裁 320
        let rect = frame(.fill, CGSize(width: 2560, height: 1080))
        assertRect(rect, CGRect(x: -320, y: 0, width: 2560, height: 1080))
    }

    func testFillIsIndependentOfBackingScale() {
        let size = CGSize(width: 1000, height: 1000)
        assertRect(frame(.fill, size, scale: 1), frame(.fill, size, scale: 2))
        assertRect(frame(.fill, size), CGRect(x: 0, y: -420, width: 1920, height: 1920))
    }

    func testFillWithUnknownContentSizeFillsArea() {
        assertRect(frame(.fill, .zero), screen)
    }

    // MARK: - 适应

    func testFitAlwaysUsesWholeArea() {
        assertRect(frame(.fitToScreen, CGSize(width: 1600, height: 1200)), screen)
        assertRect(frame(.fitToScreen, .zero), screen)
    }
}
