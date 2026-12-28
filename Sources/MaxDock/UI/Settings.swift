import SwiftUI
import AppKit
import Carbon.HIToolbox

enum SettingsPage: Hashable {
    case general
    case module(Module)
}

@MainActor
final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsPage = .general
    @Published var tick = 0   // modul yoqilganda qayta chizish
}

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static var isVisible: Bool { window?.isVisible == true }

    static func show(_ page: SettingsPage? = nil) {
        if let page { SettingsNav.shared.page = page }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Max Dock"
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.minSize = NSSize(width: 900, height: 580)
            w.contentView = NSHostingView(rootView: SettingsView().langDirection())
            w.center()
            w.setFrameAutosaveName("MaxDockSettings3")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var nav = SettingsNav.shared
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") var langAuto = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    page
                        .padding(.horizontal, 34).padding(.top, 38).padding(.bottom, 30)
                }.frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 900, minHeight: 580)
        .background(LiquidGlass())
        .langDirection()
        .id(lang + (langAuto ? "a" : "") + "\(nav.tick)")
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 50)
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Max Dock").font(.system(size: 15, weight: .bold))
                    Text(UpdateConfig.currentVersion).font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                }
            }.padding(.horizontal, 18).padding(.bottom, 14)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    row(.general, icon: "gearshape.fill", color: Theme.sand, title: T("Umumiy", "General", "Общие"), module: nil)
                    ForEach(Module.allCases) { m in
                        row(.module(m), icon: m.icon, color: m.color, title: m.title, module: m)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 14)
            }
        }
        .frame(width: 230)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.stroke).frame(width: 1).ignoresSafeArea() }
    }

    func row(_ p: SettingsPage, icon: String, color: Color, title: String, module: Module?) -> some View {
        let sel = nav.page == p
        let on = module?.isOn ?? true
        return HStack(spacing: 10) {
            Badge(icon: icon, color: on ? color : Theme.sand, size: 22)
            Text(title).font(.system(size: 13, weight: sel ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(on ? Color.primary : Theme.dim)
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(sel ? Theme.cardHi : .clear))
        .contentShape(Rectangle())
        .onTapGesture { nav.page = p }
    }

    @ViewBuilder var page: some View {
        switch nav.page {
        case .general: GeneralPage()
        case .module(let m): ModulePage(module: m)
        }
    }
}

/// Guruhlangan sozlamalar kartasi
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).padding(.leading, 6).padding(.top, 6)
    }
}

struct SettingRow<Trailing: View>: View {
    let title: String
    var sub: String? = nil
    var last: Bool = false
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium))
                if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.stroke).frame(height: 0.5) } }
    }
}

// MARK: - Umumiy

