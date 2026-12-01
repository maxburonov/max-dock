import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Ish rejimlari: "Studio" — bitta bosishda

struct WorkMode: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var icon: String = "music.mic"
    var outputUID: String?
    var inputUID: String?
    var sampleRate: Double?
    var quitApps: [String] = []          // bundle ID
    var openApps: [String] = []          // .app yo'li
    var keepAwake = false
    var micMuted: Bool?
    var shortcut: String = ""            // Shortcuts ilovasidagi buyruq (masalan Focus yoqish)
}

@MainActor
final class ModesStore: ObservableObject {
    static let shared = ModesStore()
    @Published var modes: [WorkMode] = [] { didSet { save() } }
    @Published var active: UUID? {
        didSet { UserDefaults.standard.set(active?.uuidString, forKey: "modes.active") }
    }
    private var url: URL { Paths.support.appendingPathComponent("modes.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let m = try? JSONDecoder().decode([WorkMode].self, from: d) {
            modes = m
        } else {
            modes = [
                WorkMode(name: "Studio", icon: "music.mic", keepAwake: true),
                WorkMode(name: T("Montaj", "Editing", "Монтаж"), icon: "film", keepAwake: true),
            ]
        }
        active = UserDefaults.standard.string(forKey: "modes.active").flatMap(UUID.init(uuidString:))
    }

    private func save() {
        if let d = try? JSONEncoder().encode(modes) { try? d.write(to: url, options: .atomic) }
    }

    func activate(_ m: WorkMode) {
        let audio = AudioModel.shared
        audio.refresh()
        if let uid = m.outputUID, let d = audio.devices.first(where: { $0.uid == uid && $0.outputs > 0 }) {
            audio.setOutput(d)
            if let r = m.sampleRate, r > 0 { CA.setSampleRate(d.id, r); audio.refresh() }
        }
        if let uid = m.inputUID, let d = audio.devices.first(where: { $0.uid == uid && $0.inputs > 0 }) { audio.setInput(d) }
        if let mute = m.micMuted { audio.setMic(muted: mute) }
        for id in m.quitApps {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
        }
        for path in m.openApps {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
        }
        if m.keepAwake { AwakeModel.shared.start(until: nil) }
        let sc = m.shortcut.trimmingCharacters(in: .whitespaces)
        if !sc.isEmpty {
            Task.detached { Shell.run("/usr/bin/shortcuts", ["run", sc]) }
        }
        active = m.id
        Toast.show(T("«\(m.name)» rejimi yoqildi", "“\(m.name)” mode on", "Режим «\(m.name)» включён"), nil,
                   icon: m.icon, color: Theme.rose, seconds: 1.6)
    }

    func deactivate() {
        guard let id = active, let m = modes.first(where: { $0.id == id }) else { active = nil; return }
        if m.keepAwake { AwakeModel.shared.stop() }
        active = nil
        Toast.show(T("Rejim o'chirildi", "Mode off", "Режим выключен"), m.name, icon: "slash.circle", color: Theme.rose, seconds: 1.2)
    }
}

