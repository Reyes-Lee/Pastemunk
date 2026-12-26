import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class SettingsModel: ObservableObject {
    @Published var folder: URL? = ScreenshotPrefs.folder
    @Published var thumbnail = ScreenshotPrefs.showsThumbnail
    @Published var trusted = Paster.trusted
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var message: String?
    @Published var blocked = false
    let store: ClipStore
    var onFolderChange: (() -> Void)?

    init(store: ClipStore) { self.store = store }

    func refresh() {
        folder = ScreenshotPrefs.folder
        thumbnail = ScreenshotPrefs.showsThumbnail
        trusted = Paster.trusted
        login = SMAppService.mainApp.status == .enabled
    }

    func setFolder(_ url: URL?) {
        do {
            try ScreenshotPrefs.setFolder(url)
            message = nil
        } catch { message = "無法使用這個資料夾：\(error.localizedDescription)" }
        refresh()
        onFolderChange?()
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "存在這裡"
        if p.runModal() == .OK, let u = p.url { setFolder(u) }
    }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            message = nil
        } catch { message = "無法變更登入時開啟：\(error.localizedDescription)" }
        refresh()
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var keys = HotKeyCenter.shared
    @State private var limit: Int
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(model: SettingsModel) {
        self.model = model
        _limit = State(initialValue: model.store.limit)
    }

    var body: some View {
        Form {
            Section("截圖") {
                LabeledContent("存放位置") {
                    Text(model.folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "桌面（系統預設，尚未收進歷史）")
                        .foregroundStyle(model.folder == nil ? .orange : .secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                HStack {
                    if model.folder?.path != ScreenshotPrefs.recommended.path {
                        Button("存到「圖片／Screenshots」") { model.setFolder(ScreenshotPrefs.recommended) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("選擇其他資料夾…") { model.chooseFolder() }
                    if model.folder != nil { Button("還原系統預設") { model.setFolder(nil) } }
                }
                if model.blocked {
                    HStack {
                        Text("讀不到這個資料夾，新截圖不會收進歷史。請允許 Pastemunk 讀取，或換一個資料夾。")
                            .font(.callout).foregroundStyle(.red)
                        Button("開啟權限…") {
                            NSWorkspace.shared.open(URL(string:
                                "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                        }
                    }
                }
                Toggle(isOn: Binding(get: { !model.thumbnail }, set: {
                    ScreenshotPrefs.showsThumbnail = !$0
                    model.refresh()
                })) {
                    Text("截完立刻存檔")
                    Text("關掉右下角的浮動縮圖。開著縮圖時，要等約 5 秒才存檔、才能貼上。")
                }
            }
            Section("快捷鍵") {
                ForEach(HotKeyAction.allCases, id: \.rawValue) { a in
                    LabeledContent(a.title) { HotKeyRecorder(action: a) }
                    if keys.failed.contains(a) {
                        Text("這組按鍵已被其他程式占用，請換一組。").font(.caption).foregroundStyle(.red)
                    }
                }
            }
            Section("自動貼上") {
                LabeledContent {
                    if model.trusted {
                        Label("已允許", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("開啟權限…") { Paster.requestPermission() }.buttonStyle(.borderedProminent)
                    }
                } label: {
                    Text("輔助使用權限")
                    Text("用來替你按下 ⌘V。沒開也能用，只是選完要自己按 ⌘V。")
                }
            }
            Section("一般") {
                Toggle("登入時自動開啟", isOn: Binding(get: { model.login }, set: { model.setLogin($0) }))
                Picker("保留筆數", selection: $limit) {
                    ForEach([50, 100, 200, 500], id: \.self) { Text("\($0)").tag($0) }
                }
                .onChange(of: limit) {
                    model.store.limit = $0
                    UserDefaults.standard.set($0, forKey: "limit")
                }
            }
            if let m = model.message { Text(m).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 590)
        .onReceive(tick) { _ in if model.trusted != Paster.trusted { model.refresh() } }
    }
}

struct HotKeyRecorder: View {
    let action: HotKeyAction
    @ObservedObject private var keys = HotKeyCenter.shared
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        HStack {
            if let h = hint { Text(h).font(.caption).foregroundStyle(.red) }
            Button(monitor == nil ? keys.label(action) : "請按新的組合鍵…") { monitor == nil ? start() : stop() }
                .frame(minWidth: 90)
        }
        .onDisappear { if monitor != nil { stop() } }
    }

    private func start() {
        hint = nil
        keys.unregister() // 錄製時先停用，否則按現有的組合會直接觸發
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if Int(e.keyCode) == kVK_Escape { stop(); return nil }
            let combo = KeyCombo(Int(e.keyCode), e.modifierFlags)
            if combo.flags.intersection([.command, .option, .control]).isEmpty {
                hint = "要包含 ⌘、⌥ 或 ⌃"
            } else if !keys.set(combo, for: action) {
                hint = "和另一個功能重複"
            } else {
                hint = nil
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        keys.register()
    }
}