struct GeneralPage: View {
    @ObservedObject var nav = SettingsNav.shared
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") var langAuto = false
    @State var ax = Perms.accessibility
    @State var screen = Perms.screen
    @State var mic = Perms.microphone
    @State var login = AppController.launchAtLogin
    @ObservedObject var updater = AppController.shared.updater
    let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(T("Umumiy", "General", "Общие")).font(.system(size: 28, weight: .bold)).tracking(-0.5)
                Text(T("Qaysi modullar yoqilgan — bitta joyda. Öçirilgan modul umuman yuklanmaydi.",
                       "Every module in one place. A module that is off is never loaded.",
                       "Все модули в одном месте. Выключенный модуль не загружается."))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
            }.padding(.bottom, 6)

            SectionTitle(text: T("ILOVA", "APP", "ПРИЛОЖЕНИЕ"))
            SettingsGroup {
                SettingRow(title: T("Mac yoqilganda işga tuşsin", "Open at login", "Открывать при входе")) {
                    Toggle("", isOn: Binding(get: { login }, set: { AppController.launchAtLogin = $0; login = AppController.launchAtLogin }))
                        .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Faqat menyu panelida", "Menu bar only", "Только в строке меню"),
                           sub: T("Max Dock pastki Dockʼda heç qaçon körinmaydi. Max Finder oynasi ham Dock belgisisiz oçiladi.",
                                  "Max Dock never appears in the Dock. The Max Finder window opens without a Dock icon too.",
                                  "Max Dock никогда не появляется в Dock. Окно Max Finder тоже открывается без значка.")) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                }
                SettingRow(title: T("Til", "Language", "Язык"), last: true) {
                    HStack(spacing: 8) {
                        Picker("", selection: Binding(get: { langAuto ? "auto" : lang }, set: { v in
                            if v == "auto" { langAuto = true } else { langAuto = false; lang = v }
                        })) {
                            ForEach(Lang.allCases) { Text($0.title).tag($0.rawValue) }
                            Text(T("Tizim", "System", "Система")).tag("auto")
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 330)
                    }
                }
            }

            SectionTitle(text: T("MODULLAR", "MODULES", "МОДУЛИ"))
            SettingsGroup {
                ForEach(Array(Module.allCases.enumerated()), id: \.element) { i, m in
                    HStack(spacing: 12) {
                        ModuleBadge(module: m, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(.system(size: 14, weight: .medium))
                            Text(m.subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        Spacer()
                        if let k = HK.allCases.first(where: { $0.module == m })?.key { Kbd(text: k.display) }
                        Toggle("", isOn: Binding(get: { m.isOn }, set: { m.set($0); AppController.shared.apply(m); nav.tick += 1 }))
                            .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .onTapGesture { nav.page = .module(m) }
                    .overlay(alignment: .bottom) { if i < Module.allCases.count - 1 { Rectangle().fill(Theme.stroke).frame(height: 0.5) } }
                }
            }

            SectionTitle(text: T("RUXSATLAR", "PERMISSIONS", "РАЗРЕШЕНИЯ"))
            SettingsGroup {
                perm(T("Accessibility", "Accessibility", "Универсальный доступ"), T("Tugmalar, joylaş, oyna joylaş, Alt-Tab, Dock körinişlari, Max Ovoz matn kiritişi",
                                        "Shortcuts, pasting, snapping, Alt-Tab, Dock previews, Max Ovoz typing",
                                        "Сочетания, вставка, раскладка окон, Alt-Tab, превью Dock, ввод текста Max Ovoz"), ok: ax) { Perms.askAccessibility() }
                perm(T("Ekranni yozib oliş", "Screen Recording", "Запись экрана"),
                     T("Alt-Tab va Dock körinişlaridagi oyna rasmlari", "Window previews in Alt-Tab and Dock", "Превью окон в Alt-Tab и Dock"), ok: screen) { Perms.askScreen() }
                perm(T("Mikrofon", "Microphone", "Микрофон"), "Max Ovoz", ok: mic, last: true) { Perms.askMicrophone { _ in mic = Perms.microphone } }
            }

            SectionTitle(text: T("YANGILANIŞ", "UPDATES", "ОБНОВЛЕНИЯ"))
            UpdateCard(updater: updater)
        }
        .onReceive(timer) { _ in ax = Perms.accessibility; screen = Perms.screen; mic = Perms.microphone }
    }

    func perm(_ title: String, _ sub: String, ok: Bool, last: Bool = false, ask: @escaping () -> Void) -> some View {
        SettingRow(title: title, sub: sub, last: last) {
            if ok { Label(T("Berilgan", "Granted", "Разрешено"), systemImage: "checkmark.circle.fill").font(.system(size: 12.5)).foregroundStyle(Theme.green) }
            else { Button(T("Ruxsat beriş", "Grant", "Разрешить"), action: ask).buttonStyle(AccentButtonStyle()) }
        }
    }
}

// MARK: - Modul sahifasi

struct ModulePage: View {
    let module: Module
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ModuleBadge(module: module, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(module.title).font(.system(size: 28, weight: .bold)).tracking(-0.5)
                    Text(module.subtitle).font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { module.isOn }, set: { module.set($0); AppController.shared.apply(module); nav.tick += 1 }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }.padding(.bottom, 6)

