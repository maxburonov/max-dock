import SwiftUI
import AppKit

enum SettingsPage: Hashable {
    case general
    case module(Module)

    static var snippets: SettingsPage { .module(.snippets) }
}

@MainActor
final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsPage = .general
}

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static var isVisible: Bool { window?.isVisible == true }

    static func show(_ page: SettingsPage? = nil) {
        if let page { SettingsNav.shared.page = page }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Max Dock"
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(hex: 0x1E1F23)
            w.minSize = NSSize(width: 820, height: 520)
            w.contentView = NSHostingView(rootView: SettingsView().environment(\.colorScheme, .dark))
            w.center()
            w.setFrameAutosaveName("MaxDockSettings")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var nav = SettingsNav.shared
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @State var tick = 0   // modul yoqilganda qayta chizish

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.stroke).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    page.padding(.horizontal, 30).padding(.vertical, 26)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .background(Theme.panel)
        .id(lang)
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                Text("Max Dock").font(.system(size: 17, weight: .bold))
            }.padding(.horizontal, 10).padding(.top, 34).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(.general, icon: "gearshape.fill", color: Theme.brand, title: T("Umumiy", "General", "Общие"), module: nil)
                    ForEach(Module.allCases) { m in
                        row(.module(m), icon: m.icon, color: m.color, title: m.title, module: m)
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
        .frame(width: 270)
        .background(Color.black.opacity(0.28))
    }

    func row(_ p: SettingsPage, icon: String, color: Color, title: String, module: Module?) -> some View {
        let sel = nav.page == p
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color).frame(width: 24, height: 24)
                .overlay(Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.onAccent))
            Text(title).font(.system(size: 13.5, weight: sel ? .semibold : .regular)).lineLimit(1)
            Spacer()
            if let module {
                Toggle("", isOn: Binding(get: { _ = tick; return module.isOn },
                                         set: { module.set($0); tick += 1; AppController.shared.applyAll() }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small).tint(Theme.green)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(sel ? Color.white.opacity(0.10) : .clear))
        .overlay(alignment: .leading) {
            if sel { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3).padding(.vertical, 6) }
        }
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

// MARK: - Umumiy

struct GeneralPage: View {
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @State var ax = Perms.accessibility
    @State var screen = Perms.screen
    @State var login = AppController.launchAtLogin
    @ObservedObject var updater = AppController.shared.updater
    let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(T("Umumiy", "General", "Общие")).font(.system(size: 24, weight: .heavy))

            VStack(alignment: .leading, spacing: 10) {
                Text(T("RUXSATLAR", "PERMISSIONS", "РАЗРЕШЕНИЯ")).font(.system(size: 11)).foregroundStyle(Theme.muted)
                perm(T("Accessibility (Universal kirish)", "Accessibility", "Универсальный доступ"),
                     T("Joylash, oyna joylash, Alt-Tab, Dock ko'rinishlari, shablonlar va tarjima uchun",
                       "For pasting, snapping, Alt-Tab, Dock previews, snippets and translate",
                       "Для вставки, раскладки окон, Alt-Tab, превью Dock, шаблонов и перевода"),
                     ok: ax) { Perms.askAccessibility() }
                perm(T("Ekranni yozib olish", "Screen Recording", "Запись экрана"),
                     T("Oynalar rasmi va ekrandan matn olish uchun", "For window previews and text capture",
                       "Для превью окон и распознавания текста"),
                     ok: screen) { Perms.askScreen() }
                Text(T("Ruxsat bergandan keyin Max Dock'ni qayta ochish kerak bo'lishi mumkin.",
                       "You may need to reopen Max Dock after granting permissions.",
                       "После выдачи разрешений может понадобиться перезапустить Max Dock."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(T("ILOVA", "APP", "ПРИЛОЖЕНИЕ")).font(.system(size: 11)).foregroundStyle(Theme.muted)
                HStack {
                    Text(T("Til", "Language", "Язык"))
                    Spacer()
                    Picker("", selection: $lang) {
                        ForEach(Lang.allCases) { l in Text(l.title).tag(l.rawValue) }
                    }.labelsHidden().frame(width: 170)
                }.card(12)
                HStack {
                    Text(T("Mac yoqilganda ochilsin", "Open at login", "Открывать при входе"))
                    Spacer()
                    Toggle("", isOn: Binding(get: { login }, set: { AppController.launchAtLogin = $0; login = AppController.launchAtLogin }))
                        .toggleStyle(.switch).labelsHidden().tint(Theme.green)
                }.card(12)
            }

            UpdateCard(updater: updater)

            Text(T("Har bir funksiyani chap tomondagi tugma bilan yoqib-o'chirish mumkin.",
                   "Turn each feature on or off with the switches on the left.",
                   "Каждую функцию можно включить или выключить переключателем слева."))
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .onReceive(timer) { _ in
            ax = Perms.accessibility
            screen = Perms.screen
        }
    }

    func perm(_ title: String, _ sub: String, ok: Bool, ask: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 18)).foregroundStyle(ok ? Theme.green : Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(sub).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if ok {
                Text(T("Berilgan", "Granted", "Выдано")).font(.system(size: 12)).foregroundStyle(Theme.green)
            } else {
                Button(T("Ruxsat berish", "Grant", "Разрешить"), action: ask).buttonStyle(AccentButtonStyle(color: Theme.amber))
            }
        }.card(12)
    }
}

