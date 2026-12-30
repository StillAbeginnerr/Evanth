// Files and pictures for the phone: saving uploads, and small screen pictures that skip unchanged frames.
import AppKit

extension PhoneServer {
    /// Writes uploads sent from the phone (base64 `data`, `name`) to Application Support/Jarvis/Uploads.
    /// Returns the saved paths. Files over 25 MB and unreadable entries are skipped.
    static func saveUploads(_ items: [[String: Any]]) -> [String] {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Jarvis/Uploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var paths: [String] = []
        for item in items.prefix(8) {
            guard let b64 = item["data"] as? String, let data = Data(base64Encoded: b64), data.count <= 25_000_000 else { continue }
            let raw = (item["name"] as? String) ?? "upload"
            let safe = String(raw.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" ? $0 : "_" }.prefix(80))
            let url = dir.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + safe)
            if (try? data.write(to: url)) != nil { paths.append(url.path) }
        }
        return paths
    }

    /// A 256-pixel-wide grayscale thumbnail, for telling real screen changes from noise.
    static func thumbnailPixels(_ jpeg: Data) -> [UInt8]? {
        guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                        kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary)
        else { return nil }
        let w = thumb.width, h = thumb.height
        var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(thumb, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? px : nil
    }

    /// Changed if a few pixels differ clearly; small brightness noise everywhere doesn't count.
    static func screenChanged(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        var clear = 0
        for i in 0..<a.count where abs(Int(a[i]) - Int(b[i])) > 24 {
            clear += 1
            if clear >= 3 { return true }
        }
        return false
    }

    /// Re-encodes a screenshot smaller, for the iPhone's Screen tab (less battery and data).
    static func scaledJPEG(_ data: Data, maxWidth: Int, quality: Double) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: max(200, min(maxWidth, 2400)),
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let rep = NSBitmapImageRep(cgImage: img)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: max(0.2, min(quality, 0.9))])
    }

    func screenJPEG() async -> Data? {
        guard Mac.screenTrusted else { return nil }
        return await Task.detached { () -> Data? in
            guard let shot = try? Mac.screenshot(of: nil) else { return nil }
            return Data(base64Encoded: shot.base64)
        }.value
    }
}