            // Modul o'chiq bo'lsa faqat sozlamalari xiralashadi — yoqish tugmasining o'zi aniq ko'rinib turadi
            Group {
            let keys = HK.allCases.filter { $0.module == module }
            if !keys.isEmpty {
                SectionTitle(text: T("TUGMALAR", "SHORTCUTS", "СОЧЕТАНИЯ КЛАВИШ"))
                SettingsGroup {
                    ForEach(Array(keys.enumerated()), id: \.element) { i, hk in
                        SettingRow(title: hk.title, last: i == keys.count - 1) {
                            HStack(spacing: 8) {
                                HotkeyRecorder(key: Binding(get: { hk.key }, set: { hk.key = $0; AppController.shared.applyHotkeys(for: module) }),
                                               color: module.color, allowModifierOnly: hk.allowsModifierOnly)
                                Button { hk.reset(); AppController.shared.applyHotkeys(for: module); nav.tick += 1 } label: {
                                    Image(systemName: "arrow.uturn.backward").font(.system(size: 12))
                                }.buttonStyle(.plain).foregroundStyle(Theme.muted).help(T("Standart", "Default", "По умолчанию"))
                            }
                        }
                    }
                }
            }

            content
            }
            .opacity(module.isOn ? 1 : 0.55)
        }
    }

    @ViewBuilder var content: some View {
        switch module {
        case .clipboard: ClipboardSettings()
        case .files: FilesSettings()
        case .launcher: LauncherSettings()
        case .snap: SnapSettings()
        case .altTab: AltTabSettings()
        case .dockPreview: DockSettings()
        case .audio: AudioSettings()
        case .awake: AwakeSettings()
        case .converter: ConverterSettings()
        case .tidy: TidySettings()
        case .voice: VoiceSettings()
        }
    }
}

// MARK: - Tugma yozib olish

struct HotkeyRecorder: View {
    @Binding var key: Hotkey?
    var color: Color = Theme.brand
    /// true — bitta modifikator (Fn, ⌥, Caps Lock) ham qabul qilinadi (Max Ovoz)
    var allowModifierOnly = false
    @State var recording = false
    @State var monitor: Any?
    @State var flagsMonitor: Any?
    @State var pendingMod: Int?

    var body: some View {
        HStack(spacing: 4) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? T("Tugmalarni bosing…", "Press keys…", "Нажмите клавиши…") : (key?.display ?? T("Örnatiş", "Set", "Задать")))
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .frame(minWidth: 96)
                    .background(RoundedRectangle(cornerRadius: 8).fill(recording ? color.opacity(0.22) : color.opacity(key == nil ? 0.05 : 0.12)))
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
        pendingMod = nil
        HotkeyCenter.shared.suspend(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }               // Esc — bekor
            if let hk = Hotkey.from(event: e) { key = hk; stop() }
            else if allowModifierOnly, Hotkey.fKeys[Int(e.keyCode)] == nil, Hotkey.names[Int(e.keyCode)] != nil {
                key = Hotkey(Int(e.keyCode), 0); stop()        // bitta oddiy tugma (masalan F-qatori emas)
            }
            return nil
        }
        if allowModifierOnly {
            // Modifikatorning o'zi: bosildi → qo'yib yuborildi (orada boshqa tugma bosilmagan)
            flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { e in
                let code = Int(e.keyCode)
                guard let info = Hotkey.modifierKeys[code] else { return e }
                let pressed = e.modifierFlags.contains(NSEvent.ModifierFlags(rawValue: UInt(info.flag.rawValue)))
                if code == kVK_CapsLock { key = Hotkey(code, 0); stop(); return e }   // Caps Lock: bitta bosish yetarli
                if pressed && pendingMod == nil { pendingMod = code }
                else if let p = pendingMod, p == code || !pressed { key = Hotkey(p, 0); stop() }
                return e
            }
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        if let f = flagsMonitor { NSEvent.removeMonitor(f) }
        monitor = nil; flagsMonitor = nil
        if recording {
            recording = false
            HotkeyCenter.shared.suspend(false)
            AppController.shared.applyHotkeys()
        }
    }
}

// MARK: - Modul sozlamalari

