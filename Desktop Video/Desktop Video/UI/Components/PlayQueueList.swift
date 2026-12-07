import SwiftUI
import AppKit

/// 某块显示器的播放队列（自动连播卡片展开后的主体，「音乐播放器」模型）。
/// - 行：缩略图（共享缩略图缓存）、文件名、图片徽标；正在显示的一项带播放标记与强调色底；悬停时出现移除按钮。
///   单击立即播放；右键：立即播放 / 下一个播放 / 从队列移除。
/// - 拖动行调整顺序；从画廊拖来的壁纸放在哪一行上就插到那一行之前（拖到卡片其它位置由外层追加到队尾）。
/// - 超过 6 行时列表限高并在内部滚动；不超过时不嵌套滚动视图，滚轮始终滚动整页。
/// - 随机模式下仍显示存储的队列顺序（同音乐 App）。
/// 只在不跟随其它显示器时显示（编辑作用于本屏自己保存的队列）。
struct PlayQueueList: View {
    let screen: NSScreen

    @ObservedObject private var queues = QueueStore.shared
    /// 正在显示的队列项（`currentItemByScreen`）
    @ObservedObject private var slideshow = SlideshowController.shared
    /// 行的内容类型与「加入整个壁纸库」
    @ObservedObject private var library = LibraryStore.shared
    @State private var confirmClear = false
    /// 拖放悬停中的目标行（显示插入线）
    @State private var dropTargetKey: String?
    @Environment(\.theme) private var theme

    static let rowHeight: CGFloat = 38
    private static let rowSpacing: CGFloat = 2
    private static let visibleRows = 6

    private var screenID: String { screen.dv_displayUUID }

    var body: some View {
        let queue = queues.queue(forScreenID: screenID)
        VStack(alignment: .leading, spacing: 8) {
            if queue.isEmpty {
                emptyState
            } else if queue.count > Self.visibleRows {
                ScrollView(.vertical) {
                    rows(queue)
                }
                .frame(height: Self.height(forRows: Self.visibleRows))
            } else {
                rows(queue)
            }
            footer(queue)
        }
        .confirmationDialog(L("ClearQueueTitle"), isPresented: $confirmClear) {
            Button(L("ClearQueue"), role: .destructive) {
                dlog("queue cleared by user on \(screen.dv_localizedName)")
                queues.clear(screenID: screenID)
            }
            // 显式提供已本地化的取消按钮（系统默认的 Cancel 不跟随 App 内选择的语言）
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(verbatim: String(format: L("ClearQueueMessage"), queue.count))
        }
    }

    private static func height(forRows count: Int) -> CGFloat {
        CGFloat(count) * rowHeight + CGFloat(max(count - 1, 0)) * rowSpacing
    }

    private func rows(_ queue: [String]) -> some View {
        let current = slideshow.currentItemByScreen[screenID]
        return LazyVStack(spacing: Self.rowSpacing) {
            ForEach(Array(queue.enumerated()), id: \.element) { index, key in
                QueueRow(
                    urlString: key,
                    isVideo: library.contentType(forURLString: key) == "video",
                    isCurrent: key == current,
                    isDropTarget: dropTargetKey == key,
                    onPlay: { play(key) },
                    onPlayNext: { SlideshowController.shared.playNext(urlString: key, on: screen) },
                    onRemove: { queues.remove([key], fromScreenID: screenID) })
                // 放在这一行上：插到它之前（队列内的行为移动，画廊来的为插入）
                .dropDestination(for: String.self) { items, _ in
                    dropTargetKey = nil
                    return queues.place(items, at: index, inScreenID: screenID)
                } isTargeted: { targeted in
                    if targeted {
                        dropTargetKey = key
                    } else if dropTargetKey == key {
                        dropTargetKey = nil
                    }
                }
            }
        }
    }