// MARK: - Modul sahifasi

struct ModulePage: View {
    let module: Module

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ModuleBadge(module: module, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(module.title).font(.system(size: 24, weight: .heavy))
                    Text(module.subtitle).font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
            }
            if !module.isOn {
                Text(T("Bu funksiya o'chirilgan — chap tomondagi tugma bilan yoqing.",
                       "This feature is off — turn it on with the switch on the left.",
                       "Функция выключена — включите её переключателем слева."))
                    .font(.system(size: 12.5)).foregroundStyle(Theme.amber)
            }
            content
            let keys = HK.allCases.filter { $0.module == module }
            if !keys.isEmpty {
                Text(T("TUGMALAR", "SHORTCUTS", "СОЧЕТАНИЯ КЛАВИШ")).font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(keys) { hk in
                        HStack {
                            Text(hk.title).font(.system(size: 13.5))
                            Spacer()
                            HotkeyRecorder(key: Binding(get: { hk.key }, set: { hk.key = $0 }), color: module.color)
                            Button { UserDefaults.standard.removeObject(forKey: "hk.\(hk.rawValue)"); AppController.shared.applyHotkeys() } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }.buttonStyle(.plain).foregroundStyle(Theme.muted).help(T("Standart", "Default", "По умолчанию"))
                        }
                        .padding(.vertical, 8)
                        Divider().overlay(Theme.stroke)
                    }
                }
            }
        }
    }

    @ViewBuilder var content: some View {
        switch module {
        case .clipboard: ClipboardSettings()
        case .snippets: SnippetsSettings()
        case .appKeys: AppKeysSettings()
        case .modes: ModesSettings()
        case .downloads: DownloadsSettings()
        case .snap: SnapSettings()
        case .dockPreview: DockSettings()
        case .awake: AwakeSettings()
        case .color: ColorSettings()
        case .translate: TranslateSettings()
        case .converter: ConverterSettings()
        case .launcher: LauncherSettings()
        case .audio: AudioSettings()
        case .ocr: OCRSettings()
        case .altTab: AltTabSettings()
        }
    }
}

struct SettingRow<Trailing: View>: View {
    let title: String
    var sub: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5))
                if let sub { Text(sub).font(.system(size: 11.5)).foregroundStyle(Theme.muted) }
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }
}

struct ClipboardSettings: View {
    @ObservedObject var s = ClipboardStore.shared
    var body: some View {
        VStack(spacing: 0) {
            SettingRow(title: T("Saqlanadigan elementlar soni", "Items to keep", "Сколько хранить")) {
                Picker("", selection: $s.maxItems) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text(T("\($0) ta", "\($0)", "\($0)")).tag($0) }
                }.labelsHidden().frame(width: 110)
            }
            SettingRow(title: T("Rasmlarni ham saqlash", "Save images too", "Сохранять картинки")) {
                Toggle("", isOn: $s.saveImages).toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
            SettingRow(title: T("Kompyuter o'chganda ham saqlash", "Keep after restart", "Сохранять после перезагрузки"),
                       sub: T("O'chirilsa — faqat qadalganlar qoladi", "If off, only pinned items survive", "Если выкл — останутся только закреплённые")) {
                Toggle("", isOn: $s.persist).toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
            SettingRow(title: T("Faqat ⌘⇧C bilan nusxalanganlarni eslab qolish", "Only remember ⌘⇧C copies", "Запоминать только ⌘⇧C"),
                       sub: T("O'chiq bo'lsa — har bir nusxa eslab qolinadi", "If off, every copy is remembered", "Если выкл — запоминается всё")) {
                Toggle("", isOn: $s.onlyShortcut).toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
            SettingRow(title: T("Parol menejerlaridan nusxalanganlar", "Copies from password managers", "Копии из менеджеров паролей"),
                       sub: T("Hech qachon saqlanmaydi", "Never saved", "Никогда не сохраняются")) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.green)
            }
            HStack {
                Button(T("Tarixni tozalash (qadalganlardan tashqari)", "Clear history (keep pinned)", "Очистить (кроме закреплённых)")) {
                    s.clearUnpinned()
                }.buttonStyle(GhostButtonStyle())
                Spacer()
            }.padding(.top, 10)
        }
    }
}

