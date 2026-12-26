// 用獨立的剪貼簿和暫存資料夾測試，不碰使用者真正的剪貼簿與設定。
import AppKit
import SwiftUI

let tmp = URL(fileURLWithPath: CommandLine.arguments[1])
let shots = tmp.appendingPathComponent("shots"), data = tmp.appendingPathComponent("data")
try! FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
_ = NSApplication.shared

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "  ok  " : " FAIL ", name); if !ok { failures += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func image(_ c: NSColor, _ w: Int = 640, _ h: Int = 400) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    c.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 60, y: 60, width: 200, height: 200)).fill()
    return r
}
func png(_ c: NSColor) -> Data { image(c).representation(using: .png, properties: [:])! }
func mark(_ u: URL) {
    let v = try! PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
    _ = v.withUnsafeBytes { setxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, v.count, 0, 0) }
}

let pb = NSPasteboard(name: .init("pastemunk.test.\(getpid())"))
let store = ClipStore(dir: data, limit: 200)
let mon = PasteboardMonitor(pb: pb, store: store)

pb.clearContents(); pb.setString("第一段文字", forType: .string); mon.poll()
check(store.items.first?.text == "第一段文字", "記錄文字")
pb.clearContents(); pb.setString("https://example.com/article", forType: .string); mon.poll()
pb.clearContents(); pb.setString("第一段文字", forType: .string); mon.poll()
check(store.items.count == 2 && store.items[0].text == "第一段文字", "重複內容移到最上面")
pb.clearContents(); pb.setString("p@ss", forType: .string)
pb.setString("", forType: .init("org.nspasteboard.ConcealedType")); mon.poll()
check(store.items.count == 2, "不記錄密碼")
let rtf = Data(#"{\rtf1\ansi \b bold\b0}"#.utf8)
pb.clearContents(); pb.setData(rtf, forType: .rtf); pb.setString("bold", forType: .string); mon.poll()
check(store.items[0].hasRTF, "保留格式")
pb.clearContents(); check(store.write(store.items[0], to: pb) && pb.data(forType: .rtf) == rtf, "格式可貼回")
mon.ignoreCurrent(); mon.poll(); check(store.items.count == 3, "不重複記錄自己貼的內容")
pb.clearContents(); pb.setData(image(.systemPurple).tiffRepresentation!, forType: .tiff); mon.poll(); spin(0.5)
check(store.items[0].kind == .image && store.items[0].width == 640, "TIFF 圖片")
pb.clearContents(); pb.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL]); mon.poll()
check(store.items[0].kind == .files, "檔案")
mon.paused = true; pb.clearContents(); pb.setString("暫停中", forType: .string); mon.poll(); mon.paused = false; mon.poll()
check(store.items[0].kind == .files, "暫停時不記錄")

// 截圖
let old = shots.appendingPathComponent("old.png"); try! png(.systemGreen).write(to: old); mark(old)
let watcher = ScreenshotWatcher(store: store)
var ingested = 0; watcher.onIngest = { _ in ingested += 1 }
watcher.watch(shots, since: .distantPast); spin(0.5)
check(store.items[0].kind == .screenshot && ingested == 1, "補收 App 關閉時的最後一張截圖")
try! png(.systemRed).write(to: shots.appendingPathComponent("not-a-shot.png")); spin(0.3)
check(ingested == 1, "一般圖片不當成截圖")
// 模擬 macOS：先寫隱藏檔再改名，標記稍後才加上
let hidden = shots.appendingPathComponent(".截圖.png"), final = shots.appendingPathComponent("截圖 2026-12-26 晚上7.30.00.png")
let bytes = png(.systemBlue)
try! bytes.write(to: hidden); try! FileManager.default.moveItem(at: hidden, to: final)
DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { mark(final) }
spin(2)
check(ingested == 2 && store.latestScreenshot?.text == final.lastPathComponent, "收進新截圖")
let half = shots.appendingPathComponent("half.png")
try! bytes.prefix(bytes.count / 2).write(to: half); mark(half); spin(0.2)
check(ingested == 2, "寫到一半的檔案不收")
try? FileManager.default.removeItem(at: final)
let first = store.latestScreenshot!
check(store.write(first, to: pb) && pb.data(forType: .png) == bytes, "原檔刪掉後仍可貼上，內容完全一致")
check(NSImage(pasteboard: pb) != nil && pb.canReadItem(withDataConformingToTypes: ["public.image"]), "其他 App 讀得到圖片")
mon.poll()
check(store.items[0].kind == .screenshot, "截圖再被複製仍標記為截圖")
let greenShot = store.items.first { $0.kind == .screenshot && $0.id != store.latestScreenshot!.id }!
store.moveToTop(greenShot)
check(store.items[0].id == greenShot.id && store.latestScreenshot!.id != greenShot.id, "貼過舊截圖後，最新截圖仍正確")

