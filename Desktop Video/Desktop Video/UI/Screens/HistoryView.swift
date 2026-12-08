import SwiftUI

struct HistoryView: View {
    /// 全局共享的屏幕列表与选中显示器（与墙纸页、迷你浮窗同步）。
    @ObservedObject private var screenObserver = ScreenObserver.shared
    @ObservedObject private var store = HistoryStore.shared

    @State private var lastApplied: (id: HistoryRecord.ID, at: Date)?

    private var selectedScreenID: String { screenObserver.selectedScreen?.dv_displayUUID ?? "" }

    var body: some View {
        // 每次 body 求值只过滤排序一次（原先每行分隔线判断都会重算整个列表，O(n²)）
        let history = store.records(for: selectedScreenID)
        let lastID = history.last?.id
        let screenID = selectedScreenID
        // 页面骨架与其他三页一致：PageHeader + 卡片
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(L("History"), subtitle: L("Previously used wallpapers."))
            historyCard(history: history, lastID: lastID, screenID: screenID)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historyCard(history: [HistoryRecord], lastID: HistoryRecord.ID?, screenID: String) -> some View {
        CardSection(title: L("History"), systemImage: "clock.arrow.circlepath") {
            // Screen picker for multi-display
            if screenObserver.screens.count > 1 {
                Picker(L("Screen"), selection: Binding(
                    // 选中的显示器断开时显示回退的屏幕，但不改写持久化的选择
                    get: { screenObserver.resolvedSelectedScreenID },
                    set: { screenObserver.selectedScreenID = $0 }
                )) {
                    ForEach(screenObserver.screens, id: \.dv_displayUUID) { screen in
                        Text(screen.dv_localizedName).tag(screen.dv_displayUUID).font(.system(size: 15))
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 15))
                .padding(.bottom, 4)
            }

            // Clear history button
            if !history.isEmpty {
                HStack {
                    Spacer()
                    Button(action: { store.clear(screenID: screenID) }) {
                        Text(L("Clear History"))
                            .font(.system(size: 13))
                    }
                }
            }

            // History list（只显示该屏真正设为过壁纸的记录；仅添加进库的不在此显示）
            if history.isEmpty {
                Text(L("No history yet"))
                    .foregroundColor(.secondary)
                    .font(.system(size: 14))
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                // 惰性栈：外层 AppMainWindow 已是 ScrollView，只为可见行创建视图、解析书签与解码缩略图
                LazyVStack(spacing: 0) {
                    ForEach(history) { entry in
                        HistoryItemRow(entry: entry, date: entry.date) {
                            // 冷却只忽略对同一条目的重复点击，不丢弃对其它条目的点击
                            let now = Date()
                            if let last = lastApplied, last.id == entry.id, now.timeIntervalSince(last.at) < 1.0 { return }
                            lastApplied = (entry.id, now)
                            applyWallpaper(entry)
                        }
                        if entry.id != lastID {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func applyWallpaper(_ entry: HistoryRecord) {
        guard let selected = screenObserver.selectedScreen else { return }
        // 跟随中的屏幕不单独换壁纸（会与主屏不一致，并把主屏的缩放写进它自己的配置）：改为应用到它跟随的屏幕，本屏随之镜像
        let leader = ScreenSettingsStore.shared.activeLeaderID(forScreenID: selected.dv_displayUUID)
            .flatMap { NSScreen.screen(forUUID: $0) }
        let screen = leader ?? selected
        // 与画廊共用应用逻辑：沿用该屏当前音量，文件不可访问时先请求重新授权
        WallpaperApplier.apply(entry, to: screen)
    }
}
