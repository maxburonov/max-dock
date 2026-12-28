import SwiftUI
import AppKit

// MARK: - Yozish paytidagi kichik panel (ekran pastida, markazda)

@MainActor
final class VoiceHUD {
    static let shared = VoiceHUD()
    private var panel: FloatingPanel?
    private var hideWork: DispatchWorkItem?
    private let state = HUDState()
    /// Har ko'rsatishda oshadi: eski yashirish animatsiyasi yangi yozuv panelini yopib qo'ymasin
    private var showGen = 0

    func show() {
        showGen += 1
        hideWork?.cancel()
        state.phase = .listening
        let p = panel ?? FloatingPanel(key: false)
        panel = p
        p.level = .statusBar
        p.ignoresMouseEvents = false
        p.setRoot(VoiceHUDView(engine: VoiceEngine.shared, state: state))
        place(p)
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.15; p.animator().alphaValue = 1 }
    }

    func finishing() { state.phase = .finishing }

    /// "Yozilmoqda…" dan qaytib yana eshitish
    func resume() { state.phase = .listening }

    func hide(after: Double = 0, empty: Bool = false) {
        if empty { state.phase = .empty }
        hideWork?.cancel()
        let g = showGen
        let w = DispatchWorkItem { Task { @MainActor in if self.showGen == g { self.hideNow() } } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
    }

    private func hideNow() {
        guard let p = panel, p.isVisible else { return }
        let g = showGen
        NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.15; p.animator().alphaValue = 0 },
                                             completionHandler: { Task { @MainActor in if self.showGen == g { p.orderOut(nil) } } })
    }

    private func place(_ p: FloatingPanel) {
        let f = ScreenGeo.mouseScreen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 72))
    }

    /// Kontent o'zgarganda (partial uzun bo'lsa) o'lchamni moslash
    func refit() {
        guard let p = panel, p.isVisible else { return }
        p.fit()
        place(p)
    }
}

@MainActor
final class HUDState: ObservableObject {
    enum Phase { case listening, finishing, empty }
    @Published var phase: Phase = .listening
}

struct VoiceHUDView: View {
    @ObservedObject var engine: VoiceEngine
    @ObservedObject var state: HUDState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(state.phase == .listening ? Theme.coral : Theme.sand).frame(width: 34, height: 34)
                    Image(systemName: state.phase == .finishing ? "ellipsis" : "mic.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                }
                Waveform(level: engine.level, active: state.phase == .listening).frame(width: 120, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(sub).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Kbd(text: "⎋")
                    .contentShape(Rectangle())
                    .onTapGesture { engine.cancel() }
                    .help(T("Bekor qiliş (Esc)", "Cancel (Esc)", "Отменить (Esc)"))
                    .accessibilityLabel(T("Bekor qiliş", "Cancel", "Отменить"))
            }
            if engine.liveHUD, !engine.partial.isEmpty || !engine.committed.isEmpty {
                (Text(String(engine.committed.suffix(120))) + Text(engine.committed.isEmpty || engine.partial.isEmpty ? "" : " ") + Text(engine.partial).foregroundColor(Theme.muted))
                    .font(.system(size: 13))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 520)
        .glass(26)
        .onChange(of: engine.partial) { _ in VoiceHUD.shared.refit() }
        .onChange(of: engine.committed) { _ in VoiceHUD.shared.refit() }
    }

    var title: String {
        switch state.phase {
        case .listening: return T("Eşitmoqda…", "Listening…", "Слушаю…")
        case .finishing: return T("Yozilmoqda…", "Finishing…", "Записываю…")
        case .empty: return T("Heç narsa eşitilmadi", "Nothing heard", "Ничего не услышано")
        }
    }

    var sub: String {
        let lang = engine.currentLang.isEmpty ? (engine.modelInfo?.id ?? "") : engine.currentLang
        let t = String(format: "%d:%02d", engine.seconds / 60, engine.seconds % 60)
        // "qo'yib yuborilsa tugaydi" faqat eshitayotganda ma'noli
        guard state.phase == .listening else { return "\(lang) · \(t)" }
        let how = engine.mode == .hold
            ? T("qöyib yuborilsa tugaydi", "release to finish", "отпустите, чтобы закончить")
            : T("yana bosilsa tugaydi", "press again to finish", "нажмите ещё раз, чтобы закончить")
        return "\(lang) · \(t) · \(how)"
    }
}

/// Oddiy to'lqin: 20 ta ustun, daraja bo'yicha
struct Waveform: View {
    let level: Float
    let active: Bool
    @State private var phase = 0.0
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<20, id: \.self) { i in
                    let base = 0.18 + 0.82 * abs(sin(t * 7 + Double(i) * 0.9)) * (0.35 + 0.65 * abs(cos(Double(i) * 0.37 + t * 1.3)))
                    let h = CGFloat(4 + 20 * Double(active ? max(0.08, level) : 0.08) * base)
                    RoundedRectangle(cornerRadius: 1.5).fill(active ? Theme.coral : Theme.sand).frame(width: 3, height: h)
                }
            }.frame(height: 26)
        }
    }
}
