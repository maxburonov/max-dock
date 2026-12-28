import SwiftUI
import AppKit
import Carbon.HIToolbox

// MARK: - Alt-Tab: barcha oynalar rasm bilan

@MainActor
final class AltTabModel: ObservableObject {
    @Published var windows: [WinInfo] = []
    @Published var selected = 0
}

@MainActor
final class AltTabController {
    static let shared = AltTabController()
    let model = AltTabModel()
    private var panel: FloatingPanel?
    private var poll: Timer?
    private var visible = false
    private var hold: NSEvent.ModifierFlags = .option
    /// Modifikatorsiz ochilgan (menyudan yoki F-tugma bilan): qo'yib yuborishni kutmaydi, Enter/bosish bilan tanlanadi
    private var sticky = false

    /// ⌥Tab / ⌥⇧Tab. `sticky` — sichqoncha bilan ochilganda (hech qanday tugma ushlab turilmagan)
    func step(_ dir: Int, sticky wantSticky: Bool = false) {
        guard Perms.accessibility || Perms.screen else {
            Toast.show(T("Ruxsat kerak", "Permission needed", "Нужно разрешение"),
                       T("Accessibility va Screen Recording ruxsatlarini bering", "Grant Accessibility and Screen Recording",
                         "Разрешите «Универсальный доступ» и «Запись экрана»"),
                       icon: "lock", color: Module.altTab.color,
                       actions: [ToastAction(title: T("Oçiş", "Open", "Открыть")) { SettingsWindow.show(.general) }])
            return
        }
        if !visible {
            // Qaysi tugma bilan ochilgan bo'lsa — o'shaning modifikatori kuzatiladi
            let m = (dir > 0 ? HK.altTab : HK.altTabBack).key?.mods ?? Hotkey.opt
            var f: NSEvent.ModifierFlags = []
            if m & Hotkey.opt != 0 { f.insert(.option) }
            if m & Hotkey.cmd != 0 { f.insert(.command) }
            if m & Hotkey.ctrl != 0 { f.insert(.control) }
            // Ushlab turiladigan modifikator yo'q (F-tugma, faqat ⇧) yoki menyudan bosilgan — oyna o'zi yopilib ketmasin
            sticky = wantSticky || f.isEmpty
            hold = sticky ? [] : f
            open()
            guard visible else { return }
            // Birinchi bosish — ikkinchi oynaga (oldingi faol oyna)
            model.selected = model.windows.count > 1 ? (dir > 0 ? 1 : model.windows.count - 1) : 0
        } else if !model.windows.isEmpty {
            model.selected = (model.selected + dir + model.windows.count) % model.windows.count
        }
    }

    private func open() {
        let wins = WindowList.current()
        guard !wins.isEmpty else { return }
        model.windows = wins
        Thumbnails.shared.load(wins, maxSide: 360)
        let p = panel ?? FloatingPanel(key: false)
        panel = p
        p.setRoot(AltTabView(model: model, thumbs: Thumbnails.shared, prefix: AltTabController.glyphs(hold), sticky: sticky,
                             pick: { [weak self] i in self?.commit(i) }))
        p.fit()
        p.setFrameOrigin(ScreenGeo.center(p.frame.size))
        p.orderFrontRegardless()
        visible = true
        registerTempKeys()
        // ⌥ qo'yib yuborilganini kuzatamiz (ruxsat talab qilmaydi)
        poll?.invalidate()
        poll = nil
        guard !sticky else { return }
        let t = Timer(timeInterval: 0.03, repeats: true) { _ in
            Task { @MainActor in AltTabController.shared.checkModifier() }
        }
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func checkModifier() {
        guard visible, !sticky else { return }
        // Birikmadagi istalgan modifikator qo'yib yuborilsa — tanlov tasdiqlanadi
        if !NSEvent.modifierFlags.contains(hold) { commit(model.selected) }
    }

    static func glyphs(_ f: NSEvent.ModifierFlags) -> String {
        var s = ""
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.command) { s += "⌘" }
        return s
    }

    private func registerTempKeys() {
        let o = Hotkey.carbonMods(hold)
        HotkeyCenter.shared.register("tmp.esc", Hotkey(kVK_Escape, o)) { AltTabController.shared.cancel() }
        HotkeyCenter.shared.register("tmp.left", Hotkey(kVK_LeftArrow, o)) { AltTabController.shared.step(-1) }
        HotkeyCenter.shared.register("tmp.right", Hotkey(kVK_RightArrow, o)) { AltTabController.shared.step(1) }
        HotkeyCenter.shared.register("tmp.w", Hotkey(kVK_ANSI_W, o)) { AltTabController.shared.closeSelected() }
        HotkeyCenter.shared.register("tmp.m", Hotkey(kVK_ANSI_M, o)) { AltTabController.shared.minimizeSelected() }
        if sticky {
            HotkeyCenter.shared.register("tmp.ret", Hotkey(kVK_Return, 0)) { let c = AltTabController.shared; c.commit(c.model.selected) }
            HotkeyCenter.shared.register("tmp.tab", Hotkey(kVK_Tab, 0)) { AltTabController.shared.step(1) }
        }
    }

