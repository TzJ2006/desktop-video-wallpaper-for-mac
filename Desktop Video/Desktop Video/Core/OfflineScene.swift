import SwiftUI
import WebKit

/// 探索页与精选分类筛选枚举。
enum DiscoverCategory: String, CaseIterable, Identifiable, Sendable {
    case all
    case nature
    case cozy
    case pixel
    case cosmos
    case scifi
    case abstract
    case minimal
    case video

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:      return L("CategoryAll")
        case .nature:   return L("CategoryNature")
        case .cozy:     return L("CategoryCozy")
        case .pixel:    return L("CategoryPixel")
        case .cosmos:   return L("CategoryCosmos")
        case .scifi:    return L("CategorySciFi")
        case .abstract: return L("CategoryAbstract")
        case .minimal:  return L("CategoryMinimal")
        case .video:    return L("CategoryVideo")
        }
    }

    var systemImage: String {
        switch self {
        case .all:      return "sparkles"
        case .nature:   return "leaf"
        case .cozy:     return "cloud.rain"
        case .pixel:    return "square.grid.3x3"
        case .cosmos:   return "moon.stars"
        case .scifi:    return "cpu"
        case .abstract: return "waveform.path.ecg"
        case .minimal:  return "clock"
        case .video:    return "film"
        }
    }
}

/// 内置完全离线动态壁纸（基于 `dv-wallpaper://` 隔离协议与 `Scenes.bundle`）。
enum OfflineScene: String, CaseIterable, Identifiable, Sendable {
    case aurora
    case fluid
    case rain
    case waves
    case clouds
    case silk
    case stars
    case pixelcity
    case pixelcampfire
    case chronos
    case ink
    case cybergrid

    var id: String { rawValue }
    var url: URL { URL(string: "dv-wallpaper://\(rawValue)/index.html")! }

    var localizationKey: String {
        switch self {
        case .waves:         return "SceneWaves"
        case .silk:          return "SceneSilk"
        case .stars:         return "SceneStars"
        case .aurora:        return "SceneAurora"
        case .rain:          return "SceneRain"
        case .clouds:        return "SceneClouds"
        case .fluid:         return "SceneFluid"
        case .pixelcity:     return "ScenePixelCity"
        case .pixelcampfire: return "ScenePixelCampfire"
        case .chronos:       return "SceneChronos"
        case .ink:           return "SceneInk"
        case .cybergrid:     return "SceneCyberGrid"
        }
    }

    var descriptionKey: String { localizationKey + "Desc" }

    var title: String { L(localizationKey) }
    var subtitle: String { L(descriptionKey) }

    var category: DiscoverCategory {
        switch self {
        case .aurora, .clouds:                return .nature
        case .rain:                           return .cozy
        case .pixelcity, .pixelcampfire:      return .pixel
        case .stars:                          return .cosmos
        case .cybergrid:                      return .scifi
        case .waves, .silk, .fluid, .ink:     return .abstract
        case .chronos:                        return .minimal
        }
    }

    var defaultHue: Double {
        switch self {
        case .aurora:        return 152
        case .fluid:         return 268
        case .rain:          return 216
        case .waves:         return 202
        case .clouds:        return 24
        case .silk:          return 292
        case .stars:         return 228
        case .pixelcity:     return 246
        case .pixelcampfire: return 22
        case .chronos:       return 210
        case .ink:           return 205
        case .cybergrid:     return 312
        }
    }

    var badgeLabel: String {
        switch self {
        case .waves, .fluid: return "WebGL"
        default:             return "Canvas"
        }
    }

    var previewSymbol: String {
        switch self {
        case .aurora:        return "sparkles"
        case .fluid:         return "drop.fill"
        case .rain:          return "cloud.rain.fill"
        case .waves:         return "water.waves"
        case .clouds:        return "cloud.sun.fill"
        case .silk:          return "wand.and.stars"
        case .stars:         return "moon.stars.fill"
        case .pixelcity:     return "building.2.fill"
        case .pixelcampfire: return "flame.fill"
        case .chronos:       return "clock.fill"
        case .ink:           return "paintbrush.pointed.fill"
        case .cybergrid:     return "grid"
        }
    }