// 讀不到資料夾時要說出來，恢復後要能繼續
let locked = tmp.appendingPathComponent("locked")
try! FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0])
watcher.watch(locked)
check(watcher.blocked, "讀不到資料夾時會標記")
try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
watcher.watch(locked); check(!watcher.blocked, "權限恢復後可重新監看")
let before = ingested, late = locked.appendingPathComponent("late.png")
try! png(.systemTeal).write(to: late); mark(late); spin(0.8)
check(ingested == before + 1, "恢復後收得到新截圖")

// 儲存
store.flush()
let again = ClipStore(dir: data, limit: 200)
check(again.items == store.items, "重開後歷史還在")
let mode = (try! FileManager.default.attributesOfItem(atPath: data.path)[.posixPermissions] as! NSNumber).intValue
check(mode == 0o700, "歷史資料夾只有自己能讀")

// 面板操作
let model = HistoryModel(store: store)
var picked: ClipItem?
model.onPick = { picked = $0 }
let panel = HistoryPanel(model: model)
func key(_ code: UInt16, _ f: NSEvent.ModifierFlags = []) -> Bool {
    panel.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0,
                                  context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
}
model.reset()
check(model.selected == store.items[0], "開啟時選第一筆")
_ = key(125); _ = key(36); check(picked == store.items[1], "↓ 再按 Return")
_ = key(20, .command); check(picked == store.items[2], "⌘3 直接貼")
check(!key(0), "一般字母交給搜尋框")
model.query = "example"; check(model.visible.count == 1 && model.selected?.text?.contains("example") == true, "搜尋")
model.reset(); _ = key(48); check(model.filter == .screenshots && model.visible.allSatisfy { $0.kind == .screenshot }, "Tab 切到截圖")
model.reset()
let n = store.items.count, victim = store.items[0]
model.selectFirst(); _ = key(51, .command)
check(store.items.count == n - 1 && !FileManager.default.fileExists(atPath: store.blobURL(victim).path), "⌘⌫ 刪除並清掉檔案")
store.limit = 2; check(store.items.count == 2, "超過上限會移除最舊的")
store.limit = 200

// 畫面（只放示範內容）
store.clear()
check(store.items.isEmpty && (try! FileManager.default.contentsOfDirectory(atPath: data.path)).allSatisfy { !$0.hasSuffix(".png") }, "清除歷史會刪掉所有圖片")
func render(_ v: NSView, _ size: NSSize, _ name: String) {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    w.contentView = v; v.frame.size = size; spin(0.6); v.layoutSubtreeIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: tmp.appendingPathComponent(name))
}
store.addText("下週一下午三點開會，記得帶報告和投影片。\n地點：會議室 B", rtf: nil, html: nil, app: "備忘錄")
store.addText("https://developer.apple.com/documentation/appkit", rtf: nil, html: nil, app: "Safari")
store.addFiles(["/tmp/報告.pdf", "/tmp/圖表.png"], app: "Finder")
store.addImage(png: png(.systemOrange), kind: .image, app: "Safari")
store.addImage(png: png(.systemIndigo), kind: .screenshot, app: nil, name: "截圖.png")
model.reset()
let bg = Color(nsColor: .windowBackgroundColor)
render(NSHostingView(rootView: HistoryView(model: model).background(bg)), NSSize(width: 800, height: 500), "history.png")
render(NSHostingView(rootView: SettingsView(model: SettingsModel(store: store)).background(bg)), NSSize(width: 520, height: 590), "settings.png")
pb.releaseGlobally()
print(failures == 0 ? "全部通過" : "\(failures) 項失敗")
exit(failures == 0 ? 0 : 1)
