import Compression
import XCTest
@testable import Desktop_Video

@MainActor
final class WebPackageImporterTests: XCTestCase {
    private struct ZipSpec {
        let name: String
        let data: Data
        let deflate: Bool
        let isSymlink: Bool

        init(name: String, data: Data, deflate: Bool = false, isSymlink: Bool = false) {
            self.name = name
            self.data = data
            self.deflate = deflate
            self.isSymlink = isSymlink
        }
    }

    /// 构造标准 Stored / Raw-Deflate ZIP 测试数据。
    private static func makeZip(entries: [ZipSpec]) -> Data {
        var out = Data()
        var central = Data()

        func appendLE16(_ target: inout Data, _ v: UInt16) {
            target.append(UInt8(v & 0xFF))
            target.append(UInt8((v >> 8) & 0xFF))
        }
        func appendLE32(_ target: inout Data, _ v: UInt32) {
            target.append(UInt8(v & 0xFF))
            target.append(UInt8((v >> 8) & 0xFF))
            target.append(UInt8((v >> 16) & 0xFF))
            target.append(UInt8((v >> 24) & 0xFF))
        }

        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let method: UInt16 = entry.deflate ? 8 : 0
            let payload: Data
            if entry.deflate, !entry.data.isEmpty {
                var dst = [UInt8](repeating: 0, count: entry.data.count + 128)
                let size = entry.data.withUnsafeBytes { rawSrc -> Int in
                    guard let ptr = rawSrc.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                    return dst.withUnsafeMutableBufferPointer { dstBuf in
                        compression_encode_buffer(dstBuf.baseAddress!, dstBuf.count, ptr, entry.data.count, nil, COMPRESSION_ZLIB)
                    }
                }
                payload = Data(dst.prefix(size))
            } else {
                payload = entry.data
            }

            let localOffset = UInt32(out.count)
            // Local file header
            appendLE32(&out, 0x04034b50)
            appendLE16(&out, 20)
            appendLE16(&out, 0)
            appendLE16(&out, method)
            appendLE16(&out, 0); appendLE16(&out, 0)
            appendLE32(&out, 0) // crc unused by importer
            appendLE32(&out, UInt32(payload.count))
            appendLE32(&out, UInt32(entry.data.count))
            appendLE16(&out, UInt16(nameBytes.count))
            appendLE16(&out, 0)
            out.append(nameBytes)
            out.append(payload)

            // Central directory header
            appendLE32(&central, 0x02014b50)
            appendLE16(&central, (3 << 8) | 20) // UNIX
            appendLE16(&central, 20)
            appendLE16(&central, 0)
            appendLE16(&central, method)
            appendLE16(&central, 0); appendLE16(&central, 0)
            appendLE32(&central, 0)
            appendLE32(&central, UInt32(payload.count))
            appendLE32(&central, UInt32(entry.data.count))
            appendLE16(&central, UInt16(nameBytes.count))
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            let extAttrs: UInt32 = entry.isSymlink ? (0o120777 << 16) : (0o100644 << 16)
            appendLE32(&central, extAttrs)
            appendLE32(&central, localOffset)
            central.append(nameBytes)
        }

        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(central.count)
        out.append(central)