struct SnapSettings: View {
    @State var gap = SnapController.shared.gap
    @State var drag = SnapController.shared.dragEnabled
    var body: some View {
        VStack(spacing: 0) {
            SettingRow(title: T("Oynani ekran chetiga sudrab joylash", "Snap by dragging to screen edges", "Прилипание к краям при перетаскивании"),
                       sub: T("Chap/o'ng — yarim, burchak — chorak, tepaga — to'liq", "Left/right half, corners quarter, top maximize",
                              "Лево/право — половина, углы — четверть, верх — весь экран")) {
                Toggle("", isOn: Binding(get: { drag }, set: { drag = $0; SnapController.shared.dragEnabled = $0
                    SnapController.shared.stopDrag(); AppController.shared.applyAll() }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
            SettingRow(title: T("Oynalar orasidagi bo'shliq", "Gap between windows", "Отступ между окнами")) {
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
        VStack(spacing: 0) {
            SettingRow(title: T("Ko'rinish chiqish tezligi", "Hover delay", "Задержка появления")) {
                Picker("", selection: Binding(get: { delay }, set: { delay = $0; DockPreviewController.shared.delay = $0 })) {
                    Text(T("Darhol", "Instant", "Сразу")).tag(0.1)
                    Text(T("Tez", "Fast", "Быстро")).tag(0.35)
                    Text(T("O'rtacha", "Normal", "Обычно")).tag(0.6)
                    Text(T("Sekin", "Slow", "Медленно")).tag(1.0)
                }.labelsHidden().frame(width: 130)
            }
            Text(T("Oyna rasmini bossangiz — o'sha oyna ochiladi, ✕ — yopiladi. Accessibility va Screen Recording kerak.",
                   "Click a preview to open that window, ✕ to close it. Needs Accessibility and Screen Recording.",
                   "Клик по превью — открыть окно, ✕ — закрыть. Нужны Универсальный доступ и Запись экрана."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.top, 10)
        }
    }
}

struct AwakeSettings: View {
    @ObservedObject var a = AwakeModel.shared
    var body: some View {
        VStack(spacing: 0) {
            SettingRow(title: T("Hozir", "Now", "Сейчас"), sub: a.subtitle) {
                Toggle("", isOn: Binding(get: { a.on }, set: { $0 ? a.start(until: nil) : a.stop() }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
            SettingRow(title: T("Ekran o'chsa ham bo'ladi", "Allow the display to sleep", "Разрешить выключать экран"),
                       sub: T("Faqat tizim uxlamaydi — render va yuklab olish davom etadi", "Only the system stays awake — renders and downloads continue",
                              "Не засыпает только система — рендер и загрузки продолжаются")) {
                Toggle("", isOn: $a.allowDisplaySleep).toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
        }
    }
}

struct ColorSettings: View {
    @State var format = ColorPick.shared.format
    var body: some View {
        SettingRow(title: T("Nusxalash formati", "Copy format", "Формат")) {
            Picker("", selection: Binding(get: { format }, set: { format = $0; ColorPick.shared.format = $0 })) {
                Text("HEX  #2DD4BF").tag("hex")
                Text("rgb(45, 212, 191)").tag("rgb")
            }.labelsHidden().frame(width: 180)
        }
    }
}

struct TranslateSettings: View {
    @ObservedObject var m = TranslateController.shared.model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: T("Qaysi tilga", "Translate to", "На какой язык"),
                       sub: T("Matn shu tilda bo'lsa — inglizchaga o'giriladi", "If the text is already in it, translates to English",
                              "Если текст уже на нём — переводит на английский")) {
                Picker("", selection: $m.target) {
                    ForEach(TranslateModel.langs, id: \.0) { Text($0.1).tag($0.0) }
                }.labelsHidden().frame(width: 150)
            }
            Text(T("Matnni belgilab tugmani bosing. Tarjima Google Translate orqali (internet kerak).",
                   "Select text and press the shortcut. Uses Google Translate (needs internet).",
                   "Выделите текст и нажмите сочетание. Перевод через Google Translate (нужен интернет)."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.top, 10)
        }
    }
}

struct ConverterSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(title: "ffmpeg", sub: ConverterModel.ffmpeg ?? T("Topilmadi — MP3 va WebP uchun kerak: brew install ffmpeg",
                                                                        "Not found — needed for MP3 and WebP: brew install ffmpeg",
                                                                        "Не найден — нужен для MP3 и WebP: brew install ffmpeg")) {
                Image(systemName: ConverterModel.ffmpeg == nil ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .foregroundStyle(ConverterModel.ffmpeg == nil ? Theme.amber : Theme.green)
            }
            Button(T("Konvertorni ochish", "Open converter", "Открыть конвертер")) { ConverterWindow.show(files: []) }
                .buttonStyle(AccentButtonStyle(color: Theme.cyan))
        }
    }
}

struct LauncherSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([
                ("logic", T("Ilovalarni topadi — bosh harflar ham ishlaydi: «lp» → Logic Pro", "Finds apps — initials work too: “lp” → Logic Pro", "Ищет приложения — работают и инициалы: «lp» → Logic Pro")),
                ("128*4+12", T("Hisob-kitob: natija ↩ bilan nusxalanadi", "Math: ↩ copies the result", "Калькулятор: ↩ копирует результат")),
                ("100 usd", T("Valyuta — Markaziy bank kursi bilan (usd, eur, rub → so'm)", "Currency at the Central Bank rate", "Валюта по курсу ЦБ")),
                ("cover", T("Fayllar — Spotlight orqali; ⌘↩ Finder'da ko'rsatadi", "Files via Spotlight; ⌘↩ reveals in Finder", "Файлы через Spotlight; ⌘↩ — показать в Finder")),
            ], id: \.0) { ex in
                HStack(alignment: .top, spacing: 10) {
                    Text(ex.0).font(.system(size: 12.5, design: .monospaced)).frame(width: 90, alignment: .leading).foregroundStyle(Theme.brand)
                    Text(ex.1).font(.system(size: 12.5))
                }.card(10)
            }
        }
    }
}

struct AudioSettings: View {
    @ObservedObject var a = AudioModel.shared
    var body: some View {
        VStack(spacing: 0) {
            SettingRow(title: T("Chiqish", "Output", "Выход")) {
                Picker("", selection: Binding(get: { a.output }, set: { id in if let d = a.devices.first(where: { $0.id == id }) { a.setOutput(d) } })) {
                    ForEach(a.outputs) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 240)
            }
            SettingRow(title: "Sample rate") {
                Picker("", selection: Binding(get: { a.rate }, set: { a.setRate($0) })) {
                    ForEach(a.rates, id: \.self) { Text(AudioModel.rateText($0)).tag($0) }
                }.labelsHidden().frame(width: 120)
            }
            SettingRow(title: T("Kirish (mikrofon)", "Input (microphone)", "Вход (микрофон)")) {
                Picker("", selection: Binding(get: { a.input }, set: { id in if let d = a.devices.first(where: { $0.id == id }) { a.setInput(d) } })) {
                    ForEach(a.inputs) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 240)
            }
            SettingRow(title: T("Mikrofon", "Microphone", "Микрофон"),
                       sub: T("O'chirilganda menyu panelidagi belgi qizil bo'ladi", "The menu bar icon turns red when muted",
                              "Значок в строке меню становится красным")) {
                Toggle("", isOn: Binding(get: { !a.micMuted }, set: { a.setMic(muted: !$0) }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }
        }
        .onAppear { a.refresh() }
    }
}

struct OCRSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("Tugmani bosing va ekrandan joy belgilang — matn buferga nusxalanadi. Lotin va kirill harflari, rus, ingliz, o'zbek (lotin) matnlari tanilad.",
                   "Press the shortcut and select an area — the text is copied. Latin and Cyrillic, Russian, English and Uzbek (Latin).",
                   "Нажмите сочетание и выделите область — текст скопируется. Латиница и кириллица."))
                .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            Button(T("Hozir sinab ko'rish", "Try now", "Попробовать")) { OCR.capture() }.buttonStyle(AccentButtonStyle(color: Theme.orange))
        }
    }
}

struct AltTabSettings: View {
    var body: some View {
        Text(T("⌥ ni bosib turib Tab bosing — oynalar rasm bilan chiqadi. ⌥ qo'yib yuborilganda tanlangan oyna ochiladi. ⌥W — yopish, ⌥M — yig'ish, ⌥⎋ — bekor qilish.",
               "Hold ⌥ and press Tab to see every window. Release ⌥ to switch. ⌥W closes, ⌥M minimizes, ⌥⎋ cancels.",
               "Удерживайте ⌥ и жмите Tab. Отпустите ⌥ — переключение. ⌥W — закрыть, ⌥M — свернуть, ⌥⎋ — отмена."))
            .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
    }
}
