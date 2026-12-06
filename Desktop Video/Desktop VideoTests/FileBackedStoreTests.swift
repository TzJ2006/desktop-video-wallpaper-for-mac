import XCTest
@testable import Desktop_Video

private struct Box: Codable, Sendable, Equatable {
    var values: [Int]
}

/// FileBackedStore 指向临时目录：从不触碰真实的 Application Support。
final class FileBackedStoreTests: XCTestCase {
    private let storeName = "Store.json"

    @MainActor
    private func makeStore(in dir: URL, saveDelay: TimeInterval = 60) -> FileBackedStore<Box> {
        FileBackedStore<Box>(name: storeName, directory: dir, saveDelay: saveDelay)
    }

    private func readBox(_ url: URL) throws -> Box {
        try JSONDecoder().decode(Box.self, from: Data(contentsOf: url))
    }

    @MainActor
    func testFileURLIsInsideGivenDirectory() throws {
        let dir = try makeTemporaryDirectory()
        XCTAssertEqual(makeStore(in: dir).fileURL, dir.appendingPathComponent(storeName))
    }

    @MainActor
    func testMissingFile() throws {
        let dir = try makeTemporaryDirectory()
        let store = makeStore(in: dir)
        XCTAssertFalse(store.fileExists)
        guard case .missing = store.load() else { return XCTFail("expected .missing") }
        XCTAssertTrue(store.isLoadedSafely)
    }

    @MainActor
    func testWriteNowThenLoad() throws {
        let dir = try makeTemporaryDirectory()
        XCTAssertTrue(makeStore(in: dir).writeNow(Box(values: [1, 2, 3])))
        guard case .loaded(let box) = makeStore(in: dir).load() else { return XCTFail("expected .loaded") }
        XCTAssertEqual(box, Box(values: [1, 2, 3]))
    }

    @MainActor
    func testScheduleSaveIsDebouncedAndFlushWritesSynchronously() throws {
        let dir = try makeTemporaryDirectory()
        let store = makeStore(in: dir, saveDelay: 60)
        var current = Box(values: [1])
        store.scheduleSave { current }
        current = Box(values: [1, 2])
        store.scheduleSave { current }
        current = Box(values: [1, 2, 3])
        XCTAssertFalse(store.fileExists, "debounced save must not write immediately")

        store.flush()
        // flush 返回时文件已写入，且取的是最新快照
        XCTAssertEqual(try readBox(dir.appendingPathComponent(storeName)), Box(values: [1, 2, 3]))

        // 没有待写入时 flush 不写任何东西
        try FileManager.default.removeItem(at: dir.appendingPathComponent(storeName))
        store.flush()
        XCTAssertFalse(store.fileExists)
    }

    @MainActor
    func testWriteNowCancelsPendingDebouncedSave() throws {
        let dir = try makeTemporaryDirectory()
        let store = makeStore(in: dir, saveDelay: 60)
        store.scheduleSave { Box(values: [9]) }
        XCTAssertTrue(store.writeNow(Box(values: [1])))
        store.flush()
        XCTAssertEqual(try readBox(dir.appendingPathComponent(storeName)), Box(values: [1]))
    }

    @MainActor
    func testCorruptFileIsMovedAsideAndNotOverwritten() throws {
        let dir = try makeTemporaryDirectory()
        let fileURL = dir.appendingPathComponent(storeName)
        let garbage = Data("{ this is not json".utf8)
        try garbage.write(to: fileURL)

        let store = makeStore(in: dir)
        guard case .corrupt = store.load() else { return XCTFail("expected .corrupt") }
        XCTAssertFalse(store.isLoadedSafely)

        let backup = dir.appendingPathComponent(storeName + ".corrupt")
        XCTAssertEqual(try Data(contentsOf: backup), garbage, "corrupt original preserved as .corrupt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // 移走成功后允许写入新文件，但备份保持原样
        XCTAssertTrue(store.writeNow(Box(values: [7])))
        XCTAssertEqual(try readBox(fileURL), Box(values: [7]))
        XCTAssertEqual(try Data(contentsOf: backup), garbage)
    }

    @MainActor
    func testCorruptFileThatCannotBeMovedDisablesWrites() throws {
        let dir = try makeTemporaryDirectory()
        let fileURL = dir.appendingPathComponent(storeName)
        let garbage = Data("garbage".utf8)
        try garbage.write(to: fileURL)
        // 目录只读：无法把损坏文件移到 .corrupt
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        let store = makeStore(in: dir)
        guard case .corrupt = store.load() else { return XCTFail("expected .corrupt") }
        XCTAssertFalse(store.writeNow(Box(values: [1])), "writes must be disabled")
        store.scheduleSave { Box(values: [2]) }
        store.flush()
        XCTAssertEqual(try Data(contentsOf: fileURL), garbage, "corrupt data must never be overwritten")
    }
}