    /// 空队列：一行说明如何添加（这一块同样可以接收拖放）。
    private var emptyState: some View {
        Text(verbatim: L("QueueEmptyHint"))
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(theme.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
    }

    /// 底部：加入整个壁纸库、清空、项数。窄窗口（或较长的本地化文字）时项数换到下一行。
    private func footer(_ queue: [String]) -> some View {
        let buttons = HStack(spacing: 8) {
            Button(action: addEntireLibrary) {
                Label(L("AddEntireLibrary"), systemImage: "text.badge.plus")
            }
            .disabled(!canAddLibrary(queue))
            Button(L("ClearQueue")) { confirmClear = true }
                .disabled(queue.isEmpty)
        }
        .controlSize(.small)
        .fixedSize()
        let count = Text(verbatim: String(format: L("ItemCountShort"), queue.count))
            .font(.system(size: 11))
            .foregroundStyle(theme.secondaryText)
            .monospacedDigit()
            .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                buttons
                Spacer(minLength: 8)
                count
            }
            VStack(alignment: .leading, spacing: 6) {
                buttons
                count
            }
        }
    }

    /// 壁纸库中可入队（视频 / 图片），按画廊的显示顺序：视频在前、图片在后，各自按当前排序。
    private var libraryMedia: [String] {
        let sorted = library.items(sortedBy: AppState.shared.librarySortOrder).filter { !$0.isWeb }
        return (sorted.filter(\.isVideo) + sorted.filter { !$0.isVideo }).map(\.urlString)
    }

    private func canAddLibrary(_ queue: [String]) -> Bool {
        let present = Set(queue)
        return library.items.contains { !$0.isWeb && !present.contains($0.urlString) }
    }

    private func addEntireLibrary() {
        let added = queues.append(libraryMedia, toScreenID: screenID)
        dlog("queue: added \(added) library item(s) on \(screen.dv_localizedName)")
    }

    private func play(_ key: String) {
        dlog("queue row play on \(screen.dv_localizedName)")
        SlideshowController.shared.play(urlString: key, on: screen)
    }
}

/// 队列中的一行。
private struct QueueRow: View {
    let urlString: String
    let isVideo: Bool
    let isCurrent: Bool
    let isDropTarget: Bool
    let onPlay: () -> Void
    let onPlayNext: () -> Void
    let onRemove: () -> Void

    @State private var isHovering = false
    @Environment(\.theme) private var theme

    private var url: URL? { URL(string: urlString) }
    private var name: String { url?.lastPathComponent ?? urlString }

    var body: some View {
        HStack(spacing: 10) {
            MediaThumbnail(url: url, isVideo: isVideo, size: CGSize(width: 48, height: 30))
                .overlay {
                    if isCurrent {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(theme.accent))
                    }
                }

            Text(verbatim: name)
                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            if !isVideo {
                Text(verbatim: L("Image"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.contentTypeColor(isWeb: false, isVideo: false))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3)
                        .fill(theme.contentTypeBadgeBackground(isWeb: false, isVideo: false)))
                    .fixedSize()
            }

            Spacer(minLength: 4)

            // 移除按钮的占位（按钮本身叠在行的拖动区域之上，见下方 overlay），避免文件名宽度跳动
            Color.clear.frame(width: 20, height: 20)
        }
        .padding(.horizontal, 8)
        .frame(height: PlayQueueList.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isCurrent ? theme.selectionFill
                      : (isHovering ? Color.primary.opacity(0.06) : Color.clear))
        )
        // 拖放插入线：放下后插到这一行之前
        .overlay(alignment: .top) {
            if isDropTarget {
                Capsule()
                    .fill(theme.accent)
                    .frame(height: 2)
                    .offset(y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPlay)
        .draggable(urlString) {
            Label(name, systemImage: isVideo ? "film" : "photo")
                .font(.system(size: 12))
                .padding(6)
        }
        // 移除按钮必须放在 `.draggable` 之外：放在可拖动的行内部时，按下鼠标会被拖动手势吃掉，点击无效
        .overlay(alignment: .trailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovering ? 1 : 0)
            .disabled(!isHovering)
            .help(L("RemoveFromQueue"))
            .accessibilityHidden(true)
            .padding(.trailing, 8)
        }
        .contextMenu {
            Button(L("PlayNow"), action: onPlay)
            Button(L("PlayNext"), action: onPlayNext)
            Divider()
            Button(L("RemoveFromQueue"), role: .destructive, action: onRemove)
        }
        .help(name)
        // 无障碍：整行一个元素，单击 = 立即播放，其余操作作为自定义动作
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(isCurrent ? L("NowPlaying") : "")
        .accessibilityAction { onPlay() }
        .accessibilityAction(named: L("PlayNext"), onPlayNext)
        .accessibilityAction(named: L("RemoveFromQueue"), onRemove)
    }
}
