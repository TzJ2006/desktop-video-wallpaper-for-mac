import XCTest
@testable import Desktop_Video

final class WallpaperScaleModeTests: XCTestCase {
    private func roundTrip(_ mode: WallpaperScaleMode) throws -> WallpaperScaleMode {
        try JSONDecoder().decode(WallpaperScaleMode.self, from: JSONEncoder().encode(mode))
    }

    private func decode(_ json: String) throws -> WallpaperScaleMode {
        try JSONDecoder().decode(WallpaperScaleMode.self, from: Data(json.utf8))
    }

    // MARK: - Codable

    func testCodableRoundTrip() throws {
        XCTAssertEqual(try roundTrip(.fitToScreen), .fitToScreen)
        XCTAssertEqual(try roundTrip(.fill), .fill)
        XCTAssertEqual(try roundTrip(.custom(percent: 100)), .custom(percent: 100))
        XCTAssertEqual(try roundTrip(.custom(percent: 37.5)), .custom(percent: 37.5))
    }

    func testEncodedForm() throws {
        let fit = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WallpaperScaleMode.fitToScreen)) as? [String: Any]
        XCTAssertEqual(fit?["mode"] as? String, "fit")
        XCTAssertNil(fit?["percent"])
        let fill = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WallpaperScaleMode.fill)) as? [String: Any]
        XCTAssertEqual(fill?["mode"] as? String, "fill")
        let custom = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WallpaperScaleMode.custom(percent: 250))) as? [String: Any]
        XCTAssertEqual(custom?["mode"] as? String, "custom")
        XCTAssertEqual(custom?["percent"] as? Double, 250)
    }

    func testCodableClampsOutOfRangePercent() throws {
        XCTAssertEqual(try roundTrip(.custom(percent: 1000)), .custom(percent: 400))
        XCTAssertEqual(try roundTrip(.custom(percent: 1)), .custom(percent: 10))
        XCTAssertEqual(try decode(#"{"mode":"custom","percent":5}"#), .custom(percent: 10))
        XCTAssertEqual(try decode(#"{"mode":"custom","percent":9999}"#), .custom(percent: 400))
    }

    func testDecodeCustomWithoutPercentDefaultsTo100() throws {
        XCTAssertEqual(try decode(#"{"mode":"custom"}"#), .custom(percent: 100))
    }

    func testDecodeUnknownModeFallsBackToFit() throws {
        XCTAssertEqual(try decode(#"{"mode":"stretch"}"#), .fitToScreen)
    }

    func testDecodeMissingModeThrows() {
        XCTAssertThrowsError(try decode(#"{"percent":50}"#))
    }

    // MARK: - 夹紧与派生属性

    func testClamp() {
        XCTAssertEqual(WallpaperScaleMode.clamp(5), 10)
        XCTAssertEqual(WallpaperScaleMode.clamp(10), 10)
        XCTAssertEqual(WallpaperScaleMode.clamp(123), 123)
        XCTAssertEqual(WallpaperScaleMode.clamp(400), 400)
        XCTAssertEqual(WallpaperScaleMode.clamp(401), 400)
        XCTAssertEqual(WallpaperScaleMode.clamp(-50), 10)
    }

    func testDerivedProperties() {
        XCTAssertFalse(WallpaperScaleMode.fitToScreen.isCustom)
        XCTAssertFalse(WallpaperScaleMode.fill.isCustom)
        XCTAssertTrue(WallpaperScaleMode.custom(percent: 50).isCustom)

        XCTAssertEqual(WallpaperScaleMode.fitToScreen.percent, 100)
        XCTAssertEqual(WallpaperScaleMode.fill.percent, 100)
        XCTAssertEqual(WallpaperScaleMode.custom(percent: 500).percent, 400)

        XCTAssertEqual(WallpaperScaleMode.fitToScreen.webPageZoom, 1.0)
        XCTAssertEqual(WallpaperScaleMode.fill.webPageZoom, 1.0)
        XCTAssertEqual(WallpaperScaleMode.custom(percent: 150).webPageZoom, 1.5, accuracy: 1e-9)
        XCTAssertEqual(WallpaperScaleMode.custom(percent: 1).webPageZoom, 0.1, accuracy: 1e-9)
    }

    // MARK: - ScreenConfig

    func testScreenConfigRoundTrip() throws {
        var config = ScreenConfig()
        config.lastURL = "file:///tmp/a%20b.mp4"
        config.lastType = .video
        config.scale = .custom(percent: 75)
        config.volume = 0.25
        config.lastCustomPercent = 75
        let decoded = try JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(decoded, config)
        XCTAssertEqual(decoded.lastContentURL?.lastPathComponent, "a b.mp4")
    }

    func testScreenConfigFromEmptyJSONHasNoScale() throws {
        let decoded = try JSONDecoder().decode(ScreenConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, ScreenConfig())
        XCTAssertNil(decoded.scale, "never saved → nil (callers default to .fill)")
    }

    // MARK: - 旧扁平键迁移（隔离的 UserDefaults 套件）

    private let sid = "TEST-SCREEN-UUID"

    func testLegacyNoKeysIsNil() {
        let defaults = makeIsolatedDefaults()
        XCTAssertNil(LegacyScreenKeys.legacyScale(sid, defaults: defaults))
    }

    func testLegacyOnlyStretchIsFit() {
        for value in [true, false] {
            let defaults = makeIsolatedDefaults()
            defaults.set(value, forKey: "stretch-\(sid)")
            XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .fitToScreen, "stretch=\(value)")
        }
    }

    func testLegacyScaleFillTrueIsFill() {
        let defaults = makeIsolatedDefaults()
        defaults.set(true, forKey: "scaleFill-\(sid)")
        // scaleFill 优先于其它键
        defaults.set(true, forKey: "scaleCustom-\(sid)")
        defaults.set(200, forKey: "zoomPercent-\(sid)")
        defaults.set(true, forKey: "stretch-\(sid)")
        XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .fill)
    }

    func testLegacyScaleFillFalseIsIgnored() {
        let defaults = makeIsolatedDefaults()
        defaults.set(false, forKey: "scaleFill-\(sid)")
        XCTAssertNil(LegacyScreenKeys.legacyScale(sid, defaults: defaults))
    }

    func testLegacyScaleCustom() {
        let defaults = makeIsolatedDefaults()
        defaults.set(true, forKey: "scaleCustom-\(sid)")
        defaults.set(250.0, forKey: "zoomPercent-\(sid)")
        XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .custom(percent: 250))

        defaults.set(9000, forKey: "zoomPercent-\(sid)")
        XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .custom(percent: 400))

        defaults.removeObject(forKey: "zoomPercent-\(sid)")
        XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .custom(percent: 100))
    }

    func testLegacyScaleCustomFalseIsFit() {
        let defaults = makeIsolatedDefaults()
        defaults.set(false, forKey: "scaleCustom-\(sid)")
        defaults.set(250.0, forKey: "zoomPercent-\(sid)")
        XCTAssertEqual(LegacyScreenKeys.legacyScale(sid, defaults: defaults), .fitToScreen)
    }

    func testLegacyKeysOfOtherScreenAreIgnored() {
        let defaults = makeIsolatedDefaults()
        defaults.set(true, forKey: "scaleFill-OTHER")
        defaults.set(true, forKey: "stretch-OTHER")
        XCTAssertNil(LegacyScreenKeys.legacyScale(sid, defaults: defaults))
    }
}
