import SwiftUI
import AppKit

/// 「墙纸」页上的播放模式折叠栏（原独立的「播放」页并入此处）：
/// 收起时头部就能三选一切换模式；展开后是模式说明、恢复默认，以及「自动」模式下的遮挡灵敏度。
/// 播放模式按显示器（跟随其它显示器时整张卡片隐藏，由根显示器决定）；遮挡灵敏度是全局设置（多屏时注明），
/// 「任一屏幕被遮挡时暂停所有屏幕」在多屏的「概览」标签中。
struct PlaybackSettingsCard: View {
    /// 所选显示器
    let screen: NSScreen
    @ObservedObject private var appState = AppState.shared
    /// 每屏设置（revision 变化时重新读取）
    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    /// 显示器数量：多屏时注明灵敏度作用于所有显示器。
    @ObservedObject private var screenObserver = ScreenObserver.shared

    @Environment(\.theme) private var theme

    /// 灵敏度滑块拖动中的草稿值：拖动时只更新本地显示，松手再写回 AppState（避免每个采样都发布 + 写 UserDefaults）。
    @State private var sensitivityDraft: Double?

    var body: some View {
        CollapsibleCard(
            title: L("PlaybackMode"),
            systemImage: "bolt.circle",
            summary: summary,
            trailing: {
                // 收起时也能一步切换模式（系统分段控件，与连播卡片的选择器同一风格）
                Picker(L("PlaybackMode"), selection: modeBinding) {
                    ForEach(AppState.PlaybackMode.allCases) { mode in
                        Text(verbatim: mode.description).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(L("PlaybackMode"))
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(playbackMode.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                // 遮挡相关设置只在「自动」模式下生效，其它模式隐藏
                if playbackMode == .automatic {
                    thresholdRow
                }

                // 文字按钮（单独一个逆时针箭头图标容易被误解为「重播」）；已是默认值时禁用
                HStack {
                    Spacer(minLength: 0)
                    Button(L("RestoreDefaults"), action: restoreDefaults)
                        .controlSize(.small)
                        .disabled(isAtDefaults)
                }
            }
        }
    }

    private var screenID: String { screen.dv_displayUUID }

    /// 该屏生效的播放模式
    private var playbackMode: AppState.PlaybackMode {
        screenSettings.effectiveSettings(forScreenID: screenID).playbackMode
    }

    /// 写入该屏自己的模式
    private var modeBinding: Binding<AppState.PlaybackMode> {
        Binding(
            get: { playbackMode },
            set: { screenSettings.setPlaybackMode($0, forScreenID: screenID) })
    }

    /// 收起时的摘要：只有「自动」模式有值得显示的数字（灵敏度）。
    private var summary: String? {
        guard playbackMode == .automatic else { return nil }
        return "· " + String(format: L("SensitivitySummary"), Int(sensitivityDraft ?? appState.idlePauseSensitivity))
    }

    private var thresholdRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("idlePauseSensitivity"))
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text("\(Int(sensitivityDraft ?? appState.idlePauseSensitivity))%")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    // 深色半透明底上用强调色文字会发暗，数值用主文字色
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(theme.controlBackground))
                    .overlay(Capsule().strokeBorder(theme.cardBorder, lineWidth: 1))
            }

            SnappingSlider(
                value: Binding(
                    get: { sensitivityDraft ?? appState.idlePauseSensitivity },
                    set: { newValue in
                        // 拖动中只更新草稿；非拖动（辅助功能调节）直接提交
                        if sensitivityDraft != nil { sensitivityDraft = newValue } else { appState.idlePauseSensitivity = newValue }
                    }
                ),
                onEditingChanged: { editing in
                    if editing {
                        sensitivityDraft = appState.idlePauseSensitivity
                    } else if let draft = sensitivityDraft {
                        sensitivityDraft = nil
                        if draft != appState.idlePauseSensitivity { appState.idlePauseSensitivity = draft }
                        dlog("idlePauseSensitivity committed \(draft)")
                    }
                }
            )
            .accessibilityLabel(L("idlePauseSensitivity"))

            // 说明灵敏度的含义（遮挡面积阈值）；多屏时注明它不按显示器区分
            Text(verbatim: screenObserver.screens.count > 1
                 ? "\(L("CoverSensitivityHint")) \(L("SensitivityAllDisplays"))"
                 : L("CoverSensitivityHint"))
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 恢复默认设置（实时生效，无需重启）。只重置本卡片的两项（该屏模式与灵敏度），连播设置不在此重置

    private static let defaultSensitivity = 50.0

    private var isAtDefaults: Bool {
        playbackMode == .automatic
            && appState.idlePauseSensitivity == Self.defaultSensitivity
    }

    private func restoreDefaults() {
        dlog("Playback restoreDefaults")
        screenSettings.setPlaybackMode(.automatic, forScreenID: screenID)
        appState.idlePauseSensitivity = Self.defaultSensitivity
    }
}
