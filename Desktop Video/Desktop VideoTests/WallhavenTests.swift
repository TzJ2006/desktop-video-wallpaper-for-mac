import XCTest
@testable import Desktop_Video

final class WallhavenFixture: URLProtocol {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")!

    override class func canInit(with request: URLRequest) -> Bool {
        dlog("Intercepting fixture request")
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        dlog("Using unmodified fixture request")
        return request
    }

    override func startLoading() {
        dlog("Serving offline search or download fixture")
        let url = request.url!
        let valid = """
            {"id":"abc123","purity":"sfw","resolution":"3840x2160","category":"general","views":1200,"favorites":80,"file_size":\(Self.png.count),
             "thumbs":{"small":"https://th.wallhaven.cc/small/ab/abc123.jpg","large":"https://th.wallhaven.cc/lg/ab/abc123.jpg"},
             "path":"https://w.wallhaven.cc/full/ab/wallhaven-abc123.png"}
            """
        let rejected = valid.replacingOccurrences(of: "sfw", with: "sketchy")
        let foreign = valid.replacingOccurrences(of: "w.wallhaven.cc", with: "example.invalid")
        let page = """
            {"meta":{"current_page":2,"last_page":3},"data":[\(valid),\(rejected),\(foreign)]}
            """
        let image = url.pathExtension == "png"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": image ? "image/png" : "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: image ? Self.png : Data(page.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { dlog("Stopping fixture") }
}

final class WallhavenTests: XCTestCase {
    func testSearchAndDownload() async throws {
        dlog("Verifying Wallhaven encoding, result filters and validated downloads")
        let query = "+海 & sky"
        let url = Wallhaven.searchURL(query, page: 2)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertTrue(items.contains(URLQueryItem(name: "q", value: query)))
        XCTAssertTrue(items.contains(URLQueryItem(name: "purity", value: "100")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "page", value: "2")))
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WallhavenFixture.self]
        let session = URLSession(configuration: config)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            session.invalidateAndCancel()
            try? FileManager.default.removeItem(at: directory)
        }
        let page = try await Wallhaven.search(query, page: 2, session: session)
        XCTAssertEqual(page.data.map(\.id), ["abc123"])
        let result = try XCTUnwrap(page.data.first)
        XCTAssertEqual(result.thumbs.preferred.absoluteString, "https://th.wallhaven.cc/lg/ab/abc123.jpg")
        let file = try await Wallhaven.download(result, session: session, directory: directory)
        XCTAssertEqual(try Data(contentsOf: file), WallhavenFixture.png)
        let reused = try await Wallhaven.download(result, session: session, directory: directory)
        XCTAssertEqual(file, reused)
        try Data(repeating: 0, count: WallhavenFixture.png.count).write(to: file)
        XCTAssertThrowsError(try Wallhaven.validate(file, for: result))
    }

    func testSearchOptionsAndEmptyQueryToplist() {
        let opts = Wallhaven.SearchOptions(sorting: .toplist, categories: "110", atleast: .uhd, ratios: .r16x9)
        let url = Wallhaven.searchURL("   ", page: 1, options: opts)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertFalse(items.contains { $0.name == "q" })
        XCTAssertTrue(items.contains(URLQueryItem(name: "sorting", value: "toplist")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "categories", value: "110")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "atleast", value: "3840x2160")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "ratios", value: "16x9")))
    }

    func testRandomSeedGenerationAndQueryParam() {
        let seed = Wallhaven.makeRandomSeed()
        XCTAssertEqual(seed.count, 6)
        XCTAssertNotNil(seed.range(of: "^[a-zA-Z0-9]{6}$", options: .regularExpression))

        let validOpts = Wallhaven.SearchOptions(sorting: .random, seed: seed)
        let validURL = Wallhaven.searchURL("", page: 1, options: validOpts)
        let validItems = URLComponents(url: validURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(validItems.contains(URLQueryItem(name: "sorting", value: "random")))
        XCTAssertTrue(validItems.contains(URLQueryItem(name: "seed", value: seed)))

        let invalidOpts = Wallhaven.SearchOptions(sorting: .random, seed: "bad!")
        let invalidURL = Wallhaven.searchURL("", page: 1, options: invalidOpts)
        let invalidItems = URLComponents(url: invalidURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertFalse(invalidItems.contains { $0.name == "seed" })
    }
}