        // End of central directory
        appendLE32(&out, 0x06054b50)
        appendLE16(&out, 0); appendLE16(&out, 0)
        appendLE16(&out, UInt16(entries.count))
        appendLE16(&out, UInt16(entries.count))
        appendLE32(&out, cdSize)
        appendLE32(&out, cdOffset)
        appendLE16(&out, 0)
        return out
    }

    func testImportValidDeflateAndStoredZipWithSingleFolderUnwrap() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("dv-import-\(UUID().uuidString)", isDirectory: true)
        let packagesRoot = temp.appendingPathComponent("Packages", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        let infoJSON = """
        {"Title":"Aurora Test","Author":"Tester","License":"MIT","FileName":"index.html"}
        """
        let html = "<!doctype html><script src=\"./main.js\"></script><canvas></canvas>"
        let js = "console.log('offline safe');"
        let zipData = Self.makeZip(entries: [
            ZipSpec(name: "__MACOSX/._junk", data: Data("junk".utf8)),
            ZipSpec(name: "AuroraPack/LivelyInfo.json", data: Data(infoJSON.utf8), deflate: true),
            ZipSpec(name: "AuroraPack/index.html", data: Data(html.utf8), deflate: true),
            ZipSpec(name: "AuroraPack/main.js", data: Data(js.utf8), deflate: false),
        ])
        let zipURL = temp.appendingPathComponent("AuroraPack.lively")
        try zipData.write(to: zipURL)

        let result = try WebPackageImporter.importPackage(from: zipURL, destinationRoot: packagesRoot)
        XCTAssertEqual(result.installed.title, "Aurora Test")
        XCTAssertEqual(result.installed.author, "Tester")
        XCTAssertEqual(result.installed.license, "MIT")
        XCTAssertFalse(result.installed.hasInlineScripts)
        XCTAssertFalse(result.installed.allowInlineScripts)
        XCTAssertTrue(fm.fileExists(atPath: result.destinationDirectory.appendingPathComponent("main.js").path))

        // 验证 store 往返与安全移除
        let store = WebPackageStore(isolatedIn: temp, packagesRoot: packagesRoot)
        XCTAssertTrue(store.add(result.installed))
        XCTAssertEqual(store.packages.count, 1)
        XCTAssertTrue(store.setAllowInlineScripts(true, forID: result.installed.id))
        XCTAssertEqual(store.installedPackage(forID: result.installed.id)?.allowInlineScripts, true)
    }

    func testSecurityRejections() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("dv-import-sec-\(UUID().uuidString)", isDirectory: true)
        let packagesRoot = temp.appendingPathComponent("Packages", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        // 1. Zip-Slip
        let slipURL = temp.appendingPathComponent("slip.zip")
        try Self.makeZip(entries: [ZipSpec(name: "../evil.html", data: Data("x".utf8))]).write(to: slipURL)
        XCTAssertThrowsError(try WebPackageImporter.importPackage(from: slipURL, destinationRoot: packagesRoot))

        // 2. 符号链接
        let symlinkURL = temp.appendingPathComponent("link.zip")
        try Self.makeZip(entries: [ZipSpec(name: "index.html", data: Data("/etc/passwd".utf8), isSymlink: true)]).write(to: symlinkURL)
        XCTAssertThrowsError(try WebPackageImporter.importPackage(from: symlinkURL, destinationRoot: packagesRoot))

        // 3. 可执行文件
        let exeURL = temp.appendingPathComponent("exe.zip")
        try Self.makeZip(entries: [
            ZipSpec(name: "index.html", data: Data("<html></html>".utf8)),
            ZipSpec(name: "payload.exe", data: Data("MZ".utf8))
        ]).write(to: exeURL)
        XCTAssertThrowsError(try WebPackageImporter.importPackage(from: exeURL, destinationRoot: packagesRoot))
    }

    func testInlineScriptDetection() {
        XCTAssertTrue(WebPackageImporter.detectInlineScript(inHTML: "<script>alert(1)</script>"))
        XCTAssertTrue(WebPackageImporter.detectInlineScript(inHTML: "<SCRIPT type=\"text/javascript\">var x=1;</SCRIPT>"))
        XCTAssertFalse(WebPackageImporter.detectInlineScript(inHTML: "<script type=\"module\" src=\"./main.mjs\"></script>"))
        XCTAssertFalse(WebPackageImporter.detectInlineScript(inHTML: "<script type=\"application/json\">{\"a\":1}</script>"))
        XCTAssertFalse(WebPackageImporter.detectInlineScript(inHTML: "<script type=\"x-shader/x-fragment\">void main(){}</script>"))
    }
}
