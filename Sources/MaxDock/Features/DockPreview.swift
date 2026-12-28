import SwiftUI
import AppKit

// MARK: - Dock belgisiga sichqoncha olib borilganda oynalar ko'rinishi

@MainActor
final class DockPreviewModel: ObservableObject {
    @Published var appName = ""
    @Published var appURL: URL?
    @Published var windows: [WinInfo] = []
    @Published var hovered: CGWindowID?
}

@MainActor
final class DockPreviewController {
    static let shared = DockPreviewController()
    let model = DockPreviewModel()
    private var panel: FloatingPanel?
    private var moveMon: Any?
    private var clickMon: Any?
    private var lastCheck = Date.distantPast
    private var currentPID: pid_t?
    private var hoverWork: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    private var iconFrame: CGRect = .zero   // AppKit koordinatalarida
    private var rootSet = false
    private var trailing: DispatchWorkItem?
    /// Bosilgan (o'ng yoki chap) belgi: sichqoncha boshqa belgiga o'tmaguncha ko'rinish chiqmaydi
    private var suppressed: pid_t?
    @AppStorageCompat("dock.delay") var delay: Double = 0.35

    func start() {
        guard moveMon == nil else { return }
        moveMon = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in
            Task { @MainActor in DockPreviewController.shared.mouseMoved() }
        }
        clickMon = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
            let loc = e.locationInWindow   // global monitor: ekran koordinatasi
            Task { @MainActor in DockPreviewController.shared.clicked(at: loc) }
        }
    }

    func stop() {
        if let m = moveMon { NSEvent.removeMonitor(m) }
        if let m = clickMon { NSEvent.removeMonitor(m) }
        moveMon = nil
        clickMon = nil
        trailing?.cancel(); trailing = nil
        hide()
    }

    private func clicked(at loc: CGPoint) {
        // Panel ichidagi bosish global monitor'ga kelmaydi — demak tashqarida bosildi.
        // Dock belgisi bosilgan bo'lsa (masalan o'ng tugma → "Yopish" menyusi) — shu belgi uchun ko'rinishni to'xtatamiz.
        hoverWork?.cancel()
        if Perms.accessibility, let item = dockItem(at: ScreenGeo.flipPoint(loc)) {
            suppressed = item.pid
        } else if let pid = currentPID {
            suppressed = pid
        }
        hide()
    }

    /// Sichqoncha Dock kontekst menyusi ustidami?
    private func isMenu(at p: CGPoint) -> Bool {
        guard let el = AX.element(at: p), let role: String = AX.attr(el, kAXRoleAttribute) else { return false }
        return role == kAXMenuRole || role == kAXMenuItemRole
    }

    private func nearDock(_ m: CGPoint, _ s: NSScreen) -> Bool {
        let f = s.frame, v = s.visibleFrame
        let bottom = v.minY - f.minY, left = v.minX - f.minX, right = f.maxX - v.maxX
        let reach: CGFloat = 150
        return m.y - f.minY < max(bottom, 4) + reach && bottom >= left && bottom >= right
            || m.x - f.minX < max(left, 4) + reach && left > bottom
            || f.maxX - m.x < max(right, 4) + reach && right > bottom
            || (bottom < 5 && left < 5 && right < 5 && hiddenDockNear(m, f)) // Dock yashiringan
    }

    /// Avtomatik yashirinadigan Dock qaysi chetda bo'lsa — o'sha chetga yaqinlikni tekshiramiz
    private func hiddenDockNear(_ m: CGPoint, _ f: CGRect) -> Bool {
        switch UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") {
        case "left": return m.x - f.minX < 120
        case "right": return f.maxX - m.x < 120
        default: return m.y - f.minY < 120
        }
    }

    private func mouseMoved() {
        let dt = Date().timeIntervalSince(lastCheck)
        guard dt > 0.07 else {
            // Sichqoncha to'xtab qolsa ham oxirgi holat tekshirilsin
            if trailing == nil {
                let w = DispatchWorkItem {
                    Task { @MainActor in
                        let c = DockPreviewController.shared
                        c.trailing = nil
                        c.mouseMoved()
                    }
                }
                trailing = w
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, 0.075 - dt), execute: w)
            }
            return
        }
        trailing?.cancel()
        trailing = nil
        lastCheck = Date()
        let m = NSEvent.mouseLocation
        if let p = panel, p.isVisible, NSMouseInRect(m, p.frame.insetBy(dx: -8, dy: -8), false) {
            hideWork?.cancel()
            return
        }
        // Kontekst menyu ochiq — hech narsa ko'rsatmaymiz
        if suppressed != nil, Perms.accessibility, isMenu(at: ScreenGeo.flipPoint(m)) { return }
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) }), nearDock(m, screen),
              Perms.accessibility else {
            suppressed = nil
            scheduleHide()
            return
        }
        guard let item = dockItem(at: ScreenGeo.flipPoint(m)) else {
            // Belgi va panel orasidagi bo'shliq — darhol yashirmaymiz
            if !NSMouseInRect(m, iconFrame.insetBy(dx: -20, dy: -40), false) { scheduleHide() }
            return
        }
        if item.pid == suppressed { return }
        suppressed = nil
        hideWork?.cancel()
        hoverWork?.cancel()
        if item.pid == currentPID, panel?.isVisible == true { return }
        let w = DispatchWorkItem { Task { @MainActor in DockPreviewController.shared.show(item) } }
        hoverWork = w
        let wait = panel?.isVisible == true ? 0.05 : delay
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w)
    }

    struct DockItem {
        let pid: pid_t
        let name: String
        let url: URL?
        let frame: CGRect   // AppKit
    }

    private func dockItem(at p: CGPoint) -> DockItem? {
        guard let el = AX.element(at: p) else { return nil }
        guard let sub: String = AX.attr(el, kAXSubroleAttribute), sub == "AXApplicationDockItem" else { return nil }
        let url: URL? = AX.attr(el, kAXURLAttribute)
        let title: String = AX.attr(el, kAXTitleAttribute) ?? ""
        let running = NSWorkspace.shared.runningApplications.first { app in
            if let url, let b = app.bundleURL {
                if b.standardizedFileURL.path == url.standardizedFileURL.path { return true }
                // Symlink/firmlink orqali farq qiladigan yo'llar (masalan Safari)
                return b.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path
            }
            return app.localizedName == title
        }
        guard let app = running, let frame = AX.frame(el) else { return nil }
        return DockItem(pid: app.processIdentifier, name: app.localizedName ?? title, url: app.bundleURL,
                        frame: ScreenGeo.flip(frame))
    }

    private func show(_ item: DockItem) {
        if item.pid == suppressed { return }
        // Kutish paytida sichqoncha belgidan ketib qolgan — ko'rinish chiqmaydi
        guard NSMouseInRect(NSEvent.mouseLocation, item.frame.insetBy(dx: -6, dy: -6), false) else { return }
        let wins = WindowList.current(pid: item.pid)
        guard !wins.isEmpty else { hide(); return }
        currentPID = item.pid
        iconFrame = item.frame
        model.appName = item.name
        model.appURL = item.url
        model.windows = wins
        Thumbnails.shared.load(wins, maxSide: 420)
        let p = panel ?? FloatingPanel(key: true)
        panel = p
        if !rootSet {
            p.setRoot(DockPreviewView(model: model, thumbs: Thumbnails.shared))
            rootSet = true
        }
        p.fit()
        position(p, near: item.frame)
        if !p.isVisible {
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.14
                p.animator().alphaValue = 1
            }
        }
    }

    private func position(_ p: NSPanel, near icon: CGRect) {
        let size = p.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(icon) }) ?? ScreenGeo.mouseScreen
        let f = screen.frame
        var o: NSPoint
        if icon.minX - f.minX < 10 && icon.height > icon.width * 0.6 && icon.maxY < f.maxY - 10 && icon.minY > f.minY + 10 && icon.minX < f.minX + 140 {
            o = NSPoint(x: icon.maxX + 8, y: icon.midY - size.height / 2)            // Dock chapda
        } else if f.maxX - icon.maxX < 10 {
            o = NSPoint(x: icon.minX - size.width - 8, y: icon.midY - size.height / 2) // Dock o'ngda
        } else {
            o = NSPoint(x: icon.midX - size.width / 2, y: icon.maxY + 8)             // Dock pastda
        }
        // Avval o'ng/yuqori chegara, oxirida chap/pastki — panel katta bo'lsa ham boshlanishi ekranda qoladi
        o.x = max(min(o.x, f.maxX - size.width - 8), f.minX + 8)
        o.y = max(min(o.y, f.maxY - size.height - 30), f.minY + 8)
        p.setFrameOrigin(o)
    }

    private func scheduleHide() {
        // Sichqoncha Dock'dan ketdi — kutilayotgan ko'rsatish ham bekor (panel hali chiqmagan bo'lsa ham)
        hoverWork?.cancel()
        guard panel?.isVisible == true, hideWork == nil || hideWork?.isCancelled == true else { return }
        let w = DispatchWorkItem { Task { @MainActor in DockPreviewController.shared.hide() } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        hoverWork?.cancel()
        currentPID = nil
        panel?.orderOut(nil)
    }

    func pick(_ w: WinInfo) {
        hide()
        WindowList.focus(w)
    }

    func close(_ w: WinInfo) {
        WindowList.close(w)
        model.windows.removeAll { $0.id == w.id }
        if model.windows.isEmpty { hide() } else if let p = panel { p.fit(); position(p, near: iconFrame) }
    }
}

