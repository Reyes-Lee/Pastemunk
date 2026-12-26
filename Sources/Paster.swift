import AppKit
import Carbon.HIToolbox
import SwiftUI

enum Paster {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// 等快捷鍵的 ⌥⇧ 放開再送 ⌘V，否則目標 App 可能會收到 ⌥⇧⌘V
    static func sendCommandV(waited: Double = 0) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        if !held.isEmpty && waited < 1.5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { sendCommandV(waited: waited + 0.02) }
            return
        }
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cgSessionEventTap)
        }
    }
}

/// 畫面下方短暫出現的提示
enum Toast {
    private static var panel: NSPanel?
    private static var token = 0

    static func show(_ text: String, seconds: Double = 2.2) {
        panel?.orderOut(nil)
        let host = NSHostingView(rootView: Text(text)
            .font(.system(size: 14, weight: .medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .fixedSize())
        let size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        let f = NSScreen.underMouse.visibleFrame
        p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 90))
        p.orderFrontRegardless()
        panel = p
        token += 1
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if mine == token { panel?.orderOut(nil); panel = nil }
        }
    }
}

extension NSScreen {
    static var underMouse: NSScreen {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main ?? screens[0]
    }
}
