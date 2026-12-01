import SwiftUI
import AppKit

// MARK: - Suzuvchi panel: boshqa ilova faolligicha qoladi (joylash uchun muhim)

final class FloatingPanel: NSPanel {
    var allowKey = true
    var onResignKey: (() -> Void)?

    init(rect: NSRect = NSRect(x: 0, y: 0, width: 400, height: 300), key: Bool = true) {
        allowKey = key
        super.init(contentRect: rect,
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .utilityWindow
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) yo'q") }

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    func setRoot<V: View>(_ view: V) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.translatesAutoresizingMaskIntoConstraints = true
        contentView = host
        let size = host.fittingSize
        setContentSize(size)
    }

    /// Kontent o'lchamiga moslash
    func fit() {
        guard let v = contentView else { return }
        setContentSize(v.fittingSize)
    }
}

enum ScreenGeo {
    /// Sichqoncha turgan ekran
    static var mouseScreen: NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// AX (yuqori-chap) koordinatani AppKit (pastki-chap) ga
    static func flip(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.origin.x, y: h - r.origin.y - r.height, width: r.width, height: r.height)
    }

    static func flipPoint(_ p: CGPoint) -> CGPoint {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: p.x, y: h - p.y)
    }

    static func centerTop(_ size: NSSize, on screen: NSScreen = mouseScreen, fromTop: CGFloat = 0.22) -> NSPoint {
        let f = screen.visibleFrame
        return NSPoint(x: f.midX - size.width / 2, y: f.maxY - f.height * fromTop - size.height)
    }

    static func center(_ size: NSSize, on screen: NSScreen = mouseScreen) -> NSPoint {
        let f = screen.visibleFrame
        return NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
    }
}

// MARK: - Kichik bildirishnomalar (o'ng yuqori burchak)

struct ToastAction {
    let title: String
    let run: () -> Void
}

struct ToastView: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String?
    let actions: [ToastAction]
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color)
                .frame(width: 34, height: 34)
                .overlay(Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.onAccent))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(3)
                }
                if !actions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(actions.enumerated()), id: \.offset) { _, a in
                            Button(a.title) { a.run(); dismiss() }.buttonStyle(GhostButtonStyle())
                        }
                    }.padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 360)
        .glass(14)
        .onTapGesture { if actions.isEmpty { dismiss() } }
    }
}

@MainActor
enum Toast {
    private static var panel: FloatingPanel?
    private static var hideWork: DispatchWorkItem?
    private static var gen = 0

    static func show(_ title: String, _ subtitle: String? = nil, icon: String = "checkmark",
                     color: Color = Theme.brand, actions: [ToastAction] = [], seconds: Double = 2.6) {
        gen += 1
        let p = panel ?? FloatingPanel(key: false)
        panel = p
        p.level = .statusBar
        p.ignoresMouseEvents = false
        p.setRoot(ToastView(icon: icon, color: color, title: title, subtitle: subtitle, actions: actions,
                            dismiss: { Toast.hide() }))
        let screen = ScreenGeo.mouseScreen
        let f = screen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: f.maxX - size.width - 14, y: f.maxY - size.height - 10))
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            p.animator().alphaValue = 1
        }
        hideWork?.cancel()
        let w = DispatchWorkItem { Task { @MainActor in Toast.hide() } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (actions.isEmpty ? seconds : max(seconds, 5)), execute: w)
    }

    static func hide() {
        guard let p = panel, p.isVisible else { return }
        let g = gen
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            p.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in if Toast.gen == g { p.orderOut(nil) } }
        })
    }
}

// MARK: - Panel ichida klaviatura

/// Panel ko'rinib turganda klaviaturani ushlash (↑↓, Enter, Esc, ⌘1–9 ...).
/// Handler true qaytarsa — tugma "yeyiladi".
@MainActor
final class KeyMonitor {
    private var token: Any?

    func start(_ handler: @escaping (NSEvent) -> Bool) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            handler(e) ? nil : e
        }
    }

    func stop() {
        if let t = token { NSEvent.removeMonitor(t) }
        token = nil
    }
}
