import XCTest
import WebKit
@testable import Desktop_Video

@MainActor
final class OfflineSceneTests: XCTestCase {
    func testAllTwelveScenesLoadAndIsolateInWebKit() async throws {
        dlog("Checking all 12 bundled scene modules, density scaling, CSP isolation, and freeze/pause")
        XCTAssertEqual(OfflineScene.allCases.count, 12)
        XCTAssertEqual(OfflineScene.waves.package?.propertiesDocument?.properties.count, 4)

        let freezeChecked: Set<OfflineScene> = [.waves, .fluid, .aurora, .pixelcity]

        for scene in OfflineScene.allCases {
            let renderer = WebRenderer(url: scene.url, scale: .fitToScreen, volume: 0,
                                       frame: CGRect(x: 0, y: 0, width: 640, height: 360), screenID: "test-\(scene.rawValue)")
            let view = renderer.webView
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView?.addSubview(view)
            window.ignoresMouseEvents = true
            window.orderBack(nil)
            defer {
                renderer.invalidate()
                window.orderOut(nil)
            }
            renderer.load()
            for _ in 0..<100 {
                try await Task.sleep(for: .milliseconds(50))
                if (try? await view.evaluateJavaScript("window.sceneFrames > 0") as? Bool) == true { break }
            }
            let status = try await view.evaluateJavaScript("String(window.sceneFrames) + ':' + document.body.innerText")
            print("Offline scene \(scene.rawValue) \(String(describing: status))")
            let ready = try await view.evaluateJavaScript("window.sceneFrames > 0 && !!document.querySelector('canvas')")
            XCTAssertEqual(ready as? Bool, true, scene.rawValue)

            OfflineScene.update(view, values: ["density": 50], paused: false)
            let width = try await view.evaluateJavaScript("document.querySelector('canvas')?.width")
            XCTAssertEqual(width as? Int, 320, scene.rawValue)

            if freezeChecked.contains(scene) {
                renderer.didFinishNavigation()
                try await Task.sleep(for: .milliseconds(200))
                renderer.setMediaSuspended(true)
                let before = try await view.evaluateJavaScript("window.sceneFrames")
                try await Task.sleep(for: .milliseconds(1350))
                let after = try await view.evaluateJavaScript("window.sceneFrames")
                XCTAssertEqual(before as? Int, after as? Int, "Freeze failed to stop rAF for \(scene.rawValue)")
                XCTAssertTrue(view.isHidden, scene.rawValue)
                renderer.setMediaSuspended(false)
                XCTAssertFalse(view.isHidden, scene.rawValue)
                try await Task.sleep(for: .milliseconds(350))
                let count = try await view.evaluateJavaScript("window.sceneFrames")
                XCTAssertGreaterThan(try XCTUnwrap(count as? Int), try XCTUnwrap(after as? Int), scene.rawValue)
                let resumed = try await view.evaluateJavaScript("window.scenePaused")
                XCTAssertEqual(resumed as? Bool, false, scene.rawValue)
            }

            let blocked: String = await withCheckedContinuation { continuation in
                view.callAsyncJavaScript("""
                    return await new Promise(resolve => {
                        document.addEventListener('securitypolicyviolation', e => resolve(e.effectiveDirective), {once:true});
                        fetch('https://example.invalid/no-network').catch(() => {});
                        setTimeout(() => resolve('timeout'), 1000);
                    })
                    """, arguments: [:], in: nil, in: .page) { result in
                    continuation.resume(returning: (try? result.get() as? String) ?? "failed")
                }
            }
            XCTAssertEqual(blocked, "connect-src", scene.rawValue)
        }
    }

    func testSceneFilteringAndReverseLookup() {
        XCTAssertEqual(OfflineScene.from(url: OfflineScene.aurora.url), .aurora)
        XCTAssertEqual(OfflineScene.from(url: OfflineScene.pixelcity.url), .pixelcity)
        XCTAssertNil(OfflineScene.from(url: URL(string: "https://example.org/")!))
        XCTAssertTrue(OfflineScene.aurora.matches("极光"))
        XCTAssertTrue(OfflineScene.fluid.matches("WebGL"))
        XCTAssertTrue(OfflineScene.chronos.matches("clock"))
        XCTAssertFalse(OfflineScene.ink.matches("cyberpunk"))
    }
}