struct DockPreviewView: View {
    @ObservedObject var model: DockPreviewModel
    @ObservedObject var thumbs: Thumbnails

    /// Karta kengligi ekranga qarab: 6 ta oyna 1440 pt ekranga ham sig'adi
    private var cardWidth: CGFloat {
        let n = CGFloat(max(1, min(model.windows.count, 6)))
        let avail = ScreenGeo.mouseScreen.visibleFrame.width - 16 - 32
        return max(120, min(210, ((avail - 10 * (n - 1)) / n).rounded(.down) - 16))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let u = model.appURL { Image(nsImage: IconCache.icon(u.path)).resizable().frame(width: 22, height: 22) }
                Text(model.appName).font(.system(size: 14, weight: .bold))
                Text(T("\(model.windows.count) ta oyna", model.windows.count == 1 ? "1 window" : "\(model.windows.count) windows", "окон: \(model.windows.count)"))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                if model.windows.count > 6 {
                    Text("+\(model.windows.count - 6)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                        .help(T("Qolganlari Alt-Tab orqali", "The rest are in Alt-Tab", "Остальные — в Alt-Tab"))
                }
            }
            HStack(spacing: 10) {
                ForEach(model.windows.prefix(6)) { w in
                    ZStack(alignment: .topTrailing) {
                        WindowCard(win: w, image: thumbs.image(w.id), selected: model.hovered == w.id, accent: .white, width: cardWidth)
                            .onHover { h in model.hovered = h ? w.id : (model.hovered == w.id ? nil : model.hovered) }
                            .onTapGesture { DockPreviewController.shared.pick(w) }
                        Button { DockPreviewController.shared.close(w) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.7)))
                        }.buttonStyle(.plain).padding(4)
                            .help(T("Oynani yopiş", "Close window", "Закрыть окно"))
                            .accessibilityLabel(T("Oynani yopiş", "Close window", "Закрыть окно"))
                    }
                }
            }
        }
        .padding(16)
        .glass(26)
    }
}
