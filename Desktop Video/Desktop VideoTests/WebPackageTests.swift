import AppKit
import Foundation
import WebKit
import XCTest
@testable import Desktop_Video

@MainActor
final class WebPackageTests: XCTestCase {

    // MARK: - 1. 路径安全与 MIME 类型

    func testPathSafetyAndMimeTypes() throws {
        let root = try makeTemporaryDirectory()
        let pkgDir = root.appendingPathComponent("Aurora Test!", isDirectory: true)
        let shadersDir = pkgDir.appendingPathComponent("shaders", isDirectory: true)
        try FileManager.default.createDirectory(at: shadersDir, withIntermediateDirectories: true)

        try "<html></html>".write(to: pkgDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "export const ok = true;".write(to: pkgDir.appendingPathComponent("main.mjs"), atomically: true, encoding: .utf8)
        try "void main() {}".write(to: shadersDir.appendingPathComponent("aurora.frag"), atomically: true, encoding: .utf8)

        // 在包外创建敏感文件，并建立指向包外的符号链接
        let secret = root.appendingPathComponent("secret.txt")
        try "top-secret".write(to: secret, atomically: true, encoding: .utf8)
        let symlink = pkgDir.appendingPathComponent("escape.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: secret)

        // 同时创建一个前缀相同的兄弟目录（防止 hasPrefix 未带 '/' 的漏洞）
        let siblingDir = root.appendingPathComponent("Aurora Test!-sibling", isDirectory: true)
        try FileManager.default.createDirectory(at: siblingDir, withIntermediateDirectories: true)
        try "sibling".write(to: siblingDir.appendingPathComponent("evil.txt"), atomically: true, encoding: .utf8)

        let pkg = try WebWallpaperPackage.load(from: pkgDir)
        XCTAssertEqual(pkg.id, "aurora-test")
        XCTAssertEqual(pkg.entryURL.absoluteString, "dv-wallpaper://aurora-test/index.html")

        // 合法资源解析
        XCTAssertNotNil(pkg.resolveSafeFileURL(for: URL(string: "dv-wallpaper://aurora-test/index.html")!))
        XCTAssertNotNil(pkg.resolveSafeFileURL(for: URL(string: "dv-wallpaper://aurora-test/main.mjs")!))
        XCTAssertNotNil(pkg.resolveSafeFileURL(for: URL(string: "dv-wallpaper://aurora-test/shaders/aurora.frag")!))
        XCTAssertNotNil(pkg.resolveSafeFileURL(for: URL(string: "dv-wallpaper://aurora-test/")!))

        // MIME 类型
        XCTAssertEqual(
            WebPackageSchemeHandler.mimeType(for: pkgDir.appendingPathComponent("main.mjs")),
            "application/javascript; charset=utf-8"
        )
        XCTAssertEqual(
            WebPackageSchemeHandler.mimeType(for: shadersDir.appendingPathComponent("aurora.frag")),
            "text/plain; charset=utf-8"
        )

        // 拒绝路径穿越、编码穿越、符号链接逃逸、跨包 host、错误 scheme
        let blockedURLs = [
            "dv-wallpaper://aurora-test/../secret.txt",
            "dv-wallpaper://aurora-test/%2e%2e/secret.txt",
            "dv-wallpaper://aurora-test/%2E%2E/secret.txt",
            "dv-wallpaper://aurora-test/escape.txt",
            "dv-wallpaper://other-pkg/index.html",
            "https://aurora-test/index.html",
            "file://" + secret.path,
            "dv-wallpaper://aurora-test/../Aurora%20Test!-sibling/evil.txt",
        ]
        for raw in blockedURLs {
            if let url = URL(string: raw) {
                XCTAssertNil(pkg.resolveSafeFileURL(for: url), "Should block unsafe URL: \(raw)")
            }
        }
    }

    // MARK: - 2. Lively 参数解析、顺序保留、JS 转义与重置

    func testLivelyPropertiesParsingOrderEscapingAndReset() throws {
        let infoJSON = """
        {
          "Title": "Aurora Borealis",
          "Author": "Desktop Video",
          "Desc": "Offline shader test",
          "License": "MIT",
          "FileName": "index.html",
          "Type": 1
        }
        """
        let info = try JSONDecoder().decode(LivelyInfo.self, from: Data(infoJSON.utf8))
        XCTAssertEqual(info.title, "Aurora Borealis")
        XCTAssertEqual(info.author, "Desktop Video")
        XCTAssertEqual(info.license, "MIT")
        XCTAssertEqual(info.fileName, "index.html")
        XCTAssertEqual(info.type, 1)

        // 故意使用非字母顺序的键，并混入不支持的类型
        let propsJSON = """
        {
          "z_note": { "type": "label", "text": "Header Note", "value": "Controls" },
          "speed": { "type": "slider", "text": "Speed", "min": 0, "max": 100, "step": 5, "value": 120 },
          "accent": { "type": "color", "text": "Color", "value": "#0f8" },
          "unsupported": { "type": "folderDropdown", "text": "Ignored", "value": "" },
          "glow": { "type": "checkbox", "text": "Glow", "value": true },
          "mode": { "type": "dropdown", "text": "Mode", "items": ["Calm", "Storm", "Pulse"], "value": 1 }
        }
        """
        var doc = try LivelyPropertiesDocument.parse(data: Data(propsJSON.utf8))
        XCTAssertEqual(doc.properties.map(\.key), ["z_note", "speed", "accent", "glow", "mode"])
        XCTAssertEqual(doc.value(forKey: "speed"), .number(100)) // clamped to max
        XCTAssertEqual(doc.value(forKey: "accent"), .string("#00FF88")) // normalized
        XCTAssertEqual(doc.value(forKey: "glow"), .bool(true))
        XCTAssertEqual(doc.value(forKey: "mode"), .index(1))

        // JS 转义安全性（引号、反斜杠、换行）
        let trickyKey = "k\"'\\\n"
        let trickyVal = LivelyPropertyValue.string("a'b\"c\\d\ne")
        let js = LivelyPropertiesDocument.jsCall(name: trickyKey, value: trickyVal)
        XCTAssertTrue(js.contains("window.livelyPropertyListener("))
        XCTAssertFalse(js.contains("\n")) // 换行必须被 JSON 转义为 \n

        // 重置恢复默认值
        doc.setValue(.number(25), forKey: "speed")
        doc.setValue(.bool(false), forKey: "glow")
        doc.setValue(.string("#112233"), forKey: "accent")
        doc.setValue(.index(2), forKey: "mode")
        doc.resetToDefaults()
        XCTAssertEqual(doc.value(forKey: "speed"), .number(100))
        XCTAssertEqual(doc.value(forKey: "glow"), .bool(true))
        XCTAssertEqual(doc.value(forKey: "accent"), .string("#00FF88"))
        XCTAssertEqual(doc.value(forKey: "mode"), .index(1))
    }

    // MARK: - 3. 十六进制颜色转换

    func testHexColorRoundTrip() {
        XCTAssertEqual(LivelyColorHex.normalize("#abc"), "#AABBCC")
        XCTAssertEqual(LivelyColorHex.normalize("34d399"), "#34D399")
        XCTAssertNil(LivelyColorHex.normalize("not-a-color"))
        XCTAssertNil(LivelyColorHex.normalize("#12345"))

        let color = LivelyColorHex.nsColor(from: "#68EAC4")
        XCTAssertNotNil(color)
        XCTAssertEqual(LivelyColorHex.hexString(from: color!), "#68EAC4")
    }

    // MARK: - 4. 离线多文件 WebGL + ES Module + fetch shader

    func testOfflineWebGLWithESModuleAndShaderFetch() async throws {
        let pkgDir = try writeAuroraTestPackage()
        let pkg = try WebWallpaperPackage.load(from: pkgDir, id: "aurora-webgl-test")
        let harness = WebRendererTestHarness(url: pkg.entryURL, package: pkg)
        defer { harness.tearDown() }

        let loaded = await harness.loadAndWait()
        XCTAssertTrue(loaded, "Offline WebGL package should finish loading")

        let ready = await harness.waitUntilJS("window.__auroraReady === true && window.__frameCount >= 2", timeout: 8)
        XCTAssertTrue(ready, "ES module, fetch('./shaders/aurora.frag'), and WebGL render loop must succeed")

        let info = await harness.evalJSON("""
            ({
              moduleRan: !!window.__moduleRan,
              shaderLen: (window.__shaderSource || '').length,
              webglOK: !!window.__webglOK,
              frames: window.__frameCount || 0,
              error: window.__error || ''
            })
        """)
        XCTAssertEqual(info?["moduleRan"] as? Bool, true)
        XCTAssertGreaterThan(info?["shaderLen"] as? Int ?? 0, 20)
        XCTAssertEqual(info?["webglOK"] as? Bool, true, "WebGL error: \(info?["error"] ?? "")")
        XCTAssertGreaterThanOrEqual(info?["frames"] as? Int ?? 0, 2)

        let image = await harness.takeSnapshot()
        XCTAssertNotNil(image, "Snapshot of offline WebGL renderer should be non-nil")
    }

    // MARK: - 5. 离线网络与导航隔离

    func testOfflineNetworkAndNavigationIsolation() async throws {
        let dir = try makeTemporaryDirectory()
        let pkgDir = dir.appendingPathComponent("isolation-test", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        let js = """
          window.__fetchStatus = 'pending';
          fetch('https://example.com/probe')
            .then(() => { window.__fetchStatus = 'unexpected-success'; })
            .catch(err => { window.__fetchStatus = 'blocked:' + String(err); });
          setTimeout(() => { window.location.href = 'https://example.com/'; }, 150);
        """
        try js.write(to: pkgDir.appendingPathComponent("isolation.js"), atomically: true, encoding: .utf8)
        let html = """
        <!doctype html><html><head><meta charset="utf-8"></head><body>
        <script src="./isolation.js"></script>
        </body></html>
        """
        try html.write(to: pkgDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)

        let pkg = try WebWallpaperPackage.load(from: pkgDir, id: "isolation-test")
        let harness = WebRendererTestHarness(url: pkg.entryURL, package: pkg)
        defer { harness.tearDown() }

        let loaded = await harness.loadAndWait()
        XCTAssertTrue(loaded)

        let settled = await harness.waitUntilJS("window.__fetchStatus !== 'pending'", timeout: 5)
        XCTAssertTrue(settled, "External fetch should fail immediately under CSP + content rule list")

        try await Task.sleep(nanoseconds: 500_000_000)

        let fetchStatus = await harness.evalString("window.__fetchStatus") ?? ""
        XCTAssertTrue(fetchStatus.hasPrefix("blocked:"), "Expected external fetch blocked, got: \(fetchStatus)")
        XCTAssertEqual(harness.renderer.webView.url?.scheme?.lowercased(), WebWallpaperPackage.scheme)
        XCTAssertEqual(harness.renderer.webView.url?.host?.lowercased(), "isolation-test")
    }

    // MARK: - 6. Lively 参数实时桥接

    func testLivelyPropertiesLiveBridge() async throws {
        let pkgDir = try writeAuroraTestPackage()
        let pkg = try WebWallpaperPackage.load(from: pkgDir, id: "lively-bridge-test")
        let harness = WebRendererTestHarness(url: pkg.entryURL, package: pkg)
        defer { harness.tearDown() }

        let loaded = await harness.loadAndWait()
        XCTAssertTrue(loaded)

        let ready = await harness.waitUntilJS("window.__received && Object.keys(window.__received).length >= 4", timeout: 5)
        XCTAssertTrue(ready, "Initial Lively properties should be delivered on didFinishNavigation")

        harness.renderer.applyLivelyProperty(name: "speed", value: .number(77))
        harness.renderer.applyLivelyProperty(name: "color", value: .string("#FF3366"))
        harness.renderer.applyLivelyProperty(name: "glow", value: .bool(false))
        harness.renderer.applyLivelyProperty(name: "mode", value: .index(2))

        try await Task.sleep(nanoseconds: 150_000_000)

        let received = await harness.evalJSON("window.__received")
        XCTAssertEqual(received?["speed"] as? Double, 77)
        XCTAssertEqual(received?["color"] as? String, "#FF3366")
        XCTAssertEqual(received?["glow"] as? Bool, false)
        XCTAssertEqual(received?["mode"] as? Int, 2)
    }

    // MARK: - 7. 冻结暂停停止 rAF 并可恢复

    func testWebGLFreezeStopsRAFAndResumes() async throws {
        let pkgDir = try writeAuroraTestPackage()
        let pkg = try WebWallpaperPackage.load(from: pkgDir, id: "freeze-test")
        let harness = WebRendererTestHarness(url: pkg.entryURL, package: pkg)
        harness.renderer.freezeDelay = 0.2
        defer { harness.tearDown() }

        let loaded = await harness.loadAndWait()
        XCTAssertTrue(loaded)
        let started = await harness.waitUntilJS("window.__frameCount >= 3", timeout: 8)
        XCTAssertTrue(started, "Animation should run while visible")

        // 暂停并等待冻结
        harness.renderer.setMediaSuspended(true)
        let frozen = await harness.waitUntilCondition(timeout: 5) { harness.renderer.isFrozen }
        XCTAssertTrue(frozen, "Renderer should become frozen after freezeDelay")

        let countBefore = await harness.evalInt("window.__frameCount || 0")
        try await Task.sleep(nanoseconds: 700_000_000)
        let countAfter = await harness.evalInt("window.__frameCount || 0")
        let deltaWhileFrozen = countAfter - countBefore
        print("[P0-BENCH] WebGL frozen rAF delta (0.7s): \(deltaWhileFrozen)")
        XCTAssertEqual(deltaWhileFrozen, 0, "Hidden frozen WKWebView should stop requestAnimationFrame completely")

        // 恢复播放
        harness.renderer.setMediaSuspended(false)
        XCTAssertFalse(harness.renderer.isFrozen)
        let resumed = await harness.waitUntilJS("window.__frameCount >= \(countAfter + 2)", timeout: 5)
        XCTAssertTrue(resumed, "Animation should resume after unfreezing")
    }

    // MARK: - 8. 内置 OfflineScene 验证 + P0 性能基准

    func testBundledOfflineScenesAndP0Benchmarks() async throws {
        // 8a. 验证仓库内置的三套场景（真实 Three.js + Vanta.js WAVES、Silk、Stars）
        for scene in OfflineScene.allCases {
            let harness = WebRendererTestHarness(url: scene.url, package: nil)
            defer { harness.tearDown() }

            let loaded = await harness.loadAndWait()
            XCTAssertTrue(loaded, "Bundled scene \(scene.rawValue) should load offline")

            let rendered = await harness.waitUntilJS("(window.sceneFrames || 0) >= 3", timeout: 8)
            XCTAssertTrue(rendered, "Bundled scene \(scene.rawValue) should render frames offline")

            let f0 = await harness.evalInt("window.sceneFrames || 0")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let f1 = await harness.evalInt("window.sceneFrames || 0")
            print("[P0-BENCH] Bundled OfflineScene.\(scene.rawValue) fps=\(f1 - f0) (target=30, density=100%)")

            // 验证暂停
            harness.renderer.setMediaSuspended(true)
            try await Task.sleep(nanoseconds: 150_000_000)
            let p0 = await harness.evalInt("window.sceneFrames || 0")
            try await Task.sleep(nanoseconds: 500_000_000)
            let p1 = await harness.evalInt("window.sceneFrames || 0")
            XCTAssertEqual(p1 - p0, 0, "Bundled scene \(scene.rawValue) should stop rendering when paused")
        }

        // 8b. Fluid 风格 WebGL Shader 基准（30fps vs 60fps，dprScale 1.0 vs 2.0）
        let fluidDir = try writeFluidBenchmarkPackage()
        let fluidPkg = try WebWallpaperPackage.load(from: fluidDir, id: "fluid-bench")
        let fluidHarness = WebRendererTestHarness(url: fluidPkg.entryURL, package: fluidPkg)
        defer { fluidHarness.tearDown() }
        let fluidLoaded = await fluidHarness.loadAndWait()
        XCTAssertTrue(fluidLoaded)
        let fluidReady = await fluidHarness.waitUntilJS("window.__benchReady === true", timeout: 8)
        XCTAssertTrue(fluidReady)

        for (fps, dprScale) in [(30, 1.0), (60, 1.0), (30, 2.0), (60, 2.0)] {
            await fluidHarness.evalVoid("window.__setConfig(\(fps), \(dprScale));")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let stats = await fluidHarness.evalJSON("window.__takeStats()")
            let actualFPS = stats?["fps"] as? Double ?? 0
            let avgMS = stats?["avgMS"] as? Double ?? 0
            let w = stats?["width"] as? Int ?? 0
            let h = stats?["height"] as? Int ?? 0
            print(String(format: "[P0-BENCH] FluidWebGL targetFPS=%d dprScale=%.1f res=%dx%d actualFPS=%.1f avgDrawMS=%.2f", fps, dprScale, w, h, actualFPS, avgMS))
        }

        // 8c. tsParticles 风格 2D Canvas 粒子基准（30fps vs 60fps，dprScale 1.0 vs 2.0）
        let particleDir = try writeParticleBenchmarkPackage()
        let particlePkg = try WebWallpaperPackage.load(from: particleDir, id: "particle-bench")
        let particleHarness = WebRendererTestHarness(url: particlePkg.entryURL, package: particlePkg)
        defer { particleHarness.tearDown() }
        let particleLoaded = await particleHarness.loadAndWait()
        XCTAssertTrue(particleLoaded)
        let particleReady = await particleHarness.waitUntilJS("window.__benchReady === true", timeout: 8)
        XCTAssertTrue(particleReady)

        for (fps, dprScale) in [(30, 1.0), (60, 1.0), (30, 2.0)] {
            await particleHarness.evalVoid("window.__setConfig(\(fps), \(dprScale));")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let stats = await particleHarness.evalJSON("window.__takeStats()")
            let actualFPS = stats?["fps"] as? Double ?? 0
            let avgMS = stats?["avgMS"] as? Double ?? 0
            let w = stats?["width"] as? Int ?? 0
            let h = stats?["height"] as? Int ?? 0
            print(String(format: "[P0-BENCH] ParticleCanvas targetFPS=%d dprScale=%.1f res=%dx%d actualFPS=%.1f avgDrawMS=%.2f", fps, dprScale, w, h, actualFPS, avgMS))
        }
    }

    // MARK: - 测试包生成器

    private func writeAuroraTestPackage() throws -> URL {
        let dir = try makeTemporaryDirectory().appendingPathComponent("aurora-pkg", isDirectory: true)
        let shaders = dir.appendingPathComponent("shaders", isDirectory: true)
        try FileManager.default.createDirectory(at: shaders, withIntermediateDirectories: true)

        try """
        { "Title": "Aurora Test", "Author": "DV", "License": "MIT", "FileName": "index.html", "Type": 1 }
        """.write(to: dir.appendingPathComponent("LivelyInfo.json"), atomically: true, encoding: .utf8)

        try """
        {
          "speed": { "type": "slider", "text": "Speed", "min": 0, "max": 100, "step": 1, "value": 35 },
          "color": { "type": "color", "text": "Color", "value": "#68EAC4" },
          "glow": { "type": "checkbox", "text": "Glow", "value": true },
          "mode": { "type": "dropdown", "text": "Mode", "items": ["Calm", "Active", "Pulse"], "value": 0 }
        }
        """.write(to: dir.appendingPathComponent("LivelyProperties.json"), atomically: true, encoding: .utf8)

        try """
        precision mediump float;
        uniform vec2 u_res;
        uniform float u_time;
        void main() {
          vec2 uv = gl_FragCoord.xy / max(u_res, vec2(1.0));
          float wave = 0.5 + 0.5 * sin(uv.x * 6.2831 + u_time);
          vec3 col = mix(vec3(0.03, 0.08, 0.18), vec3(0.25, 0.90, 0.72), wave * (1.0 - uv.y * 0.5));
          gl_FragColor = vec4(col, 1.0);
        }
        """.write(to: shaders.appendingPathComponent("aurora.frag"), atomically: true, encoding: .utf8)

        try """
        window.__moduleRan = true;
        window.__frameCount = 0;
        window.__received = {};
        window.livelyPropertyListener = (name, value) => {
          window.__received[name] = value;
        };

        try {
          const fragSrc = await (await fetch('./shaders/aurora.frag')).text();
          window.__shaderSource = fragSrc;

          const canvas = document.getElementById('c');
          canvas.width = window.innerWidth || 1280;
          canvas.height = window.innerHeight || 720;
          const gl = canvas.getContext('webgl');
          if (!gl) throw new Error('WebGL unavailable');

          const vs = gl.createShader(gl.VERTEX_SHADER);
          gl.shaderSource(vs, 'attribute vec2 p; void main(){ gl_Position = vec4(p, 0.0, 1.0); }');
          gl.compileShader(vs);

          const fs = gl.createShader(gl.FRAGMENT_SHADER);
          gl.shaderSource(fs, fragSrc);
          gl.compileShader(fs);
          if (!gl.getShaderParameter(fs, gl.COMPILE_STATUS)) {
            throw new Error(gl.getShaderInfoLog(fs) || 'fragment compile failed');
          }

          const prog = gl.createProgram();
          gl.attachShader(prog, vs);
          gl.attachShader(prog, fs);
          gl.linkProgram(prog);
          gl.useProgram(prog);

          const buf = gl.createBuffer();
          gl.bindBuffer(gl.ARRAY_BUFFER, buf);
          gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, 1,1]), gl.STATIC_DRAW);
          const loc = gl.getAttribLocation(prog, 'p');
          gl.enableVertexAttribArray(loc);
          gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

          const uRes = gl.getUniformLocation(prog, 'u_res');
          const uTime = gl.getUniformLocation(prog, 'u_time');
          window.__webglOK = true;

          const draw = (t) => {
            gl.viewport(0, 0, canvas.width, canvas.height);
            gl.uniform2f(uRes, canvas.width, canvas.height);
            gl.uniform1f(uTime, t * 0.001);
            gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
            window.__frameCount++;
            window.__auroraReady = true;
            requestAnimationFrame(draw);
          };
          requestAnimationFrame(draw);
        } catch (err) {
          window.__error = String(err);
        }
        """.write(to: dir.appendingPathComponent("main.mjs"), atomically: true, encoding: .utf8)

        try """
        <!doctype html>
        <html><head><meta charset="utf-8"><style>html,body,canvas{margin:0;width:100%;height:100%;overflow:hidden;background:#05091d;}</style></head>
        <body><canvas id="c"></canvas><script type="module" src="./main.mjs"></script></body></html>
        """.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)

        return dir
    }

    private func writeFluidBenchmarkPackage() throws -> URL {
        let dir = try makeTemporaryDirectory().appendingPathComponent("fluid-bench", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let js = """
        const canvas = document.getElementById('c');
        const gl = canvas.getContext('webgl');
        const vs = gl.createShader(gl.VERTEX_SHADER);
        gl.shaderSource(vs, 'attribute vec2 p; void main(){ gl_Position = vec4(p, 0.0, 1.0); }');
        gl.compileShader(vs);
        const fs = gl.createShader(gl.FRAGMENT_SHADER);
        gl.shaderSource(fs, `
          precision mediump float;
          uniform vec2 u_res;
          uniform float u_time;
          void main(){
            vec2 uv = (gl_FragCoord.xy * 2.0 - u_res) / min(u_res.x, u_res.y);
            vec2 q = uv;
            for (int i = 0; i < 6; i++) {
              float fi = float(i) + 1.0;
              q += 0.35 / fi * vec2(sin(fi * q.y + u_time), cos(fi * q.x - u_time * 0.8));
            }
            vec3 col = 0.5 + 0.5 * cos(vec3(0.2, 1.1, 2.3) + q.xyx * 1.7 + u_time * 0.4);
            gl_FragColor = vec4(col, 1.0);
          }
        `);
        gl.compileShader(fs);
        const prog = gl.createProgram();
        gl.attachShader(prog, vs); gl.attachShader(prog, fs); gl.linkProgram(prog); gl.useProgram(prog);
        const buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf);
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 1,-1, -1,1, 1,1]), gl.STATIC_DRAW);
        const loc = gl.getAttribLocation(prog, 'p'); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
        const uRes = gl.getUniformLocation(prog, 'u_res');
        const uTime = gl.getUniformLocation(prog, 'u_time');

        let targetFPS = 30, dprScale = 1.0, next = 0, frames = 0, totalMS = 0, windowStart = performance.now();
        window.__setConfig = (fps, scale) => {
          targetFPS = fps; dprScale = scale;
          canvas.width = Math.round((window.innerWidth || 1280) * scale);
          canvas.height = Math.round((window.innerHeight || 720) * scale);
          frames = 0; totalMS = 0; next = 0; windowStart = performance.now();
        };
        window.__takeStats = () => {
          const dt = Math.max(1, performance.now() - windowStart) / 1000;
          return { fps: frames / dt, avgMS: frames ? totalMS / frames : 0, width: canvas.width, height: canvas.height };
        };
        window.__setConfig(30, 1.0);
        window.__benchReady = true;
        function tick(now) {
          if (now >= next - 0.5) {
            const period = 1000 / targetFPS;
            next = now - next >= period ? now + period : next + period;
            const t0 = performance.now();
            gl.viewport(0, 0, canvas.width, canvas.height);
            gl.uniform2f(uRes, canvas.width, canvas.height);
            gl.uniform1f(uTime, now * 0.001);
            gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
            gl.finish();
            totalMS += performance.now() - t0;
            frames++;
          }
          requestAnimationFrame(tick);
        }
        requestAnimationFrame(tick);
        """
        try js.write(to: dir.appendingPathComponent("fluid.js"), atomically: true, encoding: .utf8)
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>html,body,canvas{margin:0;width:100%;height:100%;overflow:hidden;background:#000;}</style></head>
        <body><canvas id="c"></canvas><script src="./fluid.js"></script></body></html>
        """
        try html.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        return dir
    }

    private func writeParticleBenchmarkPackage() throws -> URL {
        let dir = try makeTemporaryDirectory().appendingPathComponent("particle-bench", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let js = """
        const canvas = document.getElementById('c');
        const ctx = canvas.getContext('2d');
        const particles = Array.from({length: 120}, () => ({
          x: Math.random(), y: Math.random(),
          vx: (Math.random() - 0.5) * 0.003, vy: (Math.random() - 0.5) * 0.003
        }));
        let targetFPS = 30, next = 0, frames = 0, totalMS = 0, windowStart = performance.now();
        window.__setConfig = (fps, scale) => {
          targetFPS = fps;
          canvas.width = Math.round((window.innerWidth || 1280) * scale);
          canvas.height = Math.round((window.innerHeight || 720) * scale);
          frames = 0; totalMS = 0; next = 0; windowStart = performance.now();
        };
        window.__takeStats = () => {
          const dt = Math.max(1, performance.now() - windowStart) / 1000;
          return { fps: frames / dt, avgMS: frames ? totalMS / frames : 0, width: canvas.width, height: canvas.height };
        };
        window.__setConfig(30, 1.0);
        window.__benchReady = true;
        function tick(now) {
          if (now >= next - 0.5) {
            const period = 1000 / targetFPS;
            next = now - next >= period ? now + period : next + period;
            const t0 = performance.now();
            const w = canvas.width, h = canvas.height;
            ctx.fillStyle = '#070b1a';
            ctx.fillRect(0, 0, w, h);
            ctx.strokeStyle = 'rgba(104, 234, 196, 0.25)';
            ctx.fillStyle = '#68EAC4';
            for (const p of particles) {
              p.x = (p.x + p.vx + 1) % 1;
              p.y = (p.y + p.vy + 1) % 1;
            }
            for (let i = 0; i < particles.length; i++) {
              const a = particles[i];
              const ax = a.x * w, ay = a.y * h;
              ctx.beginPath(); ctx.arc(ax, ay, 2, 0, Math.PI * 2); ctx.fill();
              for (let j = i + 1; j < particles.length; j++) {
                const b = particles[j];
                const dx = (a.x - b.x) * w, dy = (a.y - b.y) * h;
                if (dx * dx + dy * dy < 14000) {
                  ctx.beginPath(); ctx.moveTo(ax, ay); ctx.lineTo(b.x * w, b.y * h); ctx.stroke();
                }
              }
            }
            totalMS += performance.now() - t0;
            frames++;
          }
          requestAnimationFrame(tick);
        }
        requestAnimationFrame(tick);
        """
        try js.write(to: dir.appendingPathComponent("particle.js"), atomically: true, encoding: .utf8)
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>html,body,canvas{margin:0;width:100%;height:100%;overflow:hidden;background:#070b1a;}</style></head>
        <body><canvas id="c"></canvas><script src="./particle.js"></script></body></html>
        """
        try html.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        return dir
    }
}

// MARK: - 独立 WKWebView / WebRenderer 测试宿主

@MainActor
private final class WebRendererTestHarness: NSObject, WKNavigationDelegate {
    let window: NSWindow
    let renderer: WebRenderer
    private var loadContinuation: CheckedContinuation<Bool, Never>?

    init(url: URL, package: WebWallpaperPackage?) {
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 720)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        renderer = WebRenderer(
            url: url,
            scale: .fitToScreen,
            volume: 0,
            frame: frame,
            screenID: "test-screen-\(UUID().uuidString)",
            package: package
        )
        super.init()
        renderer.webView.navigationDelegate = self
        window.contentView?.addSubview(renderer.view)
        window.orderFront(nil)
    }

    func loadAndWait() async -> Bool {
        await withCheckedContinuation { continuation in
            self.loadContinuation = continuation
            self.renderer.load()
        }
    }

    func tearDown() {
        renderer.invalidate()
        window.close()
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
    }

    // MARK: WKNavigationDelegate 转发

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        WebNavigationHandler.shared.webView(webView, decidePolicyFor: navigationAction, decisionHandler: decisionHandler)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        _ = renderer.didCommitNavigation()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        renderer.didFinishNavigation()
        renderer.refreshFreezeAfterLoad()
        loadContinuation?.resume(returning: true)
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
    }

    // MARK: JS 断言辅助

    func waitUntilJS(_ expr: String, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let ok = await evalBool(expr), ok { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    func waitUntilCondition(timeout: TimeInterval, _ predicate: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    func evalVoid(_ script: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            renderer.webView.evaluateJavaScript(script) { _, _ in
                continuation.resume()
            }
        }
    }

    func evalBool(_ expr: String) async -> Bool? {
        await withCheckedContinuation { continuation in
            renderer.webView.evaluateJavaScript("Boolean(\(expr))") { result, _ in
                continuation.resume(returning: result as? Bool)
            }
        }
    }

    func evalInt(_ expr: String) async -> Int {
        await withCheckedContinuation { continuation in
            renderer.webView.evaluateJavaScript(expr) { result, _ in
                continuation.resume(returning: (result as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    func evalString(_ expr: String) async -> String? {
        await withCheckedContinuation { continuation in
            renderer.webView.evaluateJavaScript(expr) { result, _ in
                continuation.resume(returning: result as? String)
            }
        }
    }

    func evalJSON(_ expr: String) async -> [String: Any]? {
        await withCheckedContinuation { continuation in
            renderer.webView.evaluateJavaScript(expr) { result, _ in
                continuation.resume(returning: result as? [String: Any])
            }
        }
    }

    func takeSnapshot() async -> NSImage? {
        await withCheckedContinuation { continuation in
            renderer.snapshot { image in
                continuation.resume(returning: image)
            }
        }
    }
}