    private func teardown() {
        poll?.invalidate()
        poll = nil
        visible = false
        HotkeyCenter.shared.unregisterAll(prefix: "tmp.")
        panel?.orderOut(nil)
    }

    func cancel() { teardown() }

    func commit(_ i: Int) {
        let wins = model.windows
        teardown()
        guard wins.indices.contains(i) else { return }
        WindowList.focus(wins[i])
    }

    private func closeSelected() {
        guard model.windows.indices.contains(model.selected) else { return }
        let w = model.windows[model.selected]
        WindowList.close(w)
        model.windows.remove(at: model.selected)
        if model.windows.isEmpty { teardown(); return }
        model.selected = min(model.selected, model.windows.count - 1)
        refit()
    }

    private func minimizeSelected() {
        guard model.windows.indices.contains(model.selected) else { return }
        WindowList.minimize(model.windows[model.selected])
        model.selected = (model.selected + 1) % model.windows.count
    }

    private func refit() {
        guard let p = panel else { return }
        p.fit()
        p.setFrameOrigin(ScreenGeo.center(p.frame.size))
    }
}

struct AltTabView: View {
    @ObservedObject var model: AltTabModel
    @ObservedObject var thumbs: Thumbnails
    /// Ushlab turiladigan modifikator belgisi ("⌥"); sticky rejimda bo'sh
    var prefix = "⌥"
    var sticky = false
    let pick: (Int) -> Void

    private var grid: some View {
        let cols = AltTabView.columns(model.windows.count)
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(196), spacing: 10), count: cols), spacing: 10) {
            ForEach(Array(model.windows.enumerated()), id: \.element.id) { i, w in
                WindowCard(win: w, image: thumbs.image(w.id), selected: i == model.selected, accent: .white)
                    .onTapGesture { pick(i) }
            }
        }
    }

    /// Ekranga sig'adigan ustunlar soni (eng ko'pi 6)
    static func columns(_ count: Int) -> Int {
        let w = ScreenGeo.mouseScreen.visibleFrame.width
        return max(1, min(count, 6, Int((w - 60) / 206)))
    }

    /// Ekranga sig'adigan qatorlar soni
    static var rowsFit: Int {
        let h = ScreenGeo.mouseScreen.visibleFrame.height
        return max(1, Int((h * 0.86 - 90) / 180))
    }

    var body: some View {
        let cols = AltTabView.columns(model.windows.count)
        let rows = AltTabView.rowsFit
        VStack(spacing: 12) {
            if model.windows.count > cols * rows {
                // Oynalar juda ko'p — panel ekrandan chiqib ketmaydi, tanlangan kartaga o'zi aylanadi
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) { grid }
                        .frame(width: CGFloat(cols) * 206 - 10, height: CGFloat(rows) * 180 - 10)
                        .onChange(of: model.selected) { i in
                            if model.windows.indices.contains(i) { proxy.scrollTo(model.windows[i].id, anchor: .center) }
                        }
                }
            } else {
                grid
            }
            HStack(spacing: 10) {
                if sticky {
                    Kbd(text: "⇥ ← →"); Text(T("tanlaş", "choose", "выбор")).foregroundStyle(Theme.muted)
                    Kbd(text: "↩"); Text(T("oçiş", "switch", "перейти")).foregroundStyle(Theme.muted)
                } else {
                    if let k = HK.altTab.key?.display { Kbd(text: k); Text(T("keyingi", "next", "далее")).foregroundStyle(Theme.muted) }
                    if let k = HK.altTabBack.key?.display { Kbd(text: k); Text(T("oldingi", "previous", "назад")).foregroundStyle(Theme.muted) }
                }
                Kbd(text: prefix + "W"); Text(T("yopiş", "close", "закрыть")).foregroundStyle(Theme.muted)
                Kbd(text: prefix + "M"); Text(T("yiğiş", "minimize", "свернуть")).foregroundStyle(Theme.muted)
                Kbd(text: prefix + "⎋"); Text(T("bekor", "cancel", "отмена")).foregroundStyle(Theme.muted)
            }.font(.system(size: 11))
        }
        .padding(18)
        .glass(30)
    }
}

struct WindowCard: View {
    let win: WinInfo
    let image: NSImage?
    let selected: Bool
    let accent: Color
    var width: CGFloat = 180

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25))
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else if let u = win.bundleURL {
                    Image(nsImage: IconCache.icon(u.path)).resizable().frame(width: 56, height: 56).opacity(0.9)
                }
                if win.minimized {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 11, weight: .bold))
                        .padding(5).background(Circle().fill(Color.black.opacity(0.6)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(6)
                }
            }
            .frame(width: width, height: width * 0.62)
            HStack(spacing: 6) {
                if let u = win.bundleURL {
                    Image(nsImage: IconCache.icon(u.path)).resizable().frame(width: 18, height: 18)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(win.appName).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if !win.title.isEmpty {
                        Text(win.title).font(.system(size: 10.5)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(selected ? accent.opacity(0.16) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(selected ? accent.opacity(0.75) : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}
