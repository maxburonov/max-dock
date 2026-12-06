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
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Max Dock"
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isMovableByWindowBackground = true
            w.minSize = NSSize(width: 860, height: 560)
            w.contentView = NSHostingView(rootView: SettingsView().environment(\.colorScheme, .dark).langDirection())
            w.center()
            w.setFrameAutosaveName("MaxDockSettings2")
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
    @State var tick = 0   // modul yoqilganda qayta chizish
    @State var query = ""

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    page.environment(\.moduleTick, tick)
                        .padding(.horizontal, 34).padding(.top, 38).padding(.bottom, 30)
                }.frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 860, minHeight: 560)
        .background(LiquidGlass())
        .langDirection()
        .id(lang + (langAuto ? "a" : ""))
    }

    /// Bo'limlar guruhlari (macOS 27 uslubidagi chetdan chetgacha sidebar)
    static func groups(_ lang: String) -> [(title: String, modules: [Module])] {
        _ = lang
        return [
        (T("IŞGA TUŞIRIŞ", "LAUNCH", "ЗАПУСК"), [.launcher, .appKeys, .snippets, .ocr, .translate]),
        (T("OYNALAR", "WINDOWS", "ОКНА"), [.snap, .altTab, .dockPreview, .modes]),
        (T("BUFER VA FAYLLAR", "CLIPBOARD & FILES", "БУФЕР И ФАЙЛЫ"), [.clipboard, .shelf, .files, .downloads, .ntfs, .converter]),
        (T("OVOZ VA MAC", "AUDIO & MAC", "ЗВУК И MAC"), [.audio, .awake, .displays, .monitor]),
        (T("VIDJETLAR", "WIDGETS", "ВИДЖЕТЫ"), [.menuBar, .calendar, .youtube]),
        ]
    }

    var matches: [Module] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return Self.groups(lang).flatMap { $0.modules }.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.muted)
            TextField(T("Sozlamalardan izlaş", "Search settings", "Поиск по настройкам"), text: $query)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardHi))
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 46)   // oyna tugmalari uchun joy
            searchField
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 1) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        row(.general, icon: "gearshape.fill", color: Theme.sand, title: T("Umumiy", "General", "Общие"), module: nil)
                        // Guruh sarlavhalari til o'zgarganda yangilansin
                        ForEach(Array(Self.groups(lang).enumerated()), id: \.offset) { _, g in
                            Text(g.title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.muted)
                                .padding(.leading, 14).padding(.top, 14).padding(.bottom, 4)
                            ForEach(g.modules) { m in
                                row(.module(m), icon: m.icon, color: m.color, title: m.title, module: m)
                            }
                        }
                    } else {
                        ForEach(matches) { m in
                            row(.module(m), icon: m.icon, color: m.color, title: m.title, module: m)
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 14)
            }
        }
        .frame(width: 250)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.14).ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Color.black.opacity(0.35)).frame(width: 1).ignoresSafeArea() }
    }

    func row(_ p: SettingsPage, icon: String, color: Color, title: String, module: Module?) -> some View {
        let sel = nav.page == p
        let on = module.map { _ = tick; return $0.isOn } ?? true
        return HStack(spacing: 10) {
            Badge(icon: icon, color: color, size: 24)
            Text(title).font(.system(size: 13, weight: sel ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(sel ? Color.white : (on ? Color.white : Theme.dim))
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(sel ? Theme.accent : .clear))
        .contentShape(Rectangle())
        .onTapGesture { nav.page = p }
    }

    @ViewBuilder var page: some View {
        switch nav.page {
        case .general: GeneralPage()
        case .module(let m): ModulePage(module: m, onToggle: { tick += 1 })
        }
    }
}

private struct ModuleTickKey: EnvironmentKey { static let defaultValue = 0 }
extension EnvironmentValues {
    var moduleTick: Int {
        get { self[ModuleTickKey.self] }
        set { self[ModuleTickKey.self] = newValue }
    }
}

/// Guruhlangan sozlamalar kartasi (macOS 26 uslubi)
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 18).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.black.opacity(0.22), lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.muted).padding(.leading, 6).padding(.top, 6)
    }
}

// MARK: - Umumiy

