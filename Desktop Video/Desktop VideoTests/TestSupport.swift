import Foundation
import XCTest

extension XCTestCase {
    /// 为本测试创建一个独立的临时目录（位于宿主 App 沙盒的 tmp 内），测试结束自动删除。
    /// 所有文件存储测试都只读写这里，绝不触碰真实的 Application Support / UserDefaults。
    func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DesktopVideoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            // 恢复可能被测试改为只读的权限后再删除
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    /// 独立的 UserDefaults 套件，测试结束移除整个域。
    /// 名称用进程内递增序号（而非 UUID）：cfprefsd 在域被移除后仍可能留下一个空 plist，
    /// 固定的名称会在下次运行时被复用，沙盒 Preferences 里的残留文件数量因此有上限、不会越积越多。
    func makeIsolatedDefaults() -> UserDefaults {
        let name = "DesktopVideoTests.\(IsolatedDefaultsCounter.next())"
        let defaults = UserDefaults(suiteName: name)!
        // 上一次运行可能留下同名域，先清空再使用
        defaults.removePersistentDomain(forName: name)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            CFPreferencesAppSynchronize(name as CFString)
            let plist = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Preferences/\(name).plist")
            try? FileManager.default.removeItem(at: plist)
        }
        return defaults
    }
}

private enum IsolatedDefaultsCounter {
    private static let lock = NSLock()
    private static var value = 0

    static func next() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }
}
