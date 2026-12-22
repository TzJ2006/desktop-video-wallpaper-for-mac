//
//  LivelyPropertiesPanel.swift
//  Desktop Video
//
//  根据 LivelyPropertiesDocument 自动生成的原生 SwiftUI 参数面板。
//  支持滑块、颜色、开关、下拉菜单与静态标签，并遵循当前玻璃外观主题。
//

import AppKit
import SwiftUI

struct LivelyPropertiesPanel: View {
    var title: String? = nil
    @Binding var document: LivelyPropertiesDocument
    var onChange: (String, LivelyPropertyValue) -> Void
    var onReset: () -> Void
    var localizedLabels = false

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                }
                Spacer(minLength: 8)
                Button(L("Restore Defaults")) {
                    dlog("lively properties panel: restore defaults tapped")
                    document.resetToDefaults()
                    onReset()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }

            if !document.properties.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(document.properties.indices, id: \.self) { index in
                        propertyRow(for: index)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
    }

    @ViewBuilder
    private func propertyRow(for index: Int) -> some View {
        let property = document.properties[index]
        let label = localizedLabels ? L(property.text) : property.text
        switch property.kind {
        case .slider(let minVal, let maxVal, let step):
            let current: Double = {
                if case .number(let v) = property.value { return v }
                return minVal
            }()
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.primaryText)
                    .frame(minWidth: 110, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { current },
                        set: { newValue in
                            let clamped = min(max(newValue, minVal), maxVal)
                            let val = LivelyPropertyValue.number(clamped)
                            document.properties[index].value = val
                            onChange(property.key, val)
                        }
                    ),
                    in: minVal...maxVal,
                    step: step
                )
                .accessibilityLabel(label)
                Text(formatNumber(current, step: step))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .frame(minWidth: 42, alignment: .trailing)
            }

        case .color:
            let currentHex: String = {
                if case .string(let s) = property.value { return s }
                return "#FFFFFF"
            }()
            let currentColor = Color(nsColor: LivelyColorHex.nsColor(from: currentHex) ?? .white)
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.primaryText)
                Spacer(minLength: 8)
                Text(currentHex)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                ColorPicker(
                    label,
                    selection: Binding(
                        get: { currentColor },
                        set: { newColor in
                            let hex = LivelyColorHex.hexString(from: NSColor(newColor))
                            let val = LivelyPropertyValue.string(hex)
                            document.properties[index].value = val
                            onChange(property.key, val)
                        }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
                .accessibilityLabel(label)
            }

        case .checkbox:
            let currentBool: Bool = {
                if case .bool(let b) = property.value { return b }
                return false
            }()
            Toggle(
                label,
                isOn: Binding(
                    get: { currentBool },
                    set: { newValue in
                        let val = LivelyPropertyValue.bool(newValue)
                        document.properties[index].value = val
                        onChange(property.key, val)
                    }
                )
            )
            .font(.system(size: 12))
            .toggleStyle(.switch)
            .controlSize(.small)

        case .dropdown(let items):
            let currentIndex: Int = {
                if case .index(let i) = property.value { return i }
                return 0
            }()
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.primaryText)
                Spacer(minLength: 8)
                Picker(
                    label,
                    selection: Binding(
                        get: { min(max(currentIndex, 0), max(0, items.count - 1)) },
                        set: { newIndex in
                            let val = LivelyPropertyValue.index(newIndex)
                            document.properties[index].value = val
                            onChange(property.key, val)
                        }
                    )
                ) {
                    ForEach(items.indices, id: \.self) { itemIndex in
                        Text(items[itemIndex]).tag(itemIndex)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(minWidth: 120)
                .accessibilityLabel(label)
            }

        case .label:
            let text: String = {
                if case .string(let s) = property.value, !s.isEmpty { return s }
                return label
            }()
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(theme.secondaryText)
                .padding(.top, 2)
        }
    }

    private func formatNumber(_ value: Double, step: Double) -> String {
        if step >= 1 && abs(value.rounded() - value) < 0.0001 {
            return String(Int(value.rounded()))
        }
        return String(format: step < 0.1 ? "%.2f" : "%.1f", value)
    }
}