struct GeneralPage: View {
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") var langAuto = false
    @State var ax = Perms.accessibility
    @State var screen = Perms.screen
    @State var login = AppController.launchAtLogin
    @ObservedObject var updater = AppController.shared.updater
    let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Max Dock").font(.system(size: 28, weight: .bold)).tracking(-0.5)
                    Text(T("Versiya \(UpdateConfig.currentVersion)", "Version \(UpdateConfig.currentVersion)", "Версия \(UpdateConfig.currentVersion)"))
                        .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                }
            }.padding(.bottom, 6)

            SectionTitle(text: T("RUXSATLAR", "PERMISSIONS", "РАЗРЕШЕНИЯ"))
            SettingsGroup {
                perm(T("Accessibility (Universal kiriş)", "Accessibility", "Универсальный доступ"),
                     T("Joylaş, oyna joylaş, Alt-Tab, Dock körinişlari, şablonlar va tarjima uçun",
                       "For pasting, snapping, Alt-Tab, Dock previews, snippets and translate",
                       "Для вставки, раскладки окон, Alt-Tab, превью Dock, шаблонов и перевода"),
                     ok: ax) { Perms.askAccessibility() }
                Divider().overlay(Theme.stroke)
                perm(T("Ekranni yozib oliş", "Screen Recording", "Запись экрана"),
                     T("Oynalar rasmi va ekrandan matn oliş uçun", "For window previews and text capture",
                       "Для превью окон и распознавания текста"),
                     ok: screen) { Perms.askScreen() }
            }
            Text(T("Ruxsat bergandan keyin Max Dockʼni qayta oçiş kerak bölişi mumkin.",
                   "You may need to reopen Max Dock after granting permissions.",
                   "После выдачи разрешений может понадобиться перезапустить Max Dock."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.leading, 6)

            SectionTitle(text: T("DASTUR TILI", "APP LANGUAGE", "ЯЗЫК ПРИЛОЖЕНИЯ"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Lang.allCases) { l in
                    let on = !langAuto && lang == l.rawValue
                    Button { langAuto = false; lang = l.rawValue } label: {
                        HStack(spacing: 12) {
                            Text(l.code).font(.system(size: 11, weight: .bold, design: .monospaced))
                                .frame(width: 34, height: 24).background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(l.title).font(.system(size: 14, weight: .semibold))
                                Text(l.englishName).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.toggle) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Theme.cardHi : Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Theme.accent : Color.black.opacity(0.18), lineWidth: on ? 2 : 1))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            SettingsGroup {
                SettingRow(title: T("Tizim tiliga moslaş", "Follow the system language", "Как в системе"),
                           sub: T("Mac tili özgarsa, dastur ham özgaradi", "Changes when your Mac's language changes", "Меняется вместе с языком Mac"), last: true) {
                    Toggle("", isOn: $langAuto).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            SectionTitle(text: T("LITSENZIYA", "LICENSE", "ЛИЦЕНЗИЯ"))
            LicenseCard()

            SectionTitle(text: T("ILOVA", "APP", "ПРИЛОЖЕНИЕ"))
            SettingsGroup {
                SettingRow(title: T("Mac yoqilganda oçilsin", "Open at login", "Открывать при входе"), last: true) {
                    Toggle("", isOn: Binding(get: { login }, set: { AppController.launchAtLogin = $0; login = AppController.launchAtLogin }))
                        .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            SectionTitle(text: T("YANGILANISH", "UPDATES", "ОБНОВЛЕНИЯ"))
            UpdateCard(updater: updater)
        }
        .onReceive(timer) { _ in
            ax = Perms.accessibility
            screen = Perms.screen
        }
    }

    func perm(_ title: String, _ sub: String, ok: Bool, ask: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Badge(icon: ok ? "checkmark" : "exclamationmark", color: ok ? Theme.toggle : Theme.amber, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(sub).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if ok {
                Text(T("Berilgan", "Granted", "Выдано")).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            } else {
                Button(T("Ruxsat beriş", "Grant", "Разрешить"), action: ask).buttonStyle(AccentButtonStyle())
            }
        }.padding(.vertical, 12)
    }
}

// MARK: - Modul sahifasi

struct ModulePage: View {
    let module: Module
    var onToggle: () -> Void = {}
    @Environment(\.moduleTick) var tick

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ModuleBadge(module: module, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(module.title).font(.system(size: 28, weight: .bold)).tracking(-0.5)
                    Text(module.subtitle).font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                }
            }.padding(.bottom, 6)

            SettingsGroup {
                SettingRow(title: module.title, sub: T("Yoqilgan bölsa işlaydi", "Works when on", "Работает, когда включено"), last: true) {
                    Toggle("", isOn: Binding(get: { _ = tick; return module.isOn },
                                             set: { module.set($0); onToggle(); AppController.shared.applyAll() }))
                        .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            content

            let keys = HK.allCases.filter { $0.module == module }
            if !keys.isEmpty {
                SectionTitle(text: T("TUGMALAR", "SHORTCUTS", "СОЧЕТАНИЯ КЛАВИШ"))
                SettingsGroup {
                    ForEach(Array(keys.enumerated()), id: \.element) { i, hk in
                        SettingRow(title: hk.title, last: i == keys.count - 1) {
                            HStack(spacing: 8) {
                                HotkeyRecorder(key: Binding(get: { hk.key }, set: { hk.key = $0 }), color: module.color)
                                Button { UserDefaults.standard.removeObject(forKey: "hk.\(hk.rawValue)"); AppController.shared.applyHotkeys(); onToggle() } label: {
                                    Image(systemName: "arrow.uturn.backward").font(.system(size: 12))
                                }.buttonStyle(.plain).foregroundStyle(Theme.muted).help(T("Standart", "Default", "По умолчанию"))
                            }
                        }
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
        case .translate: TranslateSettings()
        case .converter: ConverterSettings()
        case .launcher: LauncherSettings()
        case .audio: AudioSettings()
        case .ocr: OCRSettings()
        case .altTab: AltTabSettings()
        case .menuBar: MenuBarSettings()
        case .monitor: MonitorSettings()
        case .shelf: ShelfSettings()
        case .calendar: CalendarSettings()
        case .displays: DisplaysSettings()
        case .files: FilesSettings()
        case .youtube: YouTubeSettings()
        case .ntfs: NTFSSettings()
        }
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
                Text(title).font(.system(size: 14))
                if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(Theme.muted) }
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.stroke).frame(height: 0.5) } }
    }
}

struct ClipboardSettings: View {
    @ObservedObject var s = ClipboardStore.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Saqlanadigan elementlar soni", "Items to keep", "Сколько хранить")) {
                Picker("", selection: $s.maxItems) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text(T("\($0) ta", "\($0)", "\($0)")).tag($0) }
                }.labelsHidden().frame(width: 110)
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
                       sub: T("Heç qaçon saqlanmaydi", "Never saved", "Никогда не сохраняются")) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.green)
            }
            HStack {
                Button(T("Tarixni tozalaş (qadalganlardan taşqari)", "Clear history (keep pinned)", "Очистить (кроме закреплённых)")) {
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
        SettingsGroup {
            SettingRow(title: T("Oynani ekran çetiga sudrab joylaş", "Snap by dragging to screen edges", "Прилипание к краям при перетаскивании"),
                       sub: T("Çap/öng — yarim, burçak — çorak, tepaga — töliq", "Left/right half, corners quarter, top maximize",
                              "Лево/право — половина, углы — четверть, верх — весь экран")) {
                Toggle("", isOn: Binding(get: { drag }, set: { drag = $0; SnapController.shared.dragEnabled = $0
                    SnapController.shared.stopDrag(); AppController.shared.applyAll() }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Oynalar orasidagi böşliq", "Gap between windows", "Отступ между окнами")) {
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
            SettingRow(title: T("Köriniş çiqiş tezligi", "Hover delay", "Задержка появления")) {
                Picker("", selection: Binding(get: { delay }, set: { delay = $0; DockPreviewController.shared.delay = $0 })) {
                    Text(T("Darhol", "Instant", "Сразу")).tag(0.1)
                    Text(T("Tez", "Fast", "Быстро")).tag(0.35)
                    Text(T("Örtaça", "Normal", "Обычно")).tag(0.6)
                    Text(T("Sekin", "Slow", "Медленно")).tag(1.0)
                }.labelsHidden().frame(width: 130)
            }
            Text(T("Oyna rasmini bossangiz — öşa oyna oçiladi, ✕ — yopiladi. Accessibility va Screen Recording kerak.",
                   "Click a preview to open that window, ✕ to close it. Needs Accessibility and Screen Recording.",
                   "Клик по превью — открыть окно, ✕ — закрыть. Нужны Универсальный доступ и Запись экрана."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.top, 10)
        }
    }
}

struct AwakeSettings: View {
    @ObservedObject var a = AwakeModel.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Hozir", "Now", "Сейчас"), sub: a.subtitle) {
                Toggle("", isOn: Binding(get: { a.on }, set: { $0 ? a.start(until: nil) : a.stop() }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Ekran öçsa ham böladi", "Allow the display to sleep", "Разрешить выключать экран"),
                       sub: T("Faqat tizim uxlamaydi — render va yuklab oliş davom etadi", "Only the system stays awake — renders and downloads continue",
                              "Не засыпает только система — рендер и загрузки продолжаются")) {
                Toggle("", isOn: $a.allowDisplaySleep).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
        }
    }
}

struct TranslateSettings: View {
    @ObservedObject var m = TranslateController.shared.model
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Qaysi tilga", "Translate to", "На какой язык"),
                       sub: T("Matn şu tilda bölsa — inglizçaga ögiriladi", "If the text is already in it, translates to English",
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
            SettingRow(title: "ffmpeg", sub: ConverterModel.ffmpeg ?? T("Topilmadi — MP3 va WebP uçun kerak: brew install ffmpeg",
                                                                        "Not found — needed for MP3 and WebP: brew install ffmpeg",
                                                                        "Не найден — нужен для MP3 и WebP: brew install ffmpeg"), last: true) {
                Image(systemName: ConverterModel.ffmpeg == nil ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .foregroundStyle(ConverterModel.ffmpeg == nil ? Theme.amber : Theme.green)
            }
            Button(T("Konvertorni oçiş", "Open converter", "Открыть конвертер")) { ConverterWindow.show(files: []) }
                .buttonStyle(AccentButtonStyle())
        }
    }
}

struct LauncherSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([
                ("logic", T("Ilovalarni topadi — boş harflar ham işlaydi: «lp» → Logic Pro", "Finds apps — initials work too: “lp” → Logic Pro", "Ищет приложения — работают и инициалы: «lp» → Logic Pro")),
                ("128*4+12", T("Hisob-kitob: natija ↩ bilan nusxalanadi", "Math: ↩ copies the result", "Калькулятор: ↩ копирует результат")),
                ("100 usd", T("Valyuta — Markaziy bank kursi bilan (usd, eur, rub → söm)", "Currency at the Central Bank rate", "Валюта по курсу ЦБ")),
                ("cover", T("Fayllar — Spotlight orqali; ⌘↩ Finderʼda körsatadi", "Files via Spotlight; ⌘↩ reveals in Finder", "Файлы через Spotlight; ⌘↩ — показать в Finder")),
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
        SettingsGroup {
            SettingRow(title: T("Çiqiş", "Output", "Выход")) {
                Picker("", selection: Binding(get: { a.output }, set: { id in if let d = a.devices.first(where: { $0.id == id }) { a.setOutput(d) } })) {
                    ForEach(a.outputs) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(width: 240)
            }
            SettingRow(title: "Sample rate") {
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
                       sub: T("Öçirilganda menyu panelidagi belgi qizil böladi", "The menu bar icon turns red when muted",
                              "Значок в строке меню становится красным")) {
                Toggle("", isOn: Binding(get: { !a.micMuted }, set: { a.setMic(muted: !$0) }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
        }
        .onAppear { a.refresh() }
    }
}

struct OCRSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("Tugmani bosing va ekrandan joy belgilang — matn buferga nusxalanadi. Lotin va kirill harflari, rus, ingliz, özbek (lotin) matnlari tanilad.",
                   "Press the shortcut and select an area — the text is copied. Latin and Cyrillic, Russian, English and Uzbek (Latin).",
                   "Нажмите сочетание и выделите область — текст скопируется. Латиница и кириллица."))
                .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            Button(T("Hozir sinab köriş", "Try now", "Попробовать")) { OCR.capture() }.buttonStyle(AccentButtonStyle())
        }
    }
}

struct AltTabSettings: View {
    var body: some View {
        Text(T("⌥ ni bosib turib Tab bosing — oynalar rasm bilan çiqadi. ⌥ qöyib yuborilganda tanlangan oyna oçiladi. ⌥W — yopiş, ⌥M — yiğiş, ⌥⎋ — bekor qiliş.",
               "Hold ⌥ and press Tab to see every window. Release ⌥ to switch. ⌥W closes, ⌥M minimizes, ⌥⎋ cancels.",
               "Удерживайте ⌥ и жмите Tab. Отпустите ⌥ — переключение. ⌥W — закрыть, ⌥M — свернуть, ⌥⎋ — отмена."))
            .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
    }
}
