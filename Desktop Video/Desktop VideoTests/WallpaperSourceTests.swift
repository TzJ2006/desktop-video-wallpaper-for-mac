import AVFoundation
import CryptoKit
import XCTest
@testable import Desktop_Video

private final class TransferBehaviorFixture: URLProtocol {
    static var handler: ((URLRequest) -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (status, headers, body) = handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        if (300...399).contains(status), let loc = headers["Location"], let next = URL(string: loc) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class WallpaperSourceTests: XCTestCase {
    private let root = URL(string: "https://example.invalid/collection/")!

    func testSubscriptionFiltersUnsafeAndDuplicateEntries() async throws {
        dlog("Testing v1 parsing and local search")
        let source = try await WallpaperSource.load(root) { url in
            XCTAssertEqual(url.lastPathComponent, "manifest.json")
            return Data("""
            {"name":"Scenes","version":1,"wallpapers":[
                {"id":"1","title":"Sea","type":"video","url":"media/sea.mp4","author":"Lin","tags":["Ocean"]},
                {"id":"2","title":"Stars","type":"web","url":"https://example.org/"},
                {"id":"3","title":"Rain","type":"image","url":"rain.gif"},
                {"id":"1","title":"Copy","type":"video","url":"copy.mp4"},
                {"id":"4","title":"Bad","type":"web","url":"javascript:alert(1)"},
                {"id":"5","title":"Bad","type":"image","url":"file:///image.jpg"},
                {"id":"6","title":"Bad","type":"video","url":"movie.exe"}
            ]}
            """.utf8)
        }
        XCTAssertEqual(source.items.map(\.id), ["1", "2", "3"])
        XCTAssertEqual(source.items.first?.variants.first?.url, root.appendingPathComponent("media/sea.mp4"))
        XCTAssertEqual(source.items.filter { $0.matches("oCEan") }.count, 1)
        XCTAssertEqual(source.items.filter { $0.matches("Lin") }.count, 1)
        let reopened = try JSONDecoder().decode(WallpaperSource.self, from: JSONEncoder().encode(source))
        XCTAssertEqual(reopened.items.map(\.id), source.items.map(\.id))
    }

    func testAerialVariantsAndAttribution() async throws {
        dlog("Testing two-file Aerial source and quality order")
        let source = try await WallpaperSource.load(root) { url in
            if url.lastPathComponent == "manifest.json" {
                return Data(#"{"name":"Aerial","manifestUrl":"lists/entries.json","local":false,"license":"license.txt"}"#.utf8)
            }
            XCTAssertEqual(url.lastPathComponent, "entries.json")
            return Data("""
            {"assets":[{"id":"sea1","title":"Coast","scene":"sea","timeOfDay":"sunset",
              "url-4K-HDR":"4k.mov","url-1080-H264":"sd.mov","url-1080-SDR":"","url-4K-SDR":"https://cdn.example.org/hd.mp4"}]}
            """.utf8)
        }
        let entry = try XCTUnwrap(source.items.first)
        XCTAssertEqual(entry.variants.map(\.label), ["1080-H264", "4K-SDR", "4K-HDR"])
        XCTAssertEqual(entry.variants.first?.url.absoluteString, "https://example.invalid/collection/lists/sd.mov")
        XCTAssertEqual(entry.licenseURL, root.appendingPathComponent("license.txt"))
        XCTAssertTrue(entry.matches("sunset"))
    }

    func testCuratedSnapshotAndEnhancedFields() throws {
        let snapshot = try XCTUnwrap(CuratedCatalog.offlineSnapshot)
        XCTAssertGreaterThanOrEqual(snapshot.items.count, 4)
        let first = try XCTUnwrap(snapshot.items.first)
        XCTAssertEqual(first.type, "video")
        for item in snapshot.items {
            XCTAssertEqual(item.thumbnail?.host, "www.eso.org")
            XCTAssertTrue(item.variants.contains { $0.url.path.contains("/hd_1080p25_screen/") })
        }
        XCTAssertEqual(first.variants.count, 2)
        XCTAssertEqual(first.license, "CC BY 4.0")
        XCTAssertTrue(first.matchesCategory(.cosmos))
        XCTAssertTrue(first.matchesCategory(.video))
        XCTAssertFalse(CuratedCatalog.recommendedFeeds.contains {
            $0.url.lastPathComponent == "subscription.example.json"
        })
    }

    func testInvalidSourceNeverRequestsInsecureURL() async throws {
        dlog("Checking feed transport restrictions")
        XCTAssertNil(WallpaperSource.https("http://example.org"))
        XCTAssertNil(WallpaperSource.https("https://name:pass@example.org/feed"))
        do {
            _ = try await WallpaperSource.load(root) { url in
                XCTAssertEqual(url.scheme, "https")
                return Data(#"{"name":"Aerial","manifestUrl":"file:///outside.json"}"#.utf8)
            }
            XCTFail("Expected an invalid URL")
        } catch let error as URLError { XCTAssertEqual(error.code, .badURL) }
    }

    func testMetadataSymlinksAreRejectedBeforeParsing() throws {
        dlog("Checking metadata isolation")
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("scene")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        try Data("<html></html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let external = root.appendingPathComponent("outside.json")
        try Data("{}".utf8).write(to: external)
        for name in ["LivelyInfo.json", "LivelyProperties.json"] {
            let link = folder.appendingPathComponent(name)
            try manager.createSymbolicLink(at: link, withDestinationURL: external)
            XCTAssertThrowsError(try WebWallpaperPackage.load(from: folder))
            try manager.removeItem(at: link)
        }
    }

    func testPreviewImageDecodesOnlyValidImages() async throws {
        dlog("Testing bounded preview decoding and malformed responses")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WallhavenFixture.self]
        let image = try await SourceTransfer.previewImage(root.appendingPathComponent("cover.png"), configuration: config)
        XCTAssertEqual(image.width, 1)
        do {
            _ = try await SourceTransfer.previewImage(root.appendingPathComponent("error.json"), configuration: config)
            XCTFail("Expected invalid image rejection")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .cannotDecodeContentData)
        }
    }

    func testMediaTransferAndReuse() async throws {
        dlog("Testing subscription download, validation and reuse")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let resumeDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: resumeDir)
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WallhavenFixture.self]
        let url = root.appendingPathComponent("art.png")
        let first = try await SourceTransfer.download(url, type: "image", directory: directory, configuration: config, resumeDirectory: resumeDir) { _ in }
        XCTAssertEqual(try Data(contentsOf: first), WallhavenFixture.png)
        let second = try await SourceTransfer.download(url, type: "image", directory: directory, configuration: config, resumeDirectory: resumeDir) { _ in }
        XCTAssertEqual(first, second)
        do {
            try await SourceTransfer.validate(first, type: "video")
            XCTFail("An image cannot be imported as a video")
        } catch { XCTAssertTrue(error is URLError || error is AVError) }
    }

    func testSHA256AndMirrorFallbackAndRedirectSafety() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let resumeDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: resumeDir)
            TransferBehaviorFixture.handler = nil
        }

        let goodSHA = SHA256.hash(data: WallhavenFixture.png).map { String(format: "%02x", $0) }.joined()
        let primary = URL(string: "https://primary.invalid/img.png")!
        let mirror = URL(string: "https://mirror.invalid/img.png")!

        TransferBehaviorFixture.handler = { req in
            if req.url?.host == "primary.invalid" { return (500, [:], Data()) }
            return (200, ["Content-Type": "image/png"], WallhavenFixture.png)
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TransferBehaviorFixture.self]

        // 镜像回退 + SHA-256 验证通过
        let file = try await SourceTransfer.download(
            primary, type: "image", directory: dir, configuration: config,
            mirrors: [mirror], expectedSHA256: goodSHA, resumeDirectory: resumeDir
        ) { _ in }
        XCTAssertEqual(try Data(contentsOf: file), WallhavenFixture.png)

        // 错误 SHA-256 被拒绝
        let badPrimary = URL(string: "https://mirror.invalid/badsha.png")!
        do {
            _ = try await SourceTransfer.download(
                badPrimary, type: "image", directory: dir, configuration: config,
                expectedSHA256: String(repeating: "0", count: 64), resumeDirectory: resumeDir
            ) { _ in }
            XCTFail("Expected SHA-256 mismatch failure")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotDecodeContentData)
        }

        // 拒绝 HTTP 降级重定向
        let httpsURL = URL(string: "https://redirect.invalid/feed.json")!
        TransferBehaviorFixture.handler = { req in
            if req.url?.host == "redirect.invalid" {
                return (302, ["Location": "http://insecure.invalid/feed.json"], Data())
            }
            return (200, ["Content-Type": "application/json"], Data("{}".utf8))
        }
        do {
            _ = try await SourceTransfer.index(httpsURL, configuration: config)
            XCTFail("Expected HTTP downgrade redirect to be rejected")
        } catch {
            // Expected failure
        }
    }
}