struct ClipboardSettings: View {
    @ObservedObject var s = ClipboardStore.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Saqlanadigan elementlar soni", "Items to keep", "Сколько хранить")) {
                Picker("", selection: $s.maxItems) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0)").tag($0) }
                }.labelsHidden().frame(width: 100)
            }
            SettingRow(title: T("Rasmlarni ham saqlaş", "Save images too", "Сохранять картинки")) {
                Toggle("", isOn: $s.saveImages).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Kompyuter öçganda ham saqlaş", "Keep after restart", "Сохранять после перезагрузки"),
                       sub: T("Öçirilsa — faqat qadalganlar qoladi", "If off, only pinned items survive", "Если выкл — останутся только закреплённые")) {
                Toggle("", isOn: $s.persist).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Faqat ⌘⇧C bilan nusxalanganlarni eslab qoliş", "Only remember ⌘⇧C copies", "Запоминать только ⌘⇧C"),
                       sub: T("Öçiq bölsa — har bir nusxa eslab qolinadi", "If off, every copy is remembered", "Если выкл — запоминается всё")) {
                Toggle("", isOn: $s.onlyShortcut).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Parol menejerlaridan nusxalanganlar", "Copies from password managers", "Копии из менеджеров паролей"),
                       sub: T("Heç qaçon saqlanmaydi", "Never saved", "Никогда не сохраняются"), last: true) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.green)
            }
            HStack {
                Button(T("Tarixni tozalaş (qadalganlardan taşqari)", "Clear history (keep pinned)", "Очистить (кроме закреплённых)")) { s.clearUnpinned() }
                    .buttonStyle(GhostButtonStyle())
                Spacer()
            }.padding(.vertical, 10)
        }
    }
}

struct SnapSettings: View {
    @State var gap = SnapController.shared.gap
    @State var drag = SnapController.shared.dragEnabled
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Oynani ekran çetiga sudrab joylaş", "Snap by dragging to screen edges", "Прилипание к краям при перетаскивании"),
                       sub: T("Çap/öng — yarim, burçak — çorak, tepaga — töliq", "Left/right half, corners quarter, top maximize",
                              "Лево/право — половина, углы — четверть, верх — весь экран")) {
                Toggle("", isOn: Binding(get: { drag }, set: { drag = $0; SnapController.shared.dragEnabled = $0; AppController.shared.apply(.snap) }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Oynalar orasidagi böşliq", "Gap between windows", "Отступ между окнами"), last: true) {
                Picker("", selection: Binding(get: { gap }, set: { gap = $0; SnapController.shared.gap = $0 })) {
                    ForEach([0.0, 4, 8, 12, 16], id: \.self) { Text("\(Int($0)) px").tag($0) }
                }.labelsHidden().frame(width: 100)
            }
        }
    }
}

struct DockSettings: View {
    @State var delay = DockPreviewController.shared.delay
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Köriniş çiqiş tezligi", "Hover delay", "Задержка появления"),
                       sub: T("Oyna rasmini bossangiz — öşa oyna oçiladi, ✕ — yopiladi. Accessibility va Screen Recording kerak.",
                              "Click a preview to open that window, ✕ to close it. Needs Accessibility and Screen Recording.",
                              "Клик по превью — открыть окно, ✕ — закрыть. Нужны Универсальный доступ и Запись экрана."), last: true) {
                Picker("", selection: Binding(get: { delay }, set: { delay = $0; DockPreviewController.shared.delay = $0 })) {
                    Text(T("Darhol", "Instant", "Сразу")).tag(0.1)
                    Text(T("Tez", "Fast", "Быстро")).tag(0.35)
                    Text(T("Örtaça", "Normal", "Обычно")).tag(0.6)
                    Text(T("Sekin", "Slow", "Медленно")).tag(1.0)
                }.labelsHidden().frame(width: 130)
            }
        }
    }
}

struct AwakeSettings: View {
    @ObservedObject var a = AwakeModel.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Hozir", "Now", "Сейчас"), sub: a.subtitle) {
                Toggle("", isOn: Binding(get: { a.on }, set: { $0 ? a.start(until: nil) : a.stop() })).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Ekran öçsa ham böladi", "Allow the display to sleep", "Разрешить выключать экран"),
                       sub: T("Faqat tizim uxlamaydi — render va yuklab oliş davom etadi", "Only the system stays awake — renders and downloads continue",
                              "Не засыпает только система — рендер и загрузки продолжаются"), last: true) {
                Toggle("", isOn: $a.allowDisplaySleep).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
        }
    }
}

