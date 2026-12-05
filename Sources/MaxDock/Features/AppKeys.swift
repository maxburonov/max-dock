import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Ilovaga tugma: ⌥L → Logic Pro

struct AppBinding: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var key: String?      // Hotkey.storage

    var hotkey: Hotkey? {
        get { key.flatMap(Hotkey.init(storage:)) }
        set { key = newValue?.storage }
    }
    var name: String { (path as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }
}

@MainActor
final class AppKeysStore: ObservableObject {
    static let shared = AppKeysStore()
    @Published var bindings: [AppBinding] = [] { didSet { save(); onChange?() } }
    var onChange: (() -> Void)?
    private var url: URL { Paths.support.appendingPathComponent("app-keys.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let b = try? JSONDecoder().decode([AppBinding].self, from: d) { bindings = b }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(bindings) { try? d.write(to: url, options: .atomic) }
    }

    func register() {
        HotkeyCenter.shared.unregisterAll(prefix: "app.")
        guard maxLicensed() else { return }
        guard Module.appKeys.isOn else { return }
        for b in bindings {
            let path = b.path
            HotkeyCenter.shared.register("app.\(b.id.uuidString)", b.hotkey) { AppKeysStore.launch(path) }
        }
    }

    /// Ochiq va oldinda bo'lsa — yashiradi; aks holda oldinga chiqaradi yoki ochadi
    static func launch(_ path: String) {
        let url = URL(fileURLWithPath: path)
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path }
        if let app = running {
            if app.isActive { app.hide() } else {
                app.unhide()
                app.activate(options: [.activateIgnoringOtherApps])
            }
        } else {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

struct AppKeysSettings: View {
    @ObservedObject var store = AppKeysStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($store.bindings) { $b in
                HStack(spacing: 10) {
                    Image(nsImage: IconCache.icon(b.path)).resizable().frame(width: 26, height: 26)
                    Text(b.name).font(.system(size: 13.5))
                    Spacer()
                    HotkeyRecorder(key: Binding(get: { b.hotkey }, set: { b.hotkey = $0 }))
                    Button { let id = b.id; DispatchQueue.main.async { store.bindings.removeAll { $0.id == id } } } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                }
                .card(9)
            }
            Button(T("＋ Ilova qöşiş", "＋ Add app", "＋ Добавить приложение")) {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.application]
                p.directoryURL = URL(fileURLWithPath: "/Applications")
                p.allowsMultipleSelection = true
                NSApp.activate(ignoringOtherApps: true)
                guard p.runModal() == .OK else { return }
                for u in p.urls where !store.bindings.contains(where: { $0.path == u.path }) {
                    store.bindings.append(AppBinding(path: u.path, key: nil))
                }
            }.buttonStyle(GhostButtonStyle())
            Text(T("Ilova oldinda bölsa, şu tugma uni yaşiradi.", "If the app is already in front, the key hides it.",
                   "Если приложение уже впереди — клавиша скрывает его."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - Tugma yozib olish

struct HotkeyRecorder: View {
    @Binding var key: Hotkey?
    @State var recording = false
    @State var monitor: Any?
    var color: Color = Theme.brand

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? T("Tugmalarni bosing…", "Press keys…", "Нажмите клавиши…")
                     : (key?.display ?? T("Örnatiş", "Set", "Задать")))
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .frame(minWidth: 90)
                    .background(RoundedRectangle(cornerRadius: 8).fill(recording ? color.opacity(0.25) : color.opacity(key == nil ? 0.04 : 0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(recording ? 1 : 0.6)))
            }.buttonStyle(.plain)
            if key != nil && !recording {
                Button { key = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain).help(T("Öçiriş", "Clear", "Очистить"))
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotkeyCenter.shared.suspend(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }               // Esc — bekor
            if let hk = Hotkey.from(event: e) {
                key = hk
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if recording {
            recording = false
            HotkeyCenter.shared.suspend(false)
            AppController.shared.applyHotkeys()
        }
    }
}