struct ModesSettings: View {
    @ObservedObject var store = ModesStore.shared
    @ObservedObject var audio = AudioModel.shared
    @State var editing: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach($store.modes) { $m in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: m.icon).foregroundStyle(Theme.rose).frame(width: 22)
                        TextField(T("Nomi", "Name", "Название"), text: $m.name).textFieldStyle(.plain).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Button(T("Yoqish", "Activate", "Включить")) { store.activate(m) }.buttonStyle(AccentButtonStyle(color: Theme.rose))
                        Button { editing = editing == m.id ? nil : m.id } label: {
                            Image(systemName: editing == m.id ? "chevron.up" : "slider.horizontal.3")
                        }.buttonStyle(GhostButtonStyle())
                    }
                    if editing == m.id { editor($m) }
                }
                .card(12)
            }
            Button(T("＋ Rejim qo'shish", "＋ Add mode", "＋ Добавить режим")) {
                let m = WorkMode(name: T("Yangi rejim", "New mode", "Новый режим"), icon: "star")
                store.modes.append(m)
                editing = m.id
            }.buttonStyle(GhostButtonStyle())
        }
    }

    @ViewBuilder
    func editor(_ m: Binding<WorkMode>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(T("Belgi", "Icon", "Значок"), selection: m.icon) {
                ForEach(["music.mic", "film", "headphones", "briefcase", "gamecontroller", "moon", "star", "cart"], id: \.self) {
                    Image(systemName: $0).tag($0)
                }
            }
            Picker(T("Audio chiqishi", "Output", "Выход"), selection: m.outputUID) {
                Text(T("O'zgartirmaslik", "Don't change", "Не менять")).tag(String?.none)
                ForEach(audio.outputs) { d in Text(d.name).tag(String?.some(d.uid)) }
            }
            Picker("Sample rate", selection: m.sampleRate) {
                Text(T("O'zgartirmaslik", "Don't change", "Не менять")).tag(Double?.none)
                ForEach([44100.0, 48000, 88200, 96000], id: \.self) { r in Text(AudioModel.rateText(r)).tag(Double?.some(r)) }
            }
            Picker(T("Mikrofon", "Input", "Вход"), selection: m.inputUID) {
                Text(T("O'zgartirmaslik", "Don't change", "Не менять")).tag(String?.none)
                ForEach(audio.inputs) { d in Text(d.name).tag(String?.some(d.uid)) }
            }
            Picker(T("Mikrofon holati", "Mic state", "Состояние микрофона"), selection: m.micMuted) {
                Text(T("O'zgartirmaslik", "Don't change", "Не менять")).tag(Bool?.none)
                Text(T("Yoqilgan", "On", "Вкл")).tag(Bool?.some(false))
                Text(T("O'chirilgan", "Muted", "Выкл")).tag(Bool?.some(true))
            }
            Toggle(T("Mac uxlamasin", "Keep Mac awake", "Не давать Mac уснуть"), isOn: m.keepAwake).toggleStyle(.switch)
            appList(T("Yopiladigan ilovalar", "Apps to quit", "Закрыть приложения"), ids: m.quitApps, byBundle: true)
            appList(T("Ochiladigan ilovalar", "Apps to open", "Открыть приложения"), ids: m.openApps, byBundle: false)
            VStack(alignment: .leading, spacing: 4) {
                TextField(T("Shortcuts buyrug'i (masalan: Bezovta qilmang)", "Shortcut name (e.g. Do Not Disturb)",
                            "Имя команды Быстрых команд (напр. Не беспокоить)"), text: m.shortcut)
                    .textFieldStyle(.roundedBorder)
                Text(T("«Bezovta qilmang»ni yoqish uchun Shortcuts ilovasida «Set Focus» buyrug'ini yarating va nomini shu yerga yozing.",
                       "To turn on Do Not Disturb, create a “Set Focus” shortcut in the Shortcuts app and type its name here.",
                       "Чтобы включать «Не беспокоить», создайте команду «Set Focus» в Быстрых командах и впишите её имя."))
                    .font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            HStack {
                Spacer()
                Button(T("Rejimni o'chirish", "Delete mode", "Удалить режим")) {
                    let id = m.wrappedValue.id
                    editing = nil
                    DispatchQueue.main.async { store.modes.removeAll { $0.id == id } }
                }.buttonStyle(GhostButtonStyle())
            }
        }
        .font(.system(size: 12.5))
    }

    func appList(_ title: String, ids: Binding<[String]>, byBundle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                ForEach(ids.wrappedValue, id: \.self) { v in
                    let path = byBundle ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: v)?.path : v
                    HStack(spacing: 4) {
                        if let path { Image(nsImage: IconCache.icon(path)).resizable().frame(width: 16, height: 16) }
                        Text(path.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") } ?? v)
                            .lineLimit(1)
                        Button { ids.wrappedValue.removeAll { $0 == v } } label: { Image(systemName: "xmark").font(.system(size: 8)) }
                            .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                Button("＋") {
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.application]
                    p.directoryURL = URL(fileURLWithPath: "/Applications")
                    p.allowsMultipleSelection = true
                    NSApp.activate(ignoringOtherApps: true)
                    guard p.runModal() == .OK else { return }
                    for u in p.urls {
                        let v = byBundle ? (Bundle(url: u)?.bundleIdentifier ?? "") : u.path
                        if !v.isEmpty && !ids.wrappedValue.contains(v) { ids.wrappedValue.append(v) }
                    }
                }.buttonStyle(GhostButtonStyle())
            }
        }
    }
}
