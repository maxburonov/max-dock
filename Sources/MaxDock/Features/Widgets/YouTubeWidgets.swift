import SwiftUI
import AppKit

// MARK: - Ish stolidagi panel

final class WidgetPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// SwiftUI ichidagi kontent sichqoncha bosishini ushlab oladi, shuning uchun
    /// oynani suriş uchun chap tugma bosilishini o'zimiz olib, oynani sudraymiz
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { performDrag(with: event); return }
        super.sendEvent(event)
    }
}

enum YTSize {
    static func size(_ kind: String) -> NSSize {
        switch kind {
        case "s": return NSSize(width: 158, height: 158)
        case "l": return NSSize(width: 338, height: 354)
        default: return NSSize(width: 338, height: 158)
        }
    }

    static func mask(_ r: CGFloat) -> NSImage {
        let d = r * 2 + 1
        let img = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }
}

// MARK: - Panellarni boshqarish

@MainActor
final class YouTubeWidgets: ObservableObject {
    static let shared = YouTubeWidgets()

    @Published var specs: [YTWidgetSpec] = []
    private var panels: [String: WidgetPanel] = [:]
    private var observers: [String: NSObjectProtocol] = [:]
    private var running = false

    @Published var hidden: Bool = UserDefaults.standard.bool(forKey: "yt.hidden") {
        didSet { UserDefaults.standard.set(hidden, forKey: "yt.hidden") }
    }
    private var screenObs: NSObjectProtocol?

    private init() {
        if let d = UserDefaults.standard.data(forKey: "yt.widgets"),
           let s = try? JSONDecoder().decode([YTWidgetSpec].self, from: d) { specs = s }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(specs) { UserDefaults.standard.set(d, forKey: "yt.widgets") }
    }

    // MARK: Hayot sikli

    func start() {
        guard Module.youtube.isOn else { return }
        running = true
        YouTubeStore.shared.start()
        rebuild()
        if screenObs == nil {
            screenObs = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in YouTubeWidgets.shared.reclamp() }
            }
        }
    }

    /// Ekran o'zgarganda (monitor uzildi, ruxsat o'zgardi) vidjetlarni ko'rinadigan joyga qaytaradi
    private func reclamp() {
        for (_, p) in panels { p.setFrame(clamp(p.frame), display: true) }
    }

    private func clamp(_ r: NSRect) -> NSRect {
        func area(_ s: NSScreen) -> CGFloat { let i = s.visibleFrame.intersection(r); return i.isNull ? 0 : i.width * i.height }
        guard let scr = NSScreen.screens.max(by: { area($0) < area($1) }), area(scr) > 0 else { return defaultFrame(r.size) }
        let vf = scr.visibleFrame
        let x = min(max(r.minX, vf.minX + 8), max(vf.minX + 8, vf.maxX - r.width - 8))
        let y = min(max(r.minY, vf.minY + 8), max(vf.minY + 8, vf.maxY - r.height - 8))
        return NSRect(x: x, y: y, width: r.width, height: r.height)
    }

    func stop() {
        if let o = screenObs { NotificationCenter.default.removeObserver(o); screenObs = nil }
        running = false
        for (id, p) in panels { p.orderOut(nil); p.close(); removeObserver(id) }
        panels = [:]
        YouTubeStore.shared.stop()
    }

    func toggle() {
        guard Module.youtube.isOn else { return }
        hidden.toggle()
        if !running { start() } else { rebuild() }
    }

    // MARK: Spetsifikatsiya o'zgarishlari

    func add(kind: String) {
        guard Module.youtube.isOn else { return }
        let store = YouTubeStore.shared
        // Kichik va o'rta vidjetga hali vidjeti yo'q kanalni beramiz
        let used = Set(specs.compactMap(\.channel))
        let ch = store.channels.first(where: { !used.contains($0.id) })?.id ?? store.channels.first?.id
        specs.append(YTWidgetSpec(id: UUID().uuidString, kind: kind, channel: ch))
        save()
        hidden = false
        if !running { start() } else { rebuild() }
    }

    func remove(_ id: String) {
        specs.removeAll { $0.id == id }
        save()
        rebuild()
    }

    func setKind(_ id: String, _ kind: String) {
        guard let i = specs.firstIndex(where: { $0.id == id }) else { return }
        specs[i].kind = kind
        save()
        if let p = panels[id] {
            let old = p.frame
            let s = YTSize.size(kind)
            p.setFrame(clamp(NSRect(x: old.minX, y: old.maxY - s.height, width: s.width, height: s.height)), display: true)
            p.invalidateShadow()
        }
    }

    func setChannel(_ id: String, _ channel: String) {
        guard let i = specs.firstIndex(where: { $0.id == id }) else { return }
        specs[i].channel = channel
        save()
    }

    func channelRemoved(_ channel: String) {
        for i in specs.indices where specs[i].channel == channel { specs[i].channel = nil }
        save()
    }

    // MARK: Oynalar

    private func removeObserver(_ id: String) {
        if let o = observers[id] { NotificationCenter.default.removeObserver(o) }
        observers[id] = nil
    }

    private func rebuild() {
        guard running else { return }
        let ids = Set(specs.map(\.id))
        for (id, p) in panels where !ids.contains(id) {
            p.orderOut(nil); p.close(); removeObserver(id); panels[id] = nil
        }
        for spec in specs where panels[spec.id] == nil { panels[spec.id] = makePanel(spec) }
        for (_, p) in panels { hidden ? p.orderOut(nil) : p.orderFront(nil) }
    }

    private func makePanel(_ spec: YTWidgetSpec) -> WidgetPanel {
        let size = YTSize.size(spec.kind)
        let panel = WidgetPanel(size: size)
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = YTSize.mask(22)
        let host = NSHostingView(rootView: YTWidgetHost(id: spec.id))
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        effect.autoresizingMask = [.width, .height]
        panel.contentView = effect

        if let s = UserDefaults.standard.string(forKey: "yt.frame.\(spec.id)") {
            var r = NSRectFromString(s)
            r.size = size
            panel.setFrame(clamp(r), display: false)
        } else {
            panel.setFrame(defaultFrame(size), display: false)
        }
        let id = spec.id
        observers[id] = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { n in
            guard let w = n.object as? NSWindow else { return }
            UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: "yt.frame.\(id)")
        }
        return panel
    }

    /// Yangi vidjetni yuqori o'ng burchakdan pastga qarab terib chiqamiz
    private func defaultFrame(_ size: NSSize) -> NSRect {
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var y = vf.maxY - 20 - size.height
        var x = vf.maxX - 20 - size.width
        let taken = panels.values.map(\.frame)
        var tries = 0
        while tries < 40, taken.contains(where: { $0.intersects(NSRect(x: x, y: y, width: size.width, height: size.height).insetBy(dx: -8, dy: -8)) }) {
            y -= size.height + 16
            if y < vf.minY + 20 { y = vf.maxY - 20 - size.height; x -= size.width + 16 }
            tries += 1
        }
        x = max(x, vf.minX + 20)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }
}
