import AppKit
import CryptoKit
import ImageIO

enum ClipKind: String, Codable { case text, image, screenshot, files }

struct ClipItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: ClipKind
    var text: String?
    var paths: [String]?
    /// 影像存成 <id>.png；格式化文字另存 <id>.rtf / <id>.html
    var hasRTF = false
    var hasHTML = false
    var width: Int?
    var height: Int?
    var sourceApp: String?
    var hash: String
    var date = Date()

    var isImage: Bool { kind == .image || kind == .screenshot }
}

/// 剪貼簿歷史，所有方法都在主執行緒呼叫。
final class ClipStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    let dir: URL
    var limit: Int { didSet { trim(); save() } }

    private let ioQueue = DispatchQueue(label: "pastemunk.store")
    private let thumbs = NSCache<NSString, NSImage>()
    private var indexURL: URL { dir.appendingPathComponent("history.json") }

    init(dir: URL, limit: Int = 200) {
        self.dir = dir
        self.limit = limit
        // 歷史可能有私人內容，只讓目前使用者讀取
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? Data(contentsOf: indexURL) {
            if let list = try? JSONDecoder().decode([ClipItem].self, from: data) {
                items = list
            } else {
                // 壞掉的索引留一份備份，不要直接蓋掉
                let bak = dir.appendingPathComponent("history.broken.json")
                try? FileManager.default.removeItem(at: bak)
                try? FileManager.default.moveItem(at: indexURL, to: bak)
            }
        }
    }

    static func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func blobURL(_ item: ClipItem, _ ext: String = "png") -> URL {
        dir.appendingPathComponent("\(item.id.uuidString).\(ext)")
    }

    // MARK: 新增

    func addText(_ text: String, rtf: Data?, html: Data?, app: String?) {
        let hash = "t" + Self.sha(Data(text.utf8))
        var item = ClipItem(kind: .text, text: text, sourceApp: app, hash: hash)
        if let rtf = rtf, (try? rtf.write(to: blobURL(item, "rtf"))) != nil { item.hasRTF = true }
        if let html = html, (try? html.write(to: blobURL(item, "html"))) != nil { item.hasHTML = true }
        insert(item)
    }

    func addFiles(_ paths: [String], app: String?) {
        let hash = "f" + Self.sha(Data(paths.joined(separator: "\n").utf8))
        insert(ClipItem(kind: .files, paths: paths, sourceApp: app, hash: hash))
    }

    @discardableResult
    func addImage(png: Data, kind: ClipKind, app: String?, name: String? = nil, date: Date = Date()) -> Bool {
        guard let src = CGImageSourceCreateWithData(png as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return false }
        var item = ClipItem(kind: kind, text: name, width: w, height: h, sourceApp: app,
                            hash: "i" + Self.sha(png), date: date)
        // 同一張截圖又被複製時，仍然要記得它是截圖
        if let old = items.first(where: { $0.hash == item.hash }), old.kind == .screenshot {
            item.kind = .screenshot
            item.text = item.text ?? old.text
        }
        do { try png.write(to: blobURL(item), options: .atomic) } catch { return false }
        insert(item)
        return true
    }

    private func insert(_ item: ClipItem) {
        for old in items where old.hash == item.hash { removeBlobs(old) }
        items.removeAll { $0.hash == item.hash }
        items.insert(item, at: 0)
        trim()
        save()
    }

    // MARK: 修改

    func moveToTop(_ item: ClipItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), i > 0 else { return }
        items.insert(items.remove(at: i), at: 0)
        save()
    }

    func delete(_ item: ClipItem) {
        items.removeAll { $0.id == item.id }
        removeBlobs(item)
        save()
    }

    func clear() {
        items.forEach(removeBlobs)
        items = []
        save()
    }

    /// 依拍攝時間，而不是清單順序（貼過舊截圖會把它移到最上面）
    var latestScreenshot: ClipItem? {
        items.filter { $0.kind == .screenshot }.max { $0.date < $1.date }
    }

    private func trim() {
        guard items.count > limit else { return }
        items[limit...].forEach(removeBlobs)
        items.removeLast(items.count - limit)
    }

    private func removeBlobs(_ item: ClipItem) {
        for ext in ["png", "rtf", "html"] { try? FileManager.default.removeItem(at: blobURL(item, ext)) }
        for size in [120, 900] { thumbs.removeObject(forKey: "\(item.id)-\(size)" as NSString) }
    }

    private func save() {
        let snapshot = items, url = indexURL
        ioQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    func flush() { ioQueue.sync {} }

    // MARK: 寫回剪貼簿

    func write(_ item: ClipItem, to pb: NSPasteboard) -> Bool {
        switch item.kind {
        case .text:
            guard let text = item.text else { return false }
            pb.clearContents()
            if item.hasRTF, let d = try? Data(contentsOf: blobURL(item, "rtf")) { pb.setData(d, forType: .rtf) }
            if item.hasHTML, let d = try? Data(contentsOf: blobURL(item, "html")) { pb.setData(d, forType: .html) }
            return pb.setString(text, forType: .string)
        case .image, .screenshot:
            guard let d = try? Data(contentsOf: blobURL(item)) else { return false }
            pb.clearContents()
            return pb.setData(d, forType: .png)
        case .files:
            let urls = (item.paths ?? []).filter { FileManager.default.fileExists(atPath: $0) }
                .map { URL(fileURLWithPath: $0) as NSURL }
            guard !urls.isEmpty else { return false }
            pb.clearContents()
            return pb.writeObjects(urls)
        }
    }

    func thumbnail(_ item: ClipItem, size: Int) -> NSImage? {
        guard item.isImage else { return nil }
        let key = "\(item.id)-\(size)" as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: size,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let src = CGImageSourceCreateWithURL(blobURL(item) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        thumbs.setObject(img, forKey: key)
        return img
    }
}

func pngData(from data: Data) -> Data? {
    NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
}
