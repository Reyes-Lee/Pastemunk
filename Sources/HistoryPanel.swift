import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

enum ClipFilter: String, CaseIterable, Identifiable {
    case all = "全部", screenshots = "截圖", images = "圖片", text = "文字", files = "檔案"
    var id: String { rawValue }

    func matches(_ i: ClipItem) -> Bool {
        switch self {
        case .all: return true
        case .screenshots: return i.kind == .screenshot
        case .images: return i.kind == .image
        case .text: return i.kind == .text
        case .files: return i.kind == .files
        }
    }
}

final class HistoryModel: ObservableObject {
    let store: ClipStore
    @Published var query = "" { didSet { selectFirst() } }
    @Published var filter: ClipFilter = .all { didSet { selectFirst() } }
    @Published var selection: UUID?
    /// 只有鍵盤移動時才捲動，滑鼠滑過不捲
    @Published var scrollTarget: UUID?
    @Published var focusTick = 0
    var onPick: ((ClipItem) -> Void)?
    private var bag: AnyCancellable?
    private var lastMouse = NSPoint.zero

    init(store: ClipStore) {
        self.store = store
        bag = store.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    var visible: [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return store.items.filter { item in
            guard filter.matches(item) else { return false }
            if q.isEmpty { return true }
            let hay = [item.text, item.paths?.joined(separator: " "), item.sourceApp].compactMap { $0 }
            return hay.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }
    var selected: ClipItem? { visible.first { $0.id == selection } }

    func reset() {
        query = ""
        filter = .all
        lastMouse = NSEvent.mouseLocation
        focusTick += 1
    }
    func selectFirst() {
        selection = visible.first?.id
        scrollTarget = selection
    }
    func move(_ delta: Int) {
        let v = visible
        guard !v.isEmpty else { return }
        let i = v.firstIndex { $0.id == selection } ?? 0
        selection = v[max(0, min(v.count - 1, i + delta))].id
        scrollTarget = selection
    }
    /// 清單在滑鼠底下捲動也會觸發 hover，所以確認滑鼠真的有動
    func hover(_ item: ClipItem) {
        let m = NSEvent.mouseLocation
        guard m != lastMouse else { return }
        lastMouse = m
        selection = item.id
    }
    func cycleFilter(_ step: Int) {
        let all = ClipFilter.allCases, i = all.firstIndex(of: filter)!
        filter = all[(i + step + all.count) % all.count]
    }
    func deleteSelected() {
        let v = visible
        guard let i = v.firstIndex(where: { $0.id == selection }) else { return }
        let next = i + 1 < v.count ? v[i + 1].id : (i > 0 ? v[i - 1].id : nil)
        store.delete(v[i])
        selection = next
    }
}

struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    @FocusState private var searching: Bool

    var body: some View {
        let items = model.visible
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋剪貼簿歷史", text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 17)).focused($searching)
                Picker("", selection: $model.filter) {
                    ForEach(ClipFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().focusable(false)
            }
            .padding(.horizontal, 16).frame(height: 54)
            Divider()
            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 34)).foregroundStyle(.tertiary)
                    Text(model.store.items.isEmpty ? "還沒有內容，複製文字或截一張圖試試" : "找不到符合的項目")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                    Row(item: item, index: i, selected: item.id == model.selection, store: model.store)
                                        .id(item.id)
                                        .onHover { if $0 { model.hover(item) } }
                                        .onTapGesture { model.onPick?(item) }
                                }
                            }
                            .padding(8)
                        }
                        .onChange(of: model.scrollTarget) { if let id = $0 { proxy.scrollTo(id) } }
                        .onChange(of: model.focusTick) { _ in
                            if let id = items.first?.id { proxy.scrollTo(id, anchor: .top) }
                        }
                    }
                    .frame(width: 340)
                    Divider()
                    Preview(item: model.selected, store: model.store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack(spacing: 16) {
                Text("↩ 或點一下 貼上"); Text("⌘1–9 直接貼"); Text("⇥ 切換分類")
                Text("⌘⌫ 刪除"); Text("esc 關閉")
                Spacer()
                Text("\(items.count) 筆")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).frame(height: 30)
        }
        .onAppear { searching = true }
        .onChange(of: model.focusTick) { _ in searching = true }
    }
}

