import XCTest
@testable import Desktop_Video

final class SlideshowOrderTests: XCTestCase {
    func testSequentialOrder() {
        XCTAssertEqual(SlideshowController.makeOrder(count: 5, random: false, avoidingFirst: nil), [0, 1, 2, 3, 4])
        XCTAssertEqual(SlideshowController.makeOrder(count: 5, random: false, avoidingFirst: 0), [0, 1, 2, 3, 4],
                       "sequential order is never rearranged")
        XCTAssertEqual(SlideshowController.makeOrder(count: 0, random: false, avoidingFirst: nil), [])
    }

    func testShuffleIsAPermutation() {
        // 随机顺序是一个排列：一轮内每项恰好出现一次，不会在用完前重复
        for count in [1, 2, 3, 10, 57] {
            for _ in 0..<50 {
                let order = SlideshowController.makeOrder(count: count, random: true, avoidingFirst: nil)
                XCTAssertEqual(order.sorted(), Array(0..<count))
            }
        }
        XCTAssertEqual(SlideshowController.makeOrder(count: 0, random: true, avoidingFirst: 3), [])
    }

    func testShuffleAvoidsRepeatingLastShownItemAcrossRounds() {
        for count in [2, 3, 7] {
            for last in 0..<count {
                for _ in 0..<100 {
                    let order = SlideshowController.makeOrder(count: count, random: true, avoidingFirst: last)
                    XCTAssertNotEqual(order.first, last)
                    XCTAssertEqual(order.sorted(), Array(0..<count))
                }
            }
        }
        // 只有一项时无法避免
        XCTAssertEqual(SlideshowController.makeOrder(count: 1, random: true, avoidingFirst: 0), [0])
    }
}
