//
//  AVDataAsset.swift
//  Desktop Video
//
//  Created by Desktop Video Refactoring
//

import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// 旧版「内存数据 → 临时文件」视频资源的遗留清理工具。
/// 壁纸视频已改为直接以 AVURLAsset 从文件流式播放，旧的 AVDataAsset 类（整文件复制到临时目录）已移除；
/// 这里只保留启动时清理旧版本遗留临时副本的方法。
enum AVDataAsset {
    /// 清理旧版本遗留在临时目录中的视频副本（UUID 命名 + 视频扩展名）。
    /// 进程崩溃 / 强退时 deinit 不会执行，这些多 GB 的文件会一直残留；在后台队列执行，不阻塞主线程。
    static func sweepStaleTempFiles() {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
            var removed = 0
            for file in files {
                // 只匹配本类生成的「<UUID>.<视频扩展名>」文件，避免误删其它临时文件
                guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                      let type = UTType(filenameExtension: file.pathExtension),
                      type.conforms(to: .movie) else { continue }
                if (try? fm.removeItem(at: file)) != nil { removed += 1 }
            }
            dlog("AVDataAsset.sweepStaleTempFiles removed \(removed) stale temp file(s)")
        }
    }
}
