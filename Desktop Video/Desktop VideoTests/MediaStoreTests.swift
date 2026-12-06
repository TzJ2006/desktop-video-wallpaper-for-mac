import XCTest
@testable import Desktop_Video

/// HistoryStore / LibraryStore 的隔离实例（临时目录、不联动任何单例）。
final class HistoryStoreTests: XCTestCase {
    private func url(_ i: Int) -> URL { URL(fileURLWithPath: "/tmp/dv-tests/video-\(i).mp4") }

    @MainActor
    private func makeHistory(_ dir: URL) -> HistoryStore {
        HistoryStore(isolatedIn: dir, saveDelay: 60)
    }

    @MainActor
    func testOneRecordPerURLPerScreen() throws {
        let history = makeHistory(try makeTemporaryDirectory())
        history.record(url: url(1), contentType: "video", screenID: "A")
        history.record(url: url(1), contentType: "video", screenID: "A")
        XCTAssertEqual(history.records.count, 1)

        history.record(url: url(2), contentType: "video", screenID: "A")
        history.record(url: url(1), contentType: "video", screenID: "A")
        XCTAssertEqual(history.records(for: "A").map(\.urlString), [url(1), url(2)].map(\.absoluteString))
        XCTAssertEqual(history.records.count, 2)

        // 另一块屏幕独立保存同一 URL
        history.record(url: url(1), contentType: "video", screenID: "B")
        XCTAssertEqual(history.records.count, 3)
        XCTAssertEqual(history.records(for: "B").map(\.urlString), [url(1).absoluteString])
    }

    @MainActor
    func testCapOf100PerScreen() throws {
        let history = makeHistory(try makeTemporaryDirectory())
        for i in 0..<5 { history.record(url: url(1000 + i), contentType: "image", screenID: "B") }
        for i in 0..<105 { history.record(url: url(i), contentType: "video", screenID: "A") }

        let onA = history.records.filter { $0.screenID == "A" }
        XCTAssertEqual(onA.count, history.maxPerScreen)
        XCTAssertEqual(history.maxPerScreen, 100)
        XCTAssertEqual(onA.first?.urlString, url(104).absoluteString, "newest first")
        for i in 0..<5 { XCTAssertFalse(history.contains(urlString: url(i).absoluteString), "oldest \(i) trimmed") }
        XCTAssertTrue(history.contains(urlString: url(5).absoluteString))
        XCTAssertEqual(history.records.filter { $0.screenID == "B" }.count, 5, "other screen untouched")
    }

    @MainActor
    func testRemoveAndClear() throws {
        let history = makeHistory(try makeTemporaryDirectory())
        history.record(url: url(1), contentType: "video", screenID: "A")
        history.record(url: url(1), contentType: "video", screenID: "B")
        history.record(url: url(2), contentType: "video", screenID: "B")
        history.remove(urlString: url(1).absoluteString, screenID: "A")
        XCTAssertEqual(history.records.count, 2)
        history.clear(screenID: "B")
        XCTAssertTrue(history.records.isEmpty)
    }

    @MainActor
    func testFlushPersistsAndReloads() throws {
        let dir = try makeTemporaryDirectory()
        let history = makeHistory(dir)
        history.record(url: url(1), contentType: "video", screenID: "A")
        history.record(url: url(2), contentType: "image", screenID: "B")
        history.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("History.json").path))

        let reloaded = makeHistory(dir)
        XCTAssertEqual(Set(reloaded.records.map(\.id)), Set(history.records.map(\.id)))
    }
}

final class LibraryStoreTests: XCTestCase {
    private func url(_ i: Int) -> URL { URL(fileURLWithPath: "/tmp/dv-tests/item-\(i).png") }

    @MainActor
    private func makeStores(_ dir: URL) -> (LibraryStore, HistoryStore) {
        let history = HistoryStore(isolatedIn: dir, saveDelay: 60)
        return (LibraryStore(isolatedIn: dir, history: history, saveDelay: 60), history)
    }

    private func batch(_ range: Range<Int>) -> [(url: URL, contentType: String)] {
        range.map { (url: url($0), contentType: "image") }
    }

