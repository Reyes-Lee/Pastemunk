import AppKit

/// 讀寫 macOS 內建的截圖設定（和 ⌘⇧5 →「選項」是同一份）
enum ScreenshotPrefs {
    private static let domain = "com.apple.screencapture" as CFString

    private static func get(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain)
    }
    private static func set(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
        CFPreferencesAppSynchronize(domain)
    }

    static var recommended: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Screenshots")
    }

    /// nil 代表系統預設（桌面）
    static var folder: URL? {
        guard let p = get("location") as? String, !p.isEmpty else { return nil }
        return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
    }

    static func setFolder(_ url: URL?) throws {
        if let url = url {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            if let t = get("target") as? String, t != "file" { set("target", "file" as CFString) }
        }
        set("location", url.map { $0.path as CFString })
    }

    /// 浮動縮圖開著時，macOS 要等縮圖消失（約 5 秒）才會真的存檔
    static var showsThumbnail: Bool {
        get { (get("show-thumbnail") as? NSNumber)?.boolValue ?? true }
        set { set("show-thumbnail", newValue as CFBoolean) }
    }
}

/// 監看截圖資料夾，新截圖一存檔就收進歷史。
final class ScreenshotWatcher {
    let store: ClipStore
    var onIngest: ((Date) -> Void)?
    private(set) var folder: URL?
    /// 資料夾不見了，或使用者沒允許讀取
    private(set) var blocked = false
    private var source: DispatchSourceFileSystemObject?
    private var seen: Set<String> = []
    private static let exts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif"]

    init(store: ClipStore) { self.store = store }

    /// - Parameter since: 補收 App 沒開時拍的最後一張（晚於這個時間才收）
    func watch(_ url: URL?, since: Date? = nil) {
        source?.cancel()
        source = nil
        folder = url
        seen = []
        blocked = false
        guard let url = url else { return }
        guard let existing = try? list(url) else { blocked = true; return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { blocked = true; return }
        seen = Set(existing)

        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in self?.scan() }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s

        if let since = since {
            let newest = existing.map { url.appendingPathComponent($0) }
                .filter { Self.isScreenshot($0) && Self.created($0) > since }
                .max { Self.created($0) < Self.created($1) }
            if let newest = newest { ingest(newest, attempt: 0) }
        }
    }

    private func list(_ url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).filter {
            !$0.hasPrefix(".") && Self.exts.contains(($0 as NSString).pathExtension.lowercased())
        }
    }

    private func scan() {
        guard let folder = folder else { return }
        guard let names = try? list(folder) else { blocked = true; return }
        let now = Set(names)
        for name in now.subtracting(seen).sorted() { ingest(folder.appendingPathComponent(name), attempt: 0) }
        seen = now
    }

    /// 檔案剛出現時可能還沒寫完，所以失敗會稍等再試
    private func ingest(_ url: URL, attempt: Int) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var png: Data?
            if Self.isScreenshot(url), let raw = Self.readComplete(url) {
                png = url.pathExtension.lowercased() == "png" ? raw : pngData(from: raw)
            }
            let date = Self.created(url)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let png = png {
                    self.store.addImage(png: png, kind: .screenshot, app: nil,
                                        name: url.lastPathComponent, date: date)
                    self.onIngest?(date)
                } else if attempt < 6 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 * Double(attempt + 1)) {
                        self.ingest(url, attempt: attempt + 1)
                    }
                }
            }
        }
    }

    /// 還在寫入就回傳 nil。ImageIO 對截斷的 PNG 也會回報完成，所以自己檢查結尾
    private static func readComplete(_ url: URL) -> Data? {
        func size() -> Int? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
        }
        let before = size()
        usleep(60_000)
        guard let raw = try? Data(contentsOf: url), !raw.isEmpty, raw.count == before else { return nil }
        if url.pathExtension.lowercased() == "png" {
            guard raw.suffix(64).range(of: Data("IEND".utf8)) != nil else { return nil }
        }
        return raw
    }

    /// macOS 會在截圖檔上加這個標記，用它區分截圖和剛好放進來的其他圖片
    static func isScreenshot(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    static func created(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date.distantPast
    }
}
