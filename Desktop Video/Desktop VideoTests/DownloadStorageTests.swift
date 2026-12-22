import XCTest
@testable import Desktop_Video

final class DownloadStorageTests: XCTestCase {
    func testCustomFolderDoesNotAdoptExistingData() throws {
        dlog("Testing custom download folder ownership")
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let personal = parent.appendingPathComponent("Packages/personal", isDirectory: true)
        try fm.createDirectory(at: personal, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }
        let managed = try DownloadStorageManager.managedFolder(in: parent, create: true)
        XCTAssertEqual(try DownloadStorageManager.managedFolder(in: parent, create: false), managed)
        DownloadStorageManager.purgeUnreferenced(root: managed, referencedURLStrings: [])
        XCTAssertTrue(fm.fileExists(atPath: personal.path))
        try fm.removeItem(at: managed)
        try fm.createDirectory(at: managed, withIntermediateDirectories: false)
        XCTAssertThrowsError(try DownloadStorageManager.managedFolder(in: parent, create: true))
        try fm.removeItem(at: managed)
        try fm.createSymbolicLink(at: managed, withDestinationURL: personal)
        XCTAssertThrowsError(try DownloadStorageManager.managedFolder(in: parent, create: true))
    }

    func testBoundaryAndPurgeOnlyDeletesUnreferencedManagedFiles() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("dv-storage-\(UUID().uuidString)", isDirectory: true)
        let downloads = tempRoot.appendingPathComponent("Downloads", isDirectory: true)
        let wallhaven = downloads.appendingPathComponent("Wallhaven", isDirectory: true)
        let subscriptions = downloads.appendingPathComponent("Subscriptions", isDirectory: true)
        let packages = downloads.appendingPathComponent("Packages", isDirectory: true)
        let resume = downloads.appendingPathComponent("Resume", isDirectory: true)
        let userLocalFile = tempRoot.appendingPathComponent("user-video.mp4")

        try fm.createDirectory(at: wallhaven, withIntermediateDirectories: true)
        try fm.createDirectory(at: subscriptions, withIntermediateDirectories: true)
        try fm.createDirectory(at: packages.appendingPathComponent("pkg-used"), withIntermediateDirectories: true)
        try fm.createDirectory(at: packages.appendingPathComponent("pkg-unused"), withIntermediateDirectories: true)
        try fm.createDirectory(at: resume, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let keptImage = wallhaven.appendingPathComponent("kept.png")
        let unusedImage = wallhaven.appendingPathComponent("unused.png")
        let unusedVideo = subscriptions.appendingPathComponent("unused.mp4")
        let keptPkgFile = packages.appendingPathComponent("pkg-used/index.html")
        let unusedPkgFile = packages.appendingPathComponent("pkg-unused/index.html")
        let resumeBlob = resume.appendingPathComponent("abc.resume")

        try Data(repeating: 1, count: 100).write(to: keptImage)
        try Data(repeating: 2, count: 200).write(to: unusedImage)
        try Data(repeating: 3, count: 300).write(to: unusedVideo)
        try Data(repeating: 4, count: 400).write(to: keptPkgFile)
        try Data(repeating: 5, count: 500).write(to: unusedPkgFile)
        try Data(repeating: 6, count: 600).write(to: resumeBlob)
        try Data(repeating: 7, count: 700).write(to: userLocalFile)

        // 边界检测：绝不将托管目录外的文件视为托管文件
        XCTAssertTrue(DownloadStorageManager.isManagedDownload(keptImage, root: downloads))
        XCTAssertFalse(DownloadStorageManager.isManagedDownload(userLocalFile, root: downloads))

        let refs: Set<String> = [
            keptImage.absoluteString,
            "dv-wallpaper://pkg-used/index.html",
            userLocalFile.absoluteString
        ]

        let before = DownloadStorageManager.inspect(root: downloads, referencedURLStrings: refs)
        XCTAssertEqual(before.wallhavenBytes, 300)
        XCTAssertEqual(before.subscriptionBytes, 300)
        XCTAssertEqual(before.packageBytes, 900)
        XCTAssertEqual(before.resumeBytes, 600)
        XCTAssertEqual(before.totalBytes, 2100)
        XCTAssertEqual(before.unreferencedBytes, 1600)
        XCTAssertEqual(before.unreferencedCount, 4)

        let purged = DownloadStorageManager.purgeUnreferenced(root: downloads, referencedURLStrings: refs)
        XCTAssertEqual(purged.removedCount, 4)
        XCTAssertEqual(purged.freedBytes, 1600)

        XCTAssertTrue(fm.fileExists(atPath: keptImage.path))
        XCTAssertTrue(fm.fileExists(atPath: keptPkgFile.path))
        XCTAssertTrue(fm.fileExists(atPath: userLocalFile.path))
        XCTAssertFalse(fm.fileExists(atPath: unusedImage.path))
        XCTAssertFalse(fm.fileExists(atPath: unusedVideo.path))
        XCTAssertFalse(fm.fileExists(atPath: unusedPkgFile.path))
        XCTAssertFalse(fm.fileExists(atPath: resumeBlob.path))
    }