private struct Row: View {
    let item: ClipItem, index: Int, selected: Bool, store: ClipStore

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 60, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13)).lineLimit(2)
                Text(subtitle).font(.system(size: 11)).lineLimit(1)
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : .secondary)
            }
            Spacer(minLength: 0)
            if index < 9 {
                Text("⌘\(index + 1)").font(.system(size: 11, design: .rounded))
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : .secondary)
            }
        }
        .foregroundColor(selected ? .white : .primary)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var icon: some View {
        if let img = store.thumbnail(item, size: 120) {
            Image(nsImage: img).resizable().scaledToFill()
                .frame(width: 60, height: 42).clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.gray.opacity(0.35)))
        } else {
            Image(systemName: item.kind == .files ? "doc" : item.isImage ? "photo" : "text.alignleft")
                .font(.system(size: 18)).opacity(0.7)
        }
    }

    private var title: String {
        switch item.kind {
        case .text:
            return String((item.text ?? "").prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
        case .screenshot: return "截圖"
        case .image: return "圖片"
        case .files:
            let names = (item.paths ?? []).map { ($0 as NSString).lastPathComponent }
            return names.count > 1 ? "\(names[0]) 等 \(names.count) 個檔案" : names.first ?? "檔案"
        }
    }

    private var subtitle: String {
        var parts = [timeText]
        if let w = item.width, let h = item.height { parts.append("\(w)×\(h)") }
        if let app = item.sourceApp { parts.append(app) }
        return parts.joined(separator: " · ")
    }

    private var timeText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_TW")
        if Calendar.current.isDateInToday(item.date) { f.dateFormat = "HH:mm" }
        else if Calendar.current.isDateInYesterday(item.date) { f.dateFormat = "'昨天' HH:mm" }
        else { f.dateFormat = "M/d HH:mm" }
        return f.string(from: item.date)
    }
}

private struct Preview: View {
    let item: ClipItem?, store: ClipStore

    var body: some View {
        if let item = item {
            if let img = store.thumbnail(item, size: 900) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: CGFloat(item.width ?? 900), maxHeight: CGFloat(item.height ?? 900))
                    .padding(16)
            } else {
                ScrollView {
                    Text(String((item.paths?.joined(separator: "\n") ?? item.text ?? "").prefix(5000)))
                        .font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .topLeading).padding(16)
                }
            }
        }
    }
}

/// 不會搶走目前 App 的焦點，所以選完可以直接貼回原本的位置
final class HistoryPanel: NSPanel, NSWindowDelegate {
    let model: HistoryModel
    private var keyMonitor: Any?

    init(model: HistoryModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        delegate = self

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.masksToBounds = true
        let host = NSHostingView(rootView: HistoryView(model: model))
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(host)
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: bg.topAnchor), host.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            host.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
        ])
        contentView = bg
    }

    override var canBecomeKey: Bool { true }

    func toggle() { isVisible ? close() : open() }

    func open() {
        let f = NSScreen.underMouse.visibleFrame
        setFrameOrigin(NSPoint(x: f.midX - frame.width / 2, y: f.midY - frame.height / 2 + f.height * 0.06))
        model.reset()
        makeKeyAndOrderFront(nil)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self = self, e.window === self else { return e }
                return self.handle(e) ? nil : e
            }
        }
    }

    override func close() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// 回傳 true 代表已處理，不再交給搜尋框
    func handle(_ e: NSEvent) -> Bool {
        // 注音等輸入法還在組字時，方向鍵和 Return 要留給輸入法
        if (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let cmd = e.modifierFlags.contains(.command)
        switch Int(e.keyCode) {
        case kVK_DownArrow: model.move(1)
        case kVK_UpArrow: model.move(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter: if let i = model.selected { model.onPick?(i) }
        case kVK_Escape: close()
        case kVK_Tab: model.cycleFilter(e.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_Delete where cmd: model.deleteSelected()
        default:
            let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                          kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            guard cmd, let n = digits.firstIndex(of: Int(e.keyCode)) else { return false }
            let v = model.visible
            if n < v.count { model.onPick?(v[n]) }
        }
        return true
    }
}