    var previewColors: [Color] {
        switch self {
        case .aurora:        return [Color(red: 0.03, green: 0.08, blue: 0.14), Color(red: 0.11, green: 0.62, blue: 0.48), Color(red: 0.25, green: 0.22, blue: 0.56)]
        case .fluid:         return [Color(red: 0.08, green: 0.05, blue: 0.22), Color(red: 0.48, green: 0.21, blue: 0.80), Color(red: 0.16, green: 0.65, blue: 0.86)]
        case .rain:          return [Color(red: 0.06, green: 0.09, blue: 0.16), Color(red: 0.16, green: 0.26, blue: 0.42), Color(red: 0.72, green: 0.46, blue: 0.28)]
        case .waves:         return [Color(red: 0.02, green: 0.08, blue: 0.18), Color(red: 0.05, green: 0.34, blue: 0.58), Color(red: 0.10, green: 0.52, blue: 0.68)]
        case .clouds:        return [Color(red: 0.16, green: 0.20, blue: 0.38), Color(red: 0.84, green: 0.48, blue: 0.42), Color(red: 0.96, green: 0.76, blue: 0.54)]
        case .silk:          return [Color(red: 0.05, green: 0.04, blue: 0.18), Color(red: 0.56, green: 0.16, blue: 0.62), Color(red: 0.92, green: 0.36, blue: 0.48)]
        case .stars:         return [Color(red: 0.02, green: 0.03, blue: 0.10), Color(red: 0.10, green: 0.16, blue: 0.38), Color(red: 0.28, green: 0.18, blue: 0.46)]
        case .pixelcity:     return [Color(red: 0.05, green: 0.06, blue: 0.18), Color(red: 0.22, green: 0.14, blue: 0.42), Color(red: 0.95, green: 0.72, blue: 0.36)]
        case .pixelcampfire: return [Color(red: 0.05, green: 0.09, blue: 0.14), Color(red: 0.26, green: 0.12, blue: 0.10), Color(red: 0.96, green: 0.48, blue: 0.16)]
        case .chronos:       return [Color(red: 0.06, green: 0.10, blue: 0.18), Color(red: 0.14, green: 0.22, blue: 0.36), Color(red: 0.32, green: 0.46, blue: 0.68)]
        case .ink:           return [Color(red: 0.92, green: 0.90, blue: 0.85), Color(red: 0.54, green: 0.56, blue: 0.58), Color(red: 0.18, green: 0.21, blue: 0.25)]
        case .cybergrid:     return [Color(red: 0.08, green: 0.03, blue: 0.18), Color(red: 0.78, green: 0.16, blue: 0.54), Color(red: 0.14, green: 0.84, blue: 0.92)]
        }
    }

    var tags: [String] {
        switch self {
        case .aurora:        return ["aurora", "northern lights", "polar", "极光", "星空", "自然"]
        case .fluid:         return ["fluid", "plasma", "webgl", "shader", "流体", "渐变", "抽象"]
        case .rain:          return ["rain", "window", "cozy", "bokeh", "雨", "雨夜", "治愈", "玻璃"]
        case .waves:         return ["waves", "vanta", "ocean", "3d", "webgl", "波浪", "海面"]
        case .clouds:        return ["clouds", "sunset", "sky", "云海", "日落", "自然"]
        case .silk:          return ["silk", "gradient", "glow", "流光", "渐变", "抽象"]
        case .stars:         return ["stars", "space", "cosmos", "night", "星空", "宇宙"]
        case .pixelcity:     return ["pixel", "city", "night", "像素", "城市", "夜景"]
        case .pixelcampfire: return ["pixel", "campfire", "forest", "cozy", "像素", "篝火", "森林", "治愈"]
        case .chronos:       return ["clock", "time", "minimal", "chronos", "时钟", "极简"]
        case .ink:           return ["ink", "wash", "zen", "paper", "水墨", "禅意", "宣纸"]
        case .cybergrid:     return ["synthwave", "cyber", "neon", "grid", "retro", "赛博", "霓虹", "网格", "科幻"]
        }
    }

