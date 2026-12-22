//
//  LivelyProperties.swift
//  Desktop Video
//
//  Lively 壁纸包元数据（LivelyInfo.json）与参数定义（LivelyProperties.json）的模型、
//  有序解析、颜色十六进制转换与安全的 JavaScript 回调脚本生成。
//

import AppKit
import Foundation

/// LivelyInfo.json 元数据（PascalCase 字段兼容 Lively 社区壁纸包规范）。
struct LivelyInfo: Codable, Equatable, Sendable {
    var title: String?
    var author: String?
    var desc: String?
    var license: String?
    var contact: String?
    var fileName: String?
    var thumbnail: String?
    var type: Int?
    var arguments: String?

    enum CodingKeys: String, CodingKey {
        case title = "Title"
        case author = "Author"
        case desc = "Desc"
        case license = "License"
        case contact = "Contact"
        case fileName = "FileName"
        case thumbnail = "Thumbnail"
        case type = "Type"
        case arguments = "Arguments"
    }
}

/// 单个参数的可变值，按控件类型一一对应。
enum LivelyPropertyValue: Equatable, Hashable, Sendable {
    case number(Double)
    case string(String)
    case bool(Bool)
    case index(Int)

    /// 供 JSONSerialization 序列化的基础对象。
    var jsonObject: Any {
        switch self {
        case .number(let v): return v.isFinite ? v : 0
        case .string(let v): return v
        case .bool(let v):   return v
        case .index(let v):  return v
        }
    }
}

/// 支持的 Lively 参数控件类型（首期最小兼容子集）。
enum LivelyPropertyKind: Equatable, Sendable {
    case slider(min: Double, max: Double, step: Double)
    case color
    case checkbox
    case dropdown(items: [String])
    case label
}

/// 单个 Lively 参数定义与当前值。
struct LivelyProperty: Identifiable, Equatable, Sendable {
    let key: String
    let text: String
    let kind: LivelyPropertyKind
    var value: LivelyPropertyValue
    let defaultValue: LivelyPropertyValue

    var id: String { key }
}

/// LivelyProperties.json 文档：保留原始声明顺序，支持默认值重置与安全的 JS 注入。
struct LivelyPropertiesDocument: Equatable, Sendable {
    var properties: [LivelyProperty]

    init(properties: [LivelyProperty] = []) {
        self.properties = properties
    }