    func testListDownloadedItemsAndSafeSingleFileDelete() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("dv-list-\(UUID().uuidString)", isDirectory: true)
        let downloads = tempRoot.appendingPathComponent("Downloads", isDirectory: true)
        let subs = downloads.appendingPathComponent("Subscriptions", isDirectory: true)
        let wallhaven = downloads.appendingPathComponent("Wallhaven", isDirectory: true)
        let outsideFile = tempRoot.appendingPathComponent("outside.mp4")

        try fm.createDirectory(at: subs, withIntermediateDirectories: true)
        try fm.createDirectory(at: wallhaven, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let videoFile = subs.appendingPathComponent("sample.mp4")
        let imageFile = wallhaven.appendingPathComponent("wallhaven-abc.png")
        let symlinkFile = subs.appendingPathComponent("link.mp4")
        try Data(repeating: 1, count: 120).write(to: videoFile)
        try Data(repeating: 2, count: 240).write(to: imageFile)
        try Data(repeating: 3, count: 360).write(to: outsideFile)
        try fm.createSymbolicLink(at: symlinkFile, withDestinationURL: outsideFile)

        let listed = DownloadStorageManager.listDownloadedItems(
            roots: [downloads],
            libraryURLStrings: [imageFile.absoluteString],
            activeURLStrings: [videoFile.absoluteString],
            otherReferencedURLStrings: [],
            titleLookup: [videoFile.path: "ALMA Time-lapse (1080p)"]
        )
        XCTAssertEqual(listed.count, 2)
        let listedVideo = try XCTUnwrap(listed.first { $0.mediaType == "video" })
        let listedImage = try XCTUnwrap(listed.first { $0.mediaType == "image" })
        XCTAssertEqual(listedVideo.displayName, "ALMA Time-lapse (1080p)")
        XCTAssertTrue(listedVideo.isActiveOnScreen)
        XCTAssertFalse(listedVideo.isInLibrary)
        XCTAssertEqual(listedImage.displayName, "wallhaven-abc.png")
        XCTAssertTrue(listedImage.isInLibrary)
        XCTAssertFalse(listedImage.isActiveOnScreen)

        // 拒绝删除托管目录以外的文件
        XCTAssertThrowsError(try DownloadStorageManager.deleteManagedFile(at: outsideFile, allowedRoots: [downloads]))
        XCTAssertTrue(fm.fileExists(atPath: outsideFile.path))

        // 允许删除托管目录内的文件
        let freed = try DownloadStorageManager.deleteManagedFile(at: videoFile, allowedRoots: [downloads])
        XCTAssertEqual(freed, 120)
        XCTAssertFalse(fm.fileExists(atPath: videoFile.path))
    }
}