struct ConverterSettings: View {
    var body: some View {
        SettingsGroup {
            SettingRow(title: "ffmpeg", sub: ConverterModel.ffmpeg ?? T("Topilmadi — MP3 va WebP uçun kerak: brew install ffmpeg",
                                                                        "Not found — needed for MP3 and WebP: brew install ffmpeg",
                                                                        "Не найден — нужен для MP3 и WebP: brew install ffmpeg")) {
                Image(systemName: ConverterModel.ffmpeg == nil ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .foregroundStyle(ConverterModel.ffmpeg == nil ? Theme.amber : Theme.green)
            }
            SettingRow(title: T("Max Finderʼda öng tugma → Ögiriş, yoki fayllarni Max Dock belgisiga taşlang",
                                "Right-click → Convert in Max Finder, or drop files on the Max Dock icon",
                                "ПКМ → Конвертировать в Max Finder, или перетащите файлы на значок Max Dock"), last: true) {
                Button(T("Konvertorni oçiş", "Open converter", "Открыть конвертер")) { ConverterWindow.show(files: []) }.buttonStyle(AccentButtonStyle())
            }
        }
    }
}

struct LauncherSettings: View {
    var body: some View {
        SettingsGroup {
            ForEach(Array([
                ("logic", T("Ilovalarni topadi — boş harflar ham işlaydi: «lp» → Logic Pro", "Finds apps — initials work too: “lp” → Logic Pro", "Ищет приложения — работают и инициалы: «lp» → Logic Pro")),
                ("128*4+12", T("Hisob-kitob: natija ↩ bilan nusxalanadi", "Math: ↩ copies the result", "Калькулятор: ↩ копирует результат")),
                ("100 usd", T("Valyuta — Markaziy bank kursi bilan (usd, eur, rub → söm)", "Currency at the Central Bank rate", "Валюта по курсу ЦБ")),
                ("cover", T("Fayllar — Spotlight orqali; ⌘↩ Finderʼda körsatadi", "Files via Spotlight; ⌘↩ reveals in Finder", "Файлы через Spotlight; ⌘↩ — показать в Finder")),
            ].enumerated()), id: \.offset) { i, ex in
                SettingRow(title: ex.1, last: i == 3) {
                    Text(ex.0).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Theme.indigo)
                }
            }
        }
    }
}

struct AudioSettings: View {
    @ObservedObject var a = AudioModel.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Çiqiş", "Output", "Выход")) {
                Picker("", selection: Binding(get: { a.output }, set: { id in if let d = a.devices.first(where: { $0.id == id }) { a.setOutput(d) } })) {
                    ForEach(a.outputs) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 240)
            }
            SettingRow(title: T("Diskretlaş çastotasi", "Sample rate", "Частота дискретизации")) {
                Picker("", selection: Binding(get: { a.rate }, set: { a.setRate($0) })) {
                    ForEach(a.rates, id: \.self) { Text(AudioModel.rateText($0)).tag($0) }
                }.labelsHidden().frame(width: 120)
            }
            SettingRow(title: T("Kiriş (mikrofon)", "Input (microphone)", "Вход (микрофон)")) {
                Picker("", selection: Binding(get: { a.input }, set: { id in if let d = a.devices.first(where: { $0.id == id }) { a.setInput(d) } })) {
                    ForEach(a.inputs) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 240)
            }
            SettingRow(title: T("Mikrofon", "Microphone", "Микрофон"),
                       sub: T("Öçirilganda menyu panelidagi belgi qizil böladi", "The menu bar icon turns red when muted", "Значок в строке меню становится красным"), last: true) {
                Toggle("", isOn: Binding(get: { !a.micMuted }, set: { a.setMic(muted: !$0) })).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
        }
        .onAppear { a.refresh() }
    }
}

struct AltTabSettings: View {
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Qanday işlaydi", "How it works", "Как это работает"),
                       sub: T("⌥ ni bosib turib Tab bosing — oynalar rasm bilan çiqadi. ⌥ qöyib yuborilganda tanlangan oyna oçiladi. ⌥W — yopiş, ⌥M — yiğiş, ⌥⎋ — bekor qiliş.",
                              "Hold ⌥ and press Tab to see every window. Release ⌥ to switch. ⌥W closes, ⌥M minimizes, ⌥⎋ cancels.",
                              "Удерживайте ⌥ и жмите Tab. Отпустите ⌥ — переключение. ⌥W — закрыть, ⌥M — свернуть, ⌥⎋ — отмена."), last: true) { EmptyView() }
        }
    }
}