    /// 解析 LivelyProperties.json 数据；保留顶层键的声明顺序，遇到不支持的控件类型记录日志并跳过。
    static func parse(data: Data) throws -> LivelyPropertiesDocument {
        let raw = try JSONSerialization.jsonObject(with: data, options: [])
        guard let dict = raw as? [String: Any] else {
            throw NSError(
                domain: "LivelyProperties",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Top-level LivelyProperties.json must be an object"]
            )
        }

        let orderedKeys = extractTopLevelKeys(from: data)
        var seen = Set<String>()
        var keys = orderedKeys.filter { dict[$0] != nil && seen.insert($0).inserted }
        // 若扫描器遗漏了任何键，按字母序补全，保证解析结果确定且完整
        let remaining = dict.keys.filter { !seen.contains($0) }.sorted()
        keys.append(contentsOf: remaining)

        var parsed: [LivelyProperty] = []
        parsed.reserveCapacity(keys.count)

        for key in keys {
            guard let entry = dict[key] as? [String: Any] else {
                dlog("lively properties: skip non-object entry '\(key)'")
                continue
            }
            guard let typeString = (entry["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
                dlog("lively properties: skip entry '\(key)' missing type")
                continue
            }
            let text = (entry["text"] as? String) ?? key

            switch typeString {
            case "slider":
                let minVal = doubleValue(from: entry["min"]) ?? 0
                let rawMax = doubleValue(from: entry["max"]) ?? 100
                let maxVal = rawMax >= minVal ? rawMax : minVal
                let rawStep = doubleValue(from: entry["step"]) ?? 1
                let step = rawStep > 0 ? rawStep : 1
                let rawValue = doubleValue(from: entry["value"]) ?? minVal
                let clamped = min(max(rawValue, minVal), maxVal)
                let propValue = LivelyPropertyValue.number(clamped)
                parsed.append(LivelyProperty(
                    key: key, text: text,
                    kind: .slider(min: minVal, max: maxVal, step: step),
                    value: propValue, defaultValue: propValue
                ))

            case "color":
                let rawHex = (entry["value"] as? String) ?? "#FFFFFF"
                let normalized = LivelyColorHex.normalize(rawHex) ?? "#FFFFFF"
                let propValue = LivelyPropertyValue.string(normalized)
                parsed.append(LivelyProperty(
                    key: key, text: text,
                    kind: .color,
                    value: propValue, defaultValue: propValue
                ))

            case "checkbox":
                let boolVal: Bool
                if let b = entry["value"] as? Bool {
                    boolVal = b
                } else if let n = entry["value"] as? NSNumber {
                    boolVal = n.intValue != 0
                } else {
                    boolVal = false
                }
                let propValue = LivelyPropertyValue.bool(boolVal)
                parsed.append(LivelyProperty(
                    key: key, text: text,
                    kind: .checkbox,
                    value: propValue, defaultValue: propValue
                ))

            case "dropdown":
                let items: [String]
                if let list = entry["items"] as? [String] {
                    items = list
                } else if let anyList = entry["items"] as? [Any] {
                    items = anyList.map { String(describing: $0) }
                } else {
                    items = []
                }
                let rawIndex = intValue(from: entry["value"]) ?? 0
                let upper = max(0, items.count - 1)
                let clamped = min(max(rawIndex, 0), upper)
                let propValue = LivelyPropertyValue.index(clamped)
                parsed.append(LivelyProperty(
                    key: key, text: text,
                    kind: .dropdown(items: items),
                    value: propValue, defaultValue: propValue
                ))

            case "label":
                let labelText = (entry["value"] as? String) ?? text
                let propValue = LivelyPropertyValue.string(labelText)
                parsed.append(LivelyProperty(
                    key: key, text: text,
                    kind: .label,
                    value: propValue, defaultValue: propValue
                ))

            default:
                dlog("lively properties: skip unsupported type '\(typeString)' for key '\(key)'")
            }
        }

        dlog("lively properties: parsed \(parsed.count) supported property(ies)")
        return LivelyPropertiesDocument(properties: parsed)
    }

    func value(forKey key: String) -> LivelyPropertyValue? {
        properties.first(where: { $0.key == key })?.value
    }

    mutating func setValue(_ value: LivelyPropertyValue, forKey key: String) {
        guard let index = properties.firstIndex(where: { $0.key == key }) else { return }
        properties[index].value = value
    }

    mutating func resetToDefaults() {
        for index in properties.indices {
            properties[index].value = properties[index].defaultValue
        }
        dlog("lively properties: reset \(properties.count) property(ies) to defaults")
    }

    /// 安全生成单次 `window.livelyPropertyListener(name, value)` 调用脚本（通过 JSONSerialization 转义）。
    static func jsCall(name: String, value: LivelyPropertyValue) -> String {
        let pair: [Any] = [name, value.jsonObject]
        guard let data = try? JSONSerialization.data(withJSONObject: pair, options: []),
              let jsonArray = String(data: data, encoding: .utf8),
              jsonArray.count >= 2 else {
            errorLog("lively properties: failed to encode JS call for '\(name)'")
            return ""
        }
        let args = jsonArray.dropFirst().dropLast()
        return "(function(){if(typeof window.livelyPropertyListener==='function'){try{window.livelyPropertyListener(\(args));}catch(e){console.error('livelyPropertyListener error',e);}}})();"
    }

    /// 生成应用全部非 `.label` 参数的 JS 脚本。
    func jsApplyAllScript() -> String {
        properties.compactMap { prop in
            if case .label = prop.kind { return nil }
            let script = Self.jsCall(name: prop.key, value: prop.value)
            return script.isEmpty ? nil : script
        }.joined(separator: "\n")
    }

    // MARK: - 内部辅助

    private static func doubleValue(from raw: Any?) -> Double? {
        guard let num = raw as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        let v = num.doubleValue
        return v.isFinite ? v : nil
    }

    private static func intValue(from raw: Any?) -> Int? {
        guard let num = raw as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        return num.intValue
    }

    /// 轻量级 UTF-8 JSON 扫描器：按原始声明顺序提取顶层对象的所有键名（跳过嵌套 `{}` / `[]` 与字符串）。
    private static func extractTopLevelKeys(from data: Data) -> [String] {
        let bytes = Array(data)
        var keys: [String] = []
        var i = 0
        var objectDepth = 0
        var arrayDepth = 0
        var expectingKey = false

        while i < bytes.count {
            let b = bytes[i]
            switch b {
            case 0x7B: // {
                objectDepth += 1
                if objectDepth == 1 && arrayDepth == 0 {
                    expectingKey = true
                }
                i += 1

            case 0x7D: // }
                if objectDepth > 0 { objectDepth -= 1 }
                expectingKey = false
                i += 1

            case 0x5B: // [
                arrayDepth += 1
                i += 1

            case 0x5D: // ]
                if arrayDepth > 0 { arrayDepth -= 1 }
                i += 1

            case 0x2C: // ,
                if objectDepth == 1 && arrayDepth == 0 {
                    expectingKey = true
                }
                i += 1

            case 0x22: // "
                let start = i
                i += 1
                while i < bytes.count {
                    if bytes[i] == 0x5C { // \
                        i += 2
                        continue
                    }
                    if bytes[i] == 0x22 {
                        i += 1
                        break
                    }
                    i += 1
                }
                if objectDepth == 1 && arrayDepth == 0 && expectingKey {
                    let token = Data(bytes[start..<min(i, bytes.count)])
                    if let decoded = try? JSONDecoder().decode(String.self, from: token) {
                        keys.append(decoded)
                    }
                    expectingKey = false
                }

            default:
                i += 1
            }
        }
        return keys
    }
}

/// `#RGB` / `#RRGGBB` 十六进制颜色与 sRGB `NSColor` 的互转工具。
enum LivelyColorHex {
    /// 规范化十六进制颜色为大写 `#RRGGBB`；无法解析时返回 nil。
    static func normalize(_ raw: String) -> String? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.allSatisfy({ $0.isHexDigit }) else { return nil }
        if cleaned.count == 3 {
            let expanded = cleaned.map { "\($0)\($0)" }.joined()
            return "#" + expanded.uppercased()
        }
        guard cleaned.count == 6 else { return nil }
        return "#" + cleaned.uppercased()
    }

    /// 将 `#RRGGBB`（或 `#RGB`）解析为 sRGB `NSColor`。
    static func nsColor(from hex: String) -> NSColor? {
        guard let normalized = normalize(hex) else { return nil }
        let digits = String(normalized.dropFirst())
        guard let value = UInt32(digits, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    /// 将 `NSColor` 转为 sRGB 大写 `#RRGGBB` 字符串。
    static func hexString(from color: NSColor) -> String {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        let r = Int(round(min(max(srgb.redComponent, 0), 1) * 255.0))
        let g = Int(round(min(max(srgb.greenComponent, 0), 1) * 255.0))
        let b = Int(round(min(max(srgb.blueComponent, 0), 1) * 255.0))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
