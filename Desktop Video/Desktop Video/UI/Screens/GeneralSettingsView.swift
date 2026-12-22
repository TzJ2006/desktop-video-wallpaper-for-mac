import SwiftUI
import ServiceManagement

struct GeneralSettingsView: View {
    @AppStorage("launchAtLogin")     private var launchAtLogin:     Bool = true
    @AppStorage("selectedLanguage")  private var language:          String = "system"

    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    /// 屏保开关与延迟：写入同一 UserDefaults 键，并经 didSet 实时通知 ScreensaverController
    @ObservedObject private var screensaverSettings = ScreensaverSettings.shared

    @Environment(\.theme) private var theme

    // 语言需要重启才生效：「原始值」用于判断是否真的改变，以及「放弃」时回退。
    // 屏保开关与延迟由 ScreensaverSettings 实时应用，无需重启。
    @State private var originalLanguage = UserDefaults.standard.string(forKey: "selectedLanguage") ?? "system"
    @State private var showStorageSheet = false
    @State private var storageBytes: Int64 = 0

    /// 屏保延迟输入框：限制 1–1440 分钟，避免 0 或负数导致屏保立即触发。
    private static let delayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimum = 1
        formatter.maximum = 1440
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(L("General"), subtitle: L("GeneralSubtitle")) {
                HelpButton(L("Common preferences."))
            }

            preferencesCard
            screensaverCard
            storageCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { storageBytes = MediaStores.inspectManagedDownloads().totalBytes }
        .sheet(isPresented: $showStorageSheet, onDismiss: {
            storageBytes = MediaStores.inspectManagedDownloads().totalBytes
        }) {
            DownloadStorageSheet()
        }
    }

    // MARK: - 通用偏好

    /// 每项一行：左标题、右控件（开关与下拉框都靠右对齐），行间细分隔线。
    private var preferencesCard: some View {
        CardSection(title: L("General"), systemImage: "gearshape") {
            VStack(spacing: 0) {
                settingRow(L("GlobalMute")) {
                    rowSwitch(L("GlobalMute"), isOn: Binding(
                        get: { appState.isGlobalMuted },
                        set: { desktop_videoApp.applyGlobalMute($0) }
                    ))
                }
                rowDivider
                // 登录时启动即时生效（SMAppService），无需重启；开关显示系统中的真实注册状态
                settingRow(L("Launch at login")) {
                    rowSwitch(L("Launch at login"), isOn: Binding(
                        get: { launchAtLogin },
                        set: { setLaunchAtLogin($0) }
                    ))
                }
                .onAppear(perform: syncLaunchAtLoginStatus)
                rowDivider
                // 外观：跟随系统 / 浅色 / 深色，实时生效，无需重启
                settingRow(L("Appearance")) {
                    menuPicker(L("Appearance"), selection: $themeManager.current) {
                        ForEach(AppTheme.allCases) { mode in
                            Text(verbatim: mode.displayName).tag(mode)
                        }
                    }
                }
                rowDivider
                settingRow(L("LibrarySortOrder")) {
                    menuPicker(L("LibrarySortOrder"), selection: Binding(
                        get: { appState.librarySortOrder },
                        set: { appState.librarySortOrder = $0 }
                    )) {
                        ForEach(AppState.LibrarySortOrder.allCases) { order in
                            Text(verbatim: order.description).tag(order)
                        }
                    }
                }
                rowDivider
                settingRow(L("Language")) {
                    menuPicker(L("Language"), selection: $language) {
                        ForEach(SupportedLanguage.allCases, id: \.rawValue) { lang in
                            Text(verbatim: lang.displayName).tag(lang.rawValue)
                        }
                    }
                }
                .onChange(of: language) { _, newValue in
                    guard newValue != originalLanguage else { return }
                    dlog("language changed to \(newValue), restart required")
                    let previous = originalLanguage
                    desktop_videoApp.showRestartAlert {
                        originalLanguage = newValue
                    } onDiscard: {
                        language = previous
                    }
                }
            }
        }
    }

    // MARK: - 屏幕保护

    /// 与上面同样的行样式：先是开关行，再是「空闲多久后开始」行（关闭时禁用）。
    private var screensaverCard: some View {
        CardSection(title: L("ScreenSaverTitle"), systemImage: "moon.stars") {
            VStack(spacing: 0) {
                settingRow(L("ScreenSaverEnable")) {
                    rowSwitch(L("ScreenSaverEnable"), isOn: $screensaverSettings.isEnabled)
                }
                rowDivider
                settingRow(L("ScreenSaverDelay")) {
                    HStack(spacing: 6) {
                        TextField("15", value: $screensaverSettings.delayMinutes, formatter: Self.delayFormatter)
                            .frame(width: 50)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(L("ScreenSaverDelay"))
                        Text(verbatim: L("MinutetoSaver"))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .disabled(!screensaverSettings.isEnabled)
                .opacity(screensaverSettings.isEnabled ? 1 : 0.5)
                .onChange(of: screensaverSettings.delayMinutes) { _, newValue in
                    // 实时生效（ScreensaverSettings 通知屏保控制器重排计时器）；兜底防止写入小于 1 分钟的值
                    if newValue < 1 { screensaverSettings.delayMinutes = 1 }
                    dlog("screensaverDelayMinutes changed to \(newValue)")
                }
            }
        }
    }

    // MARK: - 下载与存储

    private var storageCard: some View {
        CardSection(title: L("StorageTitle"), systemImage: "internaldrive") {
            settingRow(L("StorageManagedUsage")) {
                HStack(spacing: 10) {
                    Text(verbatim: DownloadStorageManager.formatBytes(storageBytes))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                    Button(L("StorageManage")) {
                        dlog("Opening download storage sheet from General Settings")
                        showStorageSheet = true
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - 登录时启动

    /// 注册 / 注销登录项；失败时回退开关并记录日志（不再提示重启）。
    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
            dlog("launchAtLogin set to \(enabled)")
        } catch {
            errorLog("launchAtLogin \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
            syncLaunchAtLoginStatus()
        }
    }

    /// 用系统中的真实登录项状态刷新开关（而非假定的默认值）。
    private func syncLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        let enabled = (status == .enabled || status == .requiresApproval)
        if launchAtLogin != enabled { launchAtLogin = enabled }
        dlog("launchAtLogin status=\(status.rawValue) enabled=\(enabled)")
    }

    // MARK: - 行布局（与壁纸页一致：13pt 文字、小号开关）

    private var rowDivider: some View { Divider() }

    /// 行右侧的小号开关（标题在行左侧，这里只为辅助功能提供名称）。
    private func rowSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel(title)
    }

    /// 行右侧的原生下拉框：按内容定宽并靠右，各行右边缘对齐。
    private func menuPicker<Value: Hashable, Options: View>(
        _ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options
    ) -> some View {
        Picker(title, selection: selection, content: options)
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(title)
    }

    /// 统一的「左标题 + 右控件」设置行。
    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
                .font(.system(size: 13))
                .foregroundStyle(theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)   // 放不下时换行而非截断
            Spacer(minLength: 8)
            control()
        }
        .font(.system(size: 13))
        .frame(minHeight: 24)
        .padding(.vertical, 8)
    }
}
