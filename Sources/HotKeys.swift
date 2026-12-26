import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt // NSEvent.ModifierFlags

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    init(_ keyCode: Int, _ flags: NSEvent.ModifierFlags) {
        self.keyCode = UInt32(keyCode)
        modifiers = flags.intersection([.command, .option, .control, .shift]).rawValue
    }

    var carbon: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        return UInt32(m)
    }

    var label: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + (Self.names[Int(keyCode)] ?? "鍵\(keyCode)")
    }

    // 用固定對照表，切到注音輸入法時才不會顯示成注音符號
    private static let names: [Int: String] = {
        var d: [Int: String] = [
            kVK_Space: "空白鍵", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_ANSI_Grave: "`", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\",
            kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
            kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
        ]
        let letters = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
                       kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
                       kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
                       kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z]
        for (code, ch) in zip(letters, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") { d[code] = String(ch) }
        let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
                      kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, code) in digits.enumerated() { d[code] = "\(i)" }
        let fs = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        for (i, code) in fs.enumerated() { d[code] = "F\(i + 1)" }
        return d
    }()
}

enum HotKeyAction: UInt32, CaseIterable {
    case history = 1, pasteScreenshot = 2

    var title: String { self == .history ? "叫出剪貼簿歷史" : "貼上最新截圖" }
    var defaultCombo: KeyCombo {
        self == .history ? KeyCombo(kVK_ANSI_V, .option) : KeyCombo(kVK_ANSI_V, [.option, .shift])
    }
    var defaultsKey: String { "hotkey.\(rawValue)" }
}

/// 用系統的 RegisterEventHotKey，不需要任何權限，也不會讀到其他按鍵。
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()
    @Published private(set) var combos: [HotKeyAction: KeyCombo] = [:]
    @Published private(set) var failed: Set<HotKeyAction> = []
    var handler: ((HotKeyAction) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    private init() {
        for a in HotKeyAction.allCases {
            let saved = UserDefaults.standard.data(forKey: a.defaultsKey)
                .flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) }
            combos[a] = saved ?? a.defaultCombo
        }
    }

    func label(_ a: HotKeyAction) -> String { combos[a]?.label ?? "" }

    /// 回傳 false 代表另一個功能已經用了這組按鍵
    func set(_ combo: KeyCombo, for action: HotKeyAction) -> Bool {
        if combos.contains(where: { $0.key != action && $0.value == combo }) { return false }
        combos[action] = combo
        UserDefaults.standard.set(try? JSONEncoder().encode(combo), forKey: action.defaultsKey)
        return true
    }

    func register() {
        unregister()
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                if let a = HotKeyAction(rawValue: id.id) {
                    DispatchQueue.main.async { HotKeyCenter.shared.handler?(a) }
                }
                return noErr
            }, 1, &spec, nil, nil)
        }
        var bad: Set<HotKeyAction> = []
        for (action, combo) in combos {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x434C_5053), id: action.rawValue)
            if RegisterEventHotKey(combo.keyCode, combo.carbon, id, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref = ref { refs.append(ref) } else { bad.insert(action) }
        }
        failed = bad
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }
}
