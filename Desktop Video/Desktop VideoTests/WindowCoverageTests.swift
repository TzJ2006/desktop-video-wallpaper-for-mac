import XCTest
@testable import Desktop_Video

final class WindowCoverageTests: XCTestCase {
    private let target = CGRect(x: 100, y: 100, width: 400, height: 300)

    func testNoWindowsIsNotCovered() {
        XCTAssertFalse(WindowCoverage.isCovered(target, by: []))
    }

    func testSingleLargerWindowCovers() {
        XCTAssertTrue(WindowCoverage.isCovered(target, by: [target.insetBy(dx: -10, dy: -10)]))
        XCTAssertTrue(WindowCoverage.isCovered(target, by: [target]))
    }

    func testPartialWindowDoesNotCover() {
        XCTAssertFalse(WindowCoverage.isCovered(target, by: [CGRect(x: 0, y: 0, width: 300, height: 600)]))
    }

    func testTwoWindowsSideBySideCover() {
        let left = CGRect(x: 0, y: 0, width: 320, height: 600)
        let right = CGRect(x: 300, y: 50, width: 400, height: 500)
        XCTAssertTrue(WindowCoverage.isCovered(target, by: [left, right]))
    }

    func testGapBetweenWindowsIsNotCovered() {
        let left = CGRect(x: 0, y: 0, width: 290, height: 600)
        let right = CGRect(x: 300, y: 0, width: 400, height: 600)
        XCTAssertFalse(WindowCoverage.isCovered(target, by: [left, right]))
    }

    func testFourQuadrantsWithHoleInCorner() {
        let quads = [
            CGRect(x: 0, y: 0, width: 300, height: 250), CGRect(x: 300, y: 0, width: 300, height: 250),
            CGRect(x: 0, y: 250, width: 300, height: 250),
        ]
        XCTAssertFalse(WindowCoverage.isCovered(target, by: quads))
        XCTAssertTrue(WindowCoverage.isCovered(target, by: quads + [CGRect(x: 290, y: 240, width: 300, height: 300)]))
    }

    func testEmptyTargetIsNotCovered() {
        XCTAssertFalse(WindowCoverage.isCovered(.zero, by: [target]))
    }

    func testSubtractKeepsAreaOutsideCover() {
        let pieces = WindowCoverage.subtract(CGRect(x: 200, y: 150, width: 100, height: 100), from: target)
        let area = pieces.reduce(0) { $0 + $1.width * $1.height }
        XCTAssertEqual(area, 400 * 300 - 100 * 100, accuracy: 1e-6)
    }

    func testAppKitToCoreGraphicsFlip() {
        // 主屏高 1117：AppKit 底边 y=209、高 699 的矩形，顶边距屏幕顶端 1117-908=209
        let rect = WindowCoverage.cgRect(fromAppKit: CGRect(x: 324, y: 209, width: 1080, height: 699), primaryScreenHeight: 1117)
        XCTAssertEqual(rect, CGRect(x: 324, y: 209, width: 1080, height: 699))
        // 主屏上方的副屏（AppKit y 为正且超过主屏高度）在 CoreGraphics 里 y 为负
        let upper = WindowCoverage.cgRect(fromAppKit: CGRect(x: 0, y: 1117, width: 100, height: 100), primaryScreenHeight: 1117)
        XCTAssertEqual(upper.minY, -100)
    }
}