    @MainActor
    func testCapNeverEvictsExistingItemsAndReportsSkipped() throws {
        let (library, _) = makeStores(try makeTemporaryDirectory())
        XCTAssertEqual(library.maxItems, 1000)
        XCTAssertEqual(library.addMany(batch(0..<998)), 0)
        XCTAssertEqual(library.count, 998)
        let before = Set(library.items.map(\.urlString))

        // 2 个已存在 + 5 个新条目：只放得下 2 个新的
        let skipped = library.addMany(batch(996..<998) + batch(2000..<2005))
        XCTAssertEqual(skipped, 3)
        XCTAssertEqual(library.count, 1000)
        XCTAssertTrue(before.isSubset(of: Set(library.items.map(\.urlString))), "existing items kept")
        XCTAssertTrue(library.contains(urlString: url(2000).absoluteString))
        XCTAssertTrue(library.contains(urlString: url(2001).absoluteString))
        XCTAssertFalse(library.contains(urlString: url(2002).absoluteString))

        // 已满：新条目加不进，已存在的仍返回 true
        XCTAssertFalse(library.add(url: url(3000), contentType: "image"))
        XCTAssertTrue(library.add(url: url(0), contentType: "image"))
        XCTAssertEqual(library.addMany(batch(4000..<4003)), 3)
        XCTAssertEqual(library.count, 1000)
    }

    @MainActor
    func testSelectImportableWhenNearlyFull() throws {
        let (library, _) = makeStores(try makeTemporaryDirectory())
        library.addMany(batch(0..<999))
        let result = library.selectImportable([url(0), url(5000), url(5001), url(5000), url(5002)])
        XCTAssertEqual(result.accepted, [url(0), url(5000)])
        XCTAssertEqual(result.skipped, 2)
    }

    @MainActor
    func testAddManyDeduplicatesWithinBatch() throws {
        let (library, _) = makeStores(try makeTemporaryDirectory())
        XCTAssertEqual(library.addMany(batch(0..<3) + batch(0..<3)), 0)
        XCTAssertEqual(library.count, 3)
    }

    @MainActor
    func testImportingItemThatOnlyExistsInHistoryAddsIt() throws {
        let (library, history) = makeStores(try makeTemporaryDirectory())
        history.record(url: url(42), contentType: "image", screenID: "A")
        XCTAssertFalse(library.contains(urlString: url(42).absoluteString))

        XCTAssertEqual(library.addMany(batch(42..<43)), 0)
        XCTAssertTrue(library.contains(urlString: url(42).absoluteString))
        let item = try XCTUnwrap(library.items.first { $0.urlString == url(42).absoluteString })
        XCTAssertEqual(item.lastUsedAt, history.lastUsed(urlString: url(42).absoluteString), "keeps history time")
        XCTAssertNotNil(item.lastUsedAt)

        // 单个添加同样保留历史中的使用时间
        history.record(url: url(43), contentType: "image", screenID: "A")
        XCTAssertTrue(library.add(url: url(43), contentType: "image"))
        XCTAssertNotNil(library.items.first { $0.urlString == url(43).absoluteString }?.lastUsedAt)
    }

    @MainActor
    func testNewestFirstAndRemove() throws {
        let (library, _) = makeStores(try makeTemporaryDirectory())
        library.addMany(batch(0..<3))
        XCTAssertEqual(library.items.map(\.urlString), [url(2), url(1), url(0)].map(\.absoluteString))
        library.remove(library.items[1])
        XCTAssertEqual(library.items.map(\.urlString), [url(2), url(0)].map(\.absoluteString))
        XCTAssertFalse(library.contains(urlString: url(1).absoluteString))
    }

    @MainActor
    func testFlushPersistsAndReloads() throws {
        let dir = try makeTemporaryDirectory()
        let (library, history) = makeStores(dir)
        library.addMany(batch(0..<10))
        library.flush()
        let reloaded = LibraryStore(isolatedIn: dir, history: history, saveDelay: 60)
        XCTAssertEqual(reloaded.items, library.items)
    }

    @MainActor
    func testSortOrders() {
        let old = Date(timeIntervalSince1970: 1_000)
        let new = Date(timeIntervalSince1970: 2_000)
        let a = LibraryItem(urlString: "file:///b/alpha.png", contentType: "image", addedAt: new, lastUsedAt: nil)
        let b = LibraryItem(urlString: "file:///a/Beta.png", contentType: "image", addedAt: old, lastUsedAt: old)
        let c = LibraryItem(urlString: "https://www.example.com/x", contentType: "web", addedAt: old, lastUsedAt: new)
        let items = [b, c, a]
        XCTAssertEqual(LibraryStore.sort(items, by: .nameAsc).map(\.displayName), ["alpha.png", "Beta.png", "www.example.com"])
        XCTAssertEqual(LibraryStore.sort(items, by: .nameDesc).map(\.displayName), ["www.example.com", "Beta.png", "alpha.png"])
        XCTAssertEqual(LibraryStore.sort(items, by: .recentAdd).first, a)
        XCTAssertEqual(LibraryStore.sort(items, by: .recentUse), [c, b, a], "never used sorts last")
    }
}
