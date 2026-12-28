import SwiftUI
import AppKit

// MARK: - Oyna joylash

enum SnapLayout: String, CaseIterable {
    case left, right, top, bottom, max, center, tl, tr, bl, br, thirdL, thirdC, thirdR

    /// visibleFrame ichidagi ulush (AppKit koordinatalarida: pastki-chap)
    func rect(in f: CGRect) -> CGRect {
        let w = f.width, h = f.height
        switch self {
        case .left: return CGRect(x: f.minX, y: f.minY, width: w / 2, height: h)
        case .right: return CGRect(x: f.midX, y: f.minY, width: w / 2, height: h)
        case .top: return CGRect(x: f.minX, y: f.midY, width: w, height: h / 2)
        case .bottom: return CGRect(x: f.minX, y: f.minY, width: w, height: h / 2)
        case .max: return f
        case .center:
            let cw = w * 0.62, ch = h * 0.74
            return CGRect(x: f.midX - cw / 2, y: f.midY - ch / 2, width: cw, height: ch)
        case .tl: return CGRect(x: f.minX, y: f.midY, width: w / 2, height: h / 2)
        case .tr: return CGRect(x: f.midX, y: f.midY, width: w / 2, height: h / 2)
        case .bl: return CGRect(x: f.minX, y: f.minY, width: w / 2, height: h / 2)
        case .br: return CGRect(x: f.midX, y: f.minY, width: w / 2, height: h / 2)
        case .thirdL: return CGRect(x: f.minX, y: f.minY, width: w / 3, height: h)
        case .thirdC: return CGRect(x: f.minX + w / 3, y: f.minY, width: w / 3, height: h)
        case .thirdR: return CGRect(x: f.minX + 2 * w / 3, y: f.minY, width: w / 3, height: h)
        }
    }
}

@MainActor
final class SnapController {
    static let shared = SnapController()

    /// Oldingi o'lchamlar (qaytarish uchun)
    private var previous: [CGWindowID: CGRect] = [:]
    @AppStorageCompat("snap.gap") var gap: Double = 0
    @AppStorageCompat("snap.drag") var dragEnabled: Bool = true

    // Sudrash orqali joylash
    private var dragMon: Any?
    private var upMon: Any?
    private var downMon: Any?
    private var dragWindow: AXUIElement?
    private var dragStart: CGPoint?
    private var dragStartSize: CGSize?
    private var dragMoved = false
    private var lastCheck = Date.distantPast
    private var pending: (SnapLayout, NSScreen)?
    private var overlay: NSPanel?

    func apply(_ layout: SnapLayout) {
        guard Perms.accessibility else {
            Toast.show(T("Accessibility ruxsati kerak", "Accessibility permission needed", "Нужно разрешение «Универсальный доступ»"),
                       icon: "lock", color: Module.snap.color,
                       actions: [ToastAction(title: T("Ruxsat beriş", "Grant", "Разрешить")) { Perms.askAccessibility() }])
            return
        }
        guard let win = AX.focusedWindow(), let cur = AX.frame(win) else { return }
        let screen = screenFor(axRect: cur)
        place(win, layout, on: screen, current: cur)
    }

    private func place(_ win: AXUIElement, _ layout: SnapLayout, on screen: NSScreen, current cur: CGRect) {
        if let id = AX.windowID(win), previous[id] == nil || !isSnapped(cur, screen) { previous[id] = cur }
        var r = layout.rect(in: screen.visibleFrame)
        if gap > 0 { r = r.insetBy(dx: gap / 2, dy: gap / 2) }
        AX.setFrame(win, ScreenGeo.flip(r))
    }

    private func isSnapped(_ ax: CGRect, _ screen: NSScreen) -> Bool {
        let f = screen.visibleFrame
        return SnapLayout.allCases.contains { l in
            // Joylashda qo'llangan oraliq (gap) bilan solishtiramiz — aks holda oraliq > 0 bo'lsa "joylangan" deb tanilmaydi
            var lr = l.rect(in: f)
            if gap > 0 { lr = lr.insetBy(dx: gap / 2, dy: gap / 2) }
            let r = ScreenGeo.flip(lr)
            return abs(r.minX - ax.minX) < 3 && abs(r.minY - ax.minY) < 3 && abs(r.width - ax.width) < 3
        }
    }

    func restore() {
        guard Perms.accessibility, let win = AX.focusedWindow(), let id = AX.windowID(win), let r = previous[id] else { return }
        AX.setFrame(win, r)
        previous[id] = nil
    }