    /// 按 URL 反查内置场景。
    static func from(url: URL) -> OfflineScene? {
        guard url.scheme?.lowercased() == WebWallpaperPackage.scheme,
              let host = url.host?.lowercased() else { return nil }
        return OfflineScene(rawValue: host)
    }

    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let haystack = ([title, subtitle, rawValue, badgeLabel, category.rawValue] + tags).joined(separator: " ")
        return haystack.localizedCaseInsensitiveContains(trimmed)
    }

    var package: WebWallpaperPackage? {
        guard let root = Bundle.main.url(forResource: "Scenes", withExtension: "bundle") else {
            errorLog("Missing bundled scenes")
            return nil
        }
        return try? WebWallpaperPackage.load(from: root, id: rawValue)
    }

    func document(screenID: String) -> LivelyPropertiesDocument {
        dlog("Reading \(rawValue) controls for \(screenID)")
        let saved = UserDefaults.standard.dictionary(forKey: "scene.\(rawValue).\(screenID)")
        var document = package?.propertiesDocument ?? LivelyPropertiesDocument()
        for (index, property) in document.properties.enumerated() {
            if let savedValue = saved?[property.key] {
                switch property.kind {
                case .slider(let low, let high, _):
                    if let number = (savedValue as? NSNumber)?.doubleValue {
                        document.properties[index].value = .number(min(high, max(low, number)))
                    }
                case .color:
                    if let hex = savedValue as? String, let norm = LivelyColorHex.normalize(hex) {
                        document.properties[index].value = .string(norm)
                    }
                case .checkbox:
                    if let flag = savedValue as? Bool {
                        document.properties[index].value = .bool(flag)
                    }
                case .dropdown(let items):
                    if let idx = (savedValue as? NSNumber)?.intValue, !items.isEmpty {
                        document.properties[index].value = .index(min(max(idx, 0), items.count - 1))
                    }
                case .label:
                    break
                }
            } else if property.key == "hue", case .slider(let low, let high, _) = property.kind {
                // 未自定义时使用场景推荐的默认色相，同时保留滑块可随时恢复/调整
                let preferred = min(high, max(low, defaultHue))
                document.properties[index].value = .number(preferred)
            }
        }
        return document
    }

    func save(document: LivelyPropertiesDocument, screenID: String) {
        var payload: [String: Any] = [:]
        for property in document.properties {
            if case .label = property.kind { continue }
            payload[property.key] = property.value.jsonObject
        }
        UserDefaults.standard.set(payload, forKey: "scene.\(rawValue).\(screenID)")
        dlog("Saved \(payload.count) control(s) for scene \(rawValue) on screen \(screenID)")
    }

    @MainActor
    static func update(_ view: WKWebView, values: [String: Int], paused: Bool) {
        dlog("Updating offline scene, paused=\(paused)")
        view.callAsyncJavaScript("""
            window.sceneValues = values;
            window.scenePaused = paused;
            for (const [name, value] of Object.entries(values)) window.livelyPropertyListener?.(name, value);
            window.setScenePaused?.(paused);
            """, arguments: ["values": values, "paused": paused], in: nil, in: .page, completionHandler: nil)
    }
}

extension LivelyPropertiesDocument {
    var sceneValues: [String: Int] {
        properties.reduce(into: [:]) { values, property in
            if case .number(let number) = property.value { values[property.key] = Int(number) }
        }
    }
}
