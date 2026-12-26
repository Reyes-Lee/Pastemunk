import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private var store: ClipStore!
    private var monitor: PasteboardMonitor!
    private var watcher: ScreenshotWatcher!
    private var panel: HistoryPanel!
    private var settings: SettingsModel!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var askedPermission = false

    func applicationDidFinishLaunching(_ note: Notification) {
        // 重複開啟時交給已經在跑的那一個
        let me = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != me }) {
            other.activate(options: [])
            NSApp.terminate(nil)
            return
        }

        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let limit = defaults.integer(forKey: "limit")
        store = ClipStore(dir: support.appendingPathComponent("Pastemunk"), limit: limit > 0 ? limit : 200)
        monitor = PasteboardMonitor(pb: .general, store: store)
        monitor.start()
        watcher = ScreenshotWatcher(store: store)
        watcher.onIngest = { [defaults] in defaults.set($0, forKey: "lastScreenshot") }
        watchFolder()
        // 使用者也可能從 ⌘⇧5 改存放位置，定期跟上
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.watcher.blocked || ScreenshotPrefs.folder?.path != self.watcher.folder?.path { self.watchFolder() }
        }

        let model = HistoryModel(store: store)
        model.onPick = { [weak self] in self?.paste($0) }
        panel = HistoryPanel(model: model)
        settings = SettingsModel(store: store)
        settings.blocked = watcher.blocked
        settings.onFolderChange = { [weak self] in self?.watchFolder() }

        HotKeyCenter.shared.handler = { [weak self] action in
            switch action {
            case .history: self?.panel.toggle()
            case .pasteScreenshot: self?.pasteLatestScreenshot()
            }
        }
        HotKeyCenter.shared.register()
        setUpMenus()

        if !defaults.bool(forKey: "launchedBefore") {
            defaults.set(true, forKey: "launchedBefore")
            openSettings()
        }
    }

    func applicationWillTerminate(_ note: Notification) { store?.flush() }

    /// 再次點 App 圖示時打開設定（選單列圖示可能被瀏海擋住）
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    private func watchFolder() {
        watcher.watch(ScreenshotPrefs.folder,
                      since: defaults.object(forKey: "lastScreenshot") as? Date ?? .distantPast)
        if settings?.blocked != watcher.blocked { settings?.blocked = watcher.blocked }
    }

    // MARK: 貼上

    private func paste(_ item: ClipItem) {
        panel.close()
        guard store.write(item, to: .general) else {
            Toast.show("這個項目的檔案已經不在了")
            return
        }
        monitor.ignoreCurrent()
        store.moveToTop(item)
        if Paster.trusted {
            // 等面板關閉、焦點回到原本的 App
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Paster.sendCommandV() }
        } else {
            Toast.show("已複製，請按 ⌘V 貼上\n允許「輔助使用」後就會自動貼上", seconds: 3.5)
            if !askedPermission { askedPermission = true; Paster.requestPermission() }
        }
    }

    @objc private func pasteLatestScreenshot() {
        guard let shot = store.latestScreenshot else {
            Toast.show(watcher.blocked ? "Pastemunk 讀不到截圖資料夾，請到設定查看" : ScreenshotPrefs.folder == nil ? "請先在 Pastemunk 設定裡選擇截圖存放位置" : "還沒有截圖")
            return
        }
        paste(shot)
    }

    // MARK: 選單

    private func setUpMenus() {
        // 沒有主選單的話，搜尋框裡的 ⌘A / ⌘C / ⌘V 不會動作
        let main = NSMenu(), editItem = NSMenuItem(), edit = NSMenu(title: "編輯")
        edit.addItem(withTitle: "還原", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "剪下", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷貝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "貼上", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "關閉視窗", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateIcon() {
        let img = NSImage(systemSymbolName: "paperclip", accessibilityDescription: "Pastemunk")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.appearsDisabled = monitor.paused
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ sel: Selector) {
            menu.addItem(withTitle: title, action: sel, keyEquivalent: "").target = self
        }
        let keys = HotKeyCenter.shared
        add("剪貼簿歷史　\(keys.label(.history))", #selector(showHistory))
        add("貼上最新截圖　\(keys.label(.pasteScreenshot))", #selector(pasteLatestScreenshot))
        menu.addItem(.separator())
        if watcher.blocked { add("⚠️ 讀不到截圖資料夾…", #selector(openSettings)) }
        else if ScreenshotPrefs.folder != nil { add("打開截圖資料夾", #selector(openFolder)) }
        else { add("⚠️ 尚未設定截圖存放位置…", #selector(openSettings)) }
        add(monitor.paused ? "繼續記錄剪貼簿" : "暫停記錄剪貼簿", #selector(togglePause))
        add("清除歷史…", #selector(clearHistory))
        menu.addItem(.separator())
        add("設定…", #selector(openSettings))
        menu.addItem(withTitle: "結束 Pastemunk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func showHistory() { DispatchQueue.main.async { self.panel.open() } }
    @objc private func openFolder() { if let f = ScreenshotPrefs.folder { NSWorkspace.shared.open(f) } }
    @objc private func togglePause() { monitor.paused.toggle(); updateIcon() }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "要清除全部 \(store.items.count) 筆歷史嗎？"
        a.informativeText = "清除後無法復原。截圖資料夾裡的原始檔案不會被刪除。"
        a.addButton(withTitle: "清除")
        a.addButton(withTitle: "取消")
        a.buttons[0].hasDestructiveAction = true
        if a.runModal() == .alertFirstButtonReturn { store.clear() }
    }

    @objc private func openSettings() {
        settings.refresh()
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settings)))
            w.title = "Pastemunk 設定"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// 關掉就釋放，不讓設定頁的計時器一直在背景跑
    func windowWillClose(_ note: Notification) {
        if note.object as? NSWindow === settingsWindow { settingsWindow = nil }
    }
}
