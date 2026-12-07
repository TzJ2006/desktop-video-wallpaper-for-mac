import SwiftUI
import AppKit

/// 「墙纸」页上的自动连播折叠栏：所选显示器播放它自己的队列，连播设置按显示器保存
/// （跟随其它显示器时整张卡片隐藏，由根显示器驱动）。
/// 头部：状态摘要（已关闭 / 项数 + 随机）+ 开关；打开开关时自动展开，让队列可见。
/// 展开：连播打开时先是顺序（队列顺序 / 随机）、循环、图片切换间隔，然后是播放队列（`PlayQueueList`）。
/// 整张卡片（收起或展开）都接收从画廊拖来的壁纸：放下即加入该屏队列的末尾（放在某一行上则插到那一行之前）。
struct SlideshowSettingsView: View {
    /// 所选显示器
    let screen: NSScreen
    /// 每屏设置（revision 变化时重新读取）
    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    /// 队列项数（与墙纸页控件、迷你浮窗共用）
    @ObservedObject private var status = SlideshowStatus.shared
    @Environment(\.theme) private var theme

    @State private var isExpanded = false
    /// 有拖动中的壁纸悬停在卡片上（高亮描边）
    @State private var isDropTargeted = false

    private let intervalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.minimum = 2
        f.maximum = 86_400
        f.allowsFloats = false
        return f
    }()

    var body: some View {
        CollapsibleCard(
            title: L("Slideshow"),
            systemImage: "play.rectangle.on.rectangle",
            summary: summary,
            help: L("SlideshowHelp"),
            expansion: $isExpanded,
            trailing: {
                Toggle(L("Slideshow"), isOn: enabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel(L("Slideshow"))
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                // 顺序、循环与图片间隔只在连播打开时出现，不出现一排半亮半灰的禁用控件
                if settings.slideshowEnabled {
                    settingsRow
                    Divider()
                }
                PlayQueueList(screen: screen)
            }
        }
        // 从画廊拖来的壁纸：加入队尾（已在队列中的移到队尾）
        .dropDestination(for: String.self) { items, _ in
            let queue = QueueStore.shared
            return queue.place(items, at: queue.queue(forScreenID: screenID).count, inScreenID: screenID)
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(theme.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    private var screenID: String { screen.dv_displayUUID }

    /// 该屏生效的设置
    private var settings: EffectiveScreenSettings { screenSettings.effectiveSettings(forScreenID: screenID) }

    private var queueCount: Int { status.queueCount(forScreenID: screenID) }

    /// 开关：打开时展开卡片，让队列可见
    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.slideshowEnabled },
            set: { enabled in
                screenSettings.setSlideshowEnabled(enabled, forScreenID: screenID)
                if enabled && !isExpanded {
                    withAnimation(.easeInOut(duration: 0.18)) { isExpanded = true }
                }
            })
    }

    /// 读生效值、写该屏自己的值
    private func binding<Value>(
        _ keyPath: KeyPath<EffectiveScreenSettings, Value>,
        _ setter: @escaping (ScreenSettingsStore) -> (Value, String) -> Void
    ) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { setter(screenSettings)($0, screenID) })
    }

    /// 收起时的摘要：关闭 →「已关闭」（队列非空时加项数，拖入收起的卡片也能看到变化）；
    /// 打开 → 队列项数（不足两项时提示），随机时再加「随机播放」。
    private var summary: String {
        guard settings.slideshowEnabled else {
            let off = "· " + L("SlideshowOffSummary")
            return queueCount > 0 ? off + " · " + String(format: L("ItemCountShort"), queueCount) : off
        }
        var parts = [queueCount >= 2 ? String(format: L("ItemCountShort"), queueCount) : L("SlideshowTooFewItems")]
        if settings.slideshowRandom { parts.append(L("Random")) }
        return "· " + parts.joined(separator: " · ")
    }

    /// 顺序 + 循环 + 图片间隔；窄窗口（或较长的本地化文字）时循环与间隔换到下一行
    private var settingsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                orderPicker
                loopAndInterval
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 10) {
                orderPicker
                loopAndInterval
            }
        }
    }

    /// 循环 + 图片切换间隔
    private var loopAndInterval: some View {
        HStack(spacing: 16) {
            Toggle(isOn: binding(\.slideshowLoop, ScreenSettingsStore.setSlideshowLoop)) {
                Text(verbatim: L("SlideshowLoop")).font(.system(size: 13))
            }
            .toggleStyle(.checkbox)

            intervalField
        }
        .fixedSize()
    }

    /// 顺序：顺序播放按队列顺序；随机每轮洗牌
    private var orderPicker: some View {
        HStack(spacing: 8) {
            Text(verbatim: L("Order")).font(.system(size: 13, weight: .medium))
            Picker(L("Order"), selection: binding(\.slideshowRandom, ScreenSettingsStore.setSlideshowRandom)) {
                Text(verbatim: L("Sequential")).tag(false)
                Text(verbatim: L("Random")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(L("Order"))
        }
        .fixedSize()
    }

    private var intervalField: some View {
        HStack(spacing: 6) {
            Text(verbatim: L("Image interval")).font(.system(size: 13))
            TextField("", value: binding(\.slideshowImageInterval, ScreenSettingsStore.setSlideshowImageInterval), formatter: intervalFormatter)
                .frame(width: 56)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L("Image interval"))
                .accessibilityValue("\(Int(settings.slideshowImageInterval)) \(L("Seconds"))")
            Text(verbatim: L("Seconds")).font(.system(size: 13)).foregroundStyle(theme.secondaryText)
        }
    }
}