    func screenFor(axRect: CGRect) -> NSScreen {
        let r = ScreenGeo.flip(axRect)
        let c = CGPoint(x: r.midX, y: r.midY)
        return NSScreen.screens.first(where: { NSMouseInRect(c, $0.frame, false) })
            ?? NSScreen.screens.max(by: { $0.frame.intersection(r).area < $1.frame.intersection(r).area })
            ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: Sudrab chetga olib borish

    func startDrag() {
        guard dragMon == nil, dragEnabled else { return }
        downMon = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            Task { @MainActor in SnapController.shared.mouseDown() }
        }
        dragMon = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { _ in
            Task { @MainActor in SnapController.shared.mouseDragged() }
        }
        upMon = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            Task { @MainActor in SnapController.shared.mouseUp() }
        }
    }

    func stopDrag() {
        for m in [downMon, dragMon, upMon].compactMap({ $0 }) { NSEvent.removeMonitor(m) }
        downMon = nil; dragMon = nil; upMon = nil
        hideOverlay()
    }

    private func mouseDown() {
        dragWindow = nil
        dragMoved = false
        pending = nil
        guard Perms.accessibility else { return }
        // Sichqoncha ostidagi oyna sarlavhasimi? — oyna joyini eslab qolamiz
        let m = ScreenGeo.flipPoint(NSEvent.mouseLocation)
        if let w = AX.window(at: m), let f = AX.frame(w) {
            // Faqat sarlavha qismi (yuqori 40 px) — matn belgilash bilan adashmaslik uchun
            if f.contains(m) && m.y - f.minY < 40 {
                dragWindow = w
                dragStart = f.origin
                dragStartSize = f.size
            }
        }
    }

    private func mouseDragged() {
        guard let w = dragWindow else { return }
        guard Date().timeIntervalSince(lastCheck) > 0.06 else { return }
        lastCheck = Date()
        // O'lcham o'zgaryapti — bu ko'chirish emas, yuqori chetdan/burchakdan cho'zish: joylamaymiz
        if let s0 = dragStartSize, let f = AX.frame(w), abs(f.width - s0.width) > 2 || abs(f.height - s0.height) > 2 {
            dragWindow = nil
            if pending != nil { pending = nil; hideOverlay() }
            return
        }
        if !dragMoved {
            // Faol oyna haqiqatan siljiyaptimi?
            guard let p = AX.point(w), let s = dragStart, hypot(p.x - s.x, p.y - s.y) > 4 else { return }
            dragMoved = true
        }
        if let (l, screen) = zone(at: NSEvent.mouseLocation) {
            if pending?.0 != l || pending?.1 != screen {
                pending = (l, screen)
                showOverlay(l.rect(in: screen.visibleFrame))
            }
        } else if pending != nil {
            pending = nil
            hideOverlay()
        }
    }

    private func zone(at m: NSPoint) -> (SnapLayout, NSScreen)? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) }) else { return nil }
        let f = screen.frame, e: CGFloat = 6, corner: CGFloat = 60
        var l: SnapLayout?
        // Ikki ekran tutashgan chet — joylash cheti emas (oynani narigi ekranga olib o'tishga xalaqit bermasin)
        func open(_ p: NSPoint) -> Bool { !NSScreen.screens.contains { $0 !== screen && NSMouseInRect(p, $0.frame, false) } }
        let nearL = m.x <= f.minX + e && open(NSPoint(x: f.minX - 2, y: m.y))
        let nearR = m.x >= f.maxX - e && open(NSPoint(x: f.maxX + 2, y: m.y))
        let nearT = m.y >= screen.visibleFrame.maxY - e && open(NSPoint(x: m.x, y: f.maxY + 2))
        let nearB = m.y <= f.minY + e && open(NSPoint(x: m.x, y: f.minY - 2))
        if nearL && m.y > f.maxY - corner - 30 { l = .tl }
        else if nearL && m.y < f.minY + corner { l = .bl }
        else if nearR && m.y > f.maxY - corner - 30 { l = .tr }
        else if nearR && m.y < f.minY + corner { l = .br }
        else if nearL { l = .left }
        else if nearR { l = .right }
        else if nearT { l = .max }
        else if nearB && m.x > f.midX - 150 && m.x < f.midX + 150 { l = .thirdC }
        return l.map { ($0, screen) }
    }

    private func mouseUp() {
        defer { dragWindow = nil; dragMoved = false; pending = nil; hideOverlay() }
        guard dragMoved, let w = dragWindow, let (l, screen) = zone(at: NSEvent.mouseLocation) else { return }
        let cur = AX.frame(w) ?? .zero
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Task { @MainActor in SnapController.shared.place(w, l, on: screen, current: cur) }
        }
    }

    private func showOverlay(_ r: CGRect) {
        let p = overlay ?? {
            let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = .floating
            p.isOpaque = false
            p.backgroundColor = .clear
            p.ignoresMouseEvents = true
            p.hasShadow = false
            p.collectionBehavior = [.canJoinAllSpaces, .transient]
            let v = NSHostingView(rootView: SnapOverlayView())
            p.contentView = v
            return p
        }()
        overlay = p
        p.setFrame(r.insetBy(dx: 6, dy: 6), display: true)
        if !p.isVisible {
            p.alphaValue = 0
            p.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.12
            p.animator().alphaValue = 1
        }
    }

    private func hideOverlay() {
        overlay?.orderOut(nil)
    }
}

struct SnapOverlayView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Theme.green.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.green, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
    }
}

extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// UserDefaults'ga bog'langan oddiy xususiyat (SwiftUI'siz klasslar uchun)
@propertyWrapper
struct AppStorageCompat<V> {
    let key: String
    let def: V
    init(wrappedValue: V, _ key: String) {
        self.key = key
        self.def = wrappedValue
    }
    var wrappedValue: V {
        get { UserDefaults.standard.object(forKey: key) as? V ?? def }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
