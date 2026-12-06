import SwiftUI
import AppKit

// MARK: - Ranglar: neytral grafit + har bir modulning o'z rangi

enum Theme {
    static func c(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }

    // macOS tizim ranglari (6 ta): ko'k, yashil, to'q sariq, qizil, binafsha, kulrang
    static let accent = c(0x0A84FF)       // tanlangan qator, asosiy tugma
    static let brand = accent             // Max Dock
    static let sky = accent               // Dock ko'rinishlari, Max Finder
    static let blue = accent              // Alt-Tab, konvertor, tarjima
    static let lightBlue = accent
    static let cyan = accent
    static let green = c(0x30D158)        // Oyna joylash, yuklanmalar, monitor
    static let orange = c(0xFF9F0A)       // Bufer, OCR, uyg'oq rejim, yorqinlik
    static let amber = orange
    static let yellow = orange
    static let lime = green
    static let coral = c(0xFF453A)        // Audio, kalendar, YouTube
    static let rose = c(0xBF5AF2)         // Ish rejimlari (binafsha)
    static let violet = c(0xBF5AF2)       // Litsenziya
    static let sand = c(0x8E8E93)         // Ilova tugmalari (kulrang)
    static let slate = c(0x8E8E93)        // Menyu paneli (kulrang)
    static let toggle = c(0x30D158)       // macOS yashil tugma

    // Shisha ustidagi tiniq, neytral yuzalar (oq, shaffof)
    static let tint = Color(red: 16 / 255, green: 32 / 255, blue: 76 / 255)
    static let panel = Color.clear
    static let panelTop = Color.clear
    static let panelBottom = Color.clear
    static let card = Color.white.opacity(0.14)
    static let cardHi = Color.white.opacity(0.20)
    static let stroke = Color.black.opacity(0.22)
    /// Ikkilamchi matn — xira emas, deyarli oq
    static let muted = Color(hex: 0xE1E7F5)
    /// O'chirilgan bo'lim nomi — pastroq, lekin o'qiladi
    static let dim = Color(hex: 0xC9D0E2)

    /// Rangli fon ustidagi matn
    static let onAccent = Color.white
    /// Och fon ustidagi matn
    static let ink = c(0x111111)
}

extension Module {
    var color: Color {
        switch self {
        case .launcher: return Theme.brand
        case .appKeys: return Theme.sand
        case .clipboard: return Theme.amber
        case .snippets: return Theme.cyan
        case .snap: return Theme.green
        case .altTab: return Theme.blue
        case .dockPreview: return Theme.sky
        case .ocr: return Theme.orange
        case .translate: return Theme.lightBlue
        case .audio: return Theme.coral
        case .awake: return Theme.yellow
        case .modes: return Theme.rose
        case .converter: return Theme.cyan
        case .downloads: return Theme.lime
        case .menuBar: return Theme.slate
        case .monitor: return Theme.green
        case .shelf: return Theme.orange
        case .calendar: return Theme.coral
        case .displays: return Theme.amber
        case .files: return Theme.sky
        case .youtube: return Theme.coral
        case .ntfs: return Theme.accent
        }
    }

    var icon: String {
        switch self {
        case .launcher: return "magnifyingglass"
        case .appKeys: return "command"
        case .clipboard: return "doc.on.clipboard"
        case .snippets: return "text.badge.plus"
        case .snap: return "rectangle.split.2x1"
        case .altTab: return "rectangle.stack"
        case .dockPreview: return "dock.rectangle"
        case .ocr: return "text.viewfinder"
        case .translate: return "character.bubble"
        case .audio: return "speaker.wave.2"
        case .awake: return "cup.and.saucer"
        case .modes: return "slider.horizontal.3"
        case .converter: return "arrow.triangle.2.circlepath"
        case .downloads: return "arrow.down.doc"
        case .menuBar: return "menubar.rectangle"
        case .monitor: return "cpu"
        case .shelf: return "tray.full.fill"
        case .calendar: return "calendar"
        case .displays: return "sun.max.fill"
        case .files: return "folder.fill"
        case .youtube: return "play.rectangle.fill"
        case .ntfs: return "externaldrive.fill"
        }
    }

    var title: String {
        switch self {
        case .launcher: return T("Işga tuşirgiç", "Launcher", "Лаунчер")
        case .appKeys: return T("Ilova tugmalari", "App shortcuts", "Горячие клавиши приложений")
        case .clipboard: return T("Bufer tarixi", "Clipboard history", "История буфера")
        case .snippets: return T("Şablonlar", "Snippets", "Шаблоны")
        case .snap: return T("Oyna joylaş", "Window snapping", "Раскладка окон")
        case .altTab: return "Alt-Tab"
        case .dockPreview: return T("Dock körinişlari", "Dock previews", "Превью в Dock")
        case .ocr: return T("Ekrandan matn", "Text from screen", "Текст с экрана")
        case .translate: return T("Tarjima", "Translate", "Перевод")
        case .audio: return T("Audio va mikrofon", "Audio & mic", "Звук и микрофон")
        case .awake: return T("Uyğoq rejim", "Keep awake", "Не спать")
        case .modes: return T("Iş rejimlari", "Work modes", "Рабочие режимы")
        case .converter: return T("Konvertor", "Converter", "Конвертер")
        case .downloads: return T("Yuklanmalar", "Downloads", "Загрузки")
        case .menuBar: return T("Menyu paneli", "Menu bar", "Строка меню")
        case .monitor: return T("Tizim monitori", "System monitor", "Монитор системы")
        case .shelf: return T("Fayl javoni", "File shelf", "Полка файлов")
        case .calendar: return T("Kalendar", "Calendar", "Календарь")
        case .displays: return T("Yorqinlik", "Brightness", "Яркость")
        case .files: return "Max Finder"
        case .youtube: return T("YouTube vidjet", "YouTube widget", "Виджет YouTube")
        case .ntfs: return T("NTFS disklar", "NTFS drives", "NTFS-диски")
        }
    }

    var subtitle: String {
        switch self {
        case .launcher: return T("Ilova, fayl, hisob-kitob va valyuta — bitta qatordan",
                                 "Apps, files, math and currency from one bar", "Приложения, файлы, расчёты и валюта в одной строке")
        case .appKeys: return T("Ilovani bitta tugma bilan oçiş", "Open an app with one key", "Открывать приложение одной клавишей")
        case .clipboard: return T("Nusxa olingan matn, havola va rasmlarni eslab qoladi",
                                  "Remembers copied text, links and images", "Запоминает скопированный текст, ссылки и картинки")
        case .snippets: return T("Qisqa söz yozilsa — töliq matnga aylanadi",
                                 "Type a short word, get the full text", "Короткое слово превращается в полный текст")
        case .snap: return T("Oynani yarim, çorak yoki uçdan birga joylaş",
                             "Halves, quarters and thirds", "Половины, четверти и трети")
        case .altTab: return T("Barça oynalar rasm bilan", "Every window, with previews", "Все окна с превью")
        case .dockPreview: return T("Belgiga siçqonça olib borilsa oynalar körinadi",
                                    "Hover an icon to see its windows", "Наведите на значок — увидите окна")
        case .ocr: return T("Rasm, video, PDFʼdagi matnni nusxalaş", "Copy text from images, video, PDFs",
                            "Копировать текст с картинок, видео, PDF")
        case .translate: return T("Belgilangan matn öşa joyda tarjima böladi", "Translate the selection in place",
                                  "Перевод выделенного на месте")
        case .audio: return T("Qurilma, sample rate va mikrofon", "Device, sample rate and mic", "Устройство, частота и микрофон")
        case .awake: return T("Render tugagunça Mac uxlamaydi", "Mac stays awake until your render ends",
                              "Mac не уснёт, пока идёт рендер")
        case .modes: return T("Bir bosişda studiya sozlamalari", "Studio setup in one click", "Настройка студии в один клик")
        case .converter: return T("Audio, video va rasmlarni ögiriş", "Convert audio, video and images",
                                  "Конвертация аудио, видео и картинок")
        case .downloads: return T("Yangi fayllar öz papkasiga köçadi", "New files go to their folders",
                                  "Новые файлы раскладываются по папкам")
        case .menuBar: return T("Keraksiz belgilarni yaşiriş · Bartender örnini bosadi",
                                "Hide the icons you don't need · replaces Bartender", "Скрывает лишние значки · вместо Bartender")
        case .monitor: return T("Protsessor, xotira, tarmoq va harorat · iStat Menus örnini bosadi",
                                "CPU, memory, network and temperature · replaces iStat Menus", "Процессор, память, сеть и температура · вместо iStat Menus")
        case .shelf: return T("Fayllarni vaqtinça uşlab turiş · Dropover örnini bosadi",
                              "Hold files for a moment · replaces Dropover", "Временно держит файлы · вместо Dropover")
        case .calendar: return T("Sana menyu panelida, özbekça yozib uçraşuv qöşiş · Fantastical örnini bosadi",
                                 "Date in the menu bar, add events in plain words · replaces Fantastical",
                                 "Дата в строке меню, события обычными словами · вместо Fantastical")
        case .displays: return T("Taşqi monitorlarni ham boşqaradi · Lunar örnini bosadi",
                                 "Controls external monitors too · replaces Lunar", "Управляет и внешними мониторами · вместо Lunar")
        case .files: return T("Ikki panelli fayl menejeri, tez qidiriş, fleşka yordamçisi · Finder örnini bosadi",
                              "Dual-pane file manager, instant search, flash-drive helper · replaces Finder",
                              "Двухпанельный файловый менеджер, быстрый поиск, помощь с флешками · вместо Finder")
        case .youtube: return T("Kanallaringiz körişlari iş stolida: oxirgi 60 daqiqa va 48 soat · vidjetlar",
                                "Your channels’ views on the desktop: last 60 minutes and 48 hours · widgets",
                                "Просмотры ваших каналов на рабочем столе: 60 минут и 48 часов · виджеты")
        case .ntfs: return T("Windows (NTFS) disklariga Macʼdan yoziş · Tuxera örnini bosadi",
                             "Write to Windows (NTFS) drives from your Mac · replaces Tuxera",
                             "Запись на диски Windows (NTFS) с Mac · вместо Tuxera")
        }
    }
}

// MARK: - Shisha fon (Liquid Glass)

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Tiniq shisha: orqa fon ko'rinadi, ustiga yengil ko'k tus (xiralik yo'q)
struct GlassTint: View {
    var body: some View { Theme.tint.opacity(0.34) }
}

/// Suzuvchi panellar (launcher, bufer, Alt-Tab...) foni: to'q, aniq qirrali
struct GlassBackground: View {
    var radius: CGFloat = 28
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        LinearGradient(colors: [Color(hex: 0x23262E), Color(hex: 0x1B1D23)], startPoint: .top, endPoint: .bottom)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}

/// Sozlamalar oynasi foni: haqiqiy shisha (orqa fon ko'rinadi) + yengil ko'k tus
struct LiquidGlass: View {
    var body: some View {
        ZStack {
            VisualEffect(material: .hudWindow)
            GlassTint()
        }.ignoresSafeArea()
    }
}

struct MaxGlass: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(GlassBackground(radius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func glass(_ radius: CGFloat = 28) -> some View { modifier(MaxGlass(radius: radius)) }

    /// macOS 27 uslubi: tekis rang, oq hoshiyasiz
    func flatCard(_ pad: CGFloat = 12, radius: CGFloat = 20) -> some View {
        padding(pad).background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
    }

    func card(_ pad: CGFloat = 12, radius: CGFloat = 20) -> some View {
        padding(pad)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.black.opacity(0.18), lineWidth: 1))
    }
}

// MARK: - Kichik komponentlar

/// macOS Sozlamalaridagidek: tekis rang + oq belgi
struct ModuleBadge: View {
    let module: Module
    var size: CGFloat = 24
    var body: some View {
        Badge(icon: module.icon, color: module.color, size: size)
    }
}

struct Badge: View {
    let icon: String
    let color: Color
    var size: CGFloat = 24
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.88), color], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(Image(systemName: icon)
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(.white))
    }
}

struct Kbd: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.cardHi))
            .foregroundStyle(.white)
    }
}

/// Asosiy tugma: oq kapsula (macOS 26). Rang berilsa — o'sha rangda, oq matn.
struct AccentButtonStyle: ButtonStyle {
    var color: Color? = nil
    func makeBody(configuration: Configuration) -> some View {
        AccentLabel(configuration: configuration, color: color)
    }
}

private struct AccentLabel: View {
    let configuration: ButtonStyleConfiguration
    let color: Color?
    @Environment(\.isEnabled) var enabled
    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(Capsule().fill(color ?? Theme.accent).opacity(configuration.isPressed ? 0.75 : 1))
            .foregroundStyle(Color.white)
            .fixedSize()
            .opacity(enabled ? 1 : 0.45)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(configuration.isPressed ? Color.white.opacity(0.28) : Theme.cardHi))
            .foregroundStyle(.white)
            .fixedSize()
    }
}

/// Saralash tugmasi (Hammasi / Matn / ...)
struct Chip: View {
    let title: String
    let on: Bool
    var fill = false
    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: on ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, 13).padding(.vertical, 6)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(Capsule().fill(on ? Theme.accent : Theme.cardHi))
            .foregroundStyle(Color.white)
    }
}

struct Tile<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tint.map { $0.opacity(0.34) } ?? Theme.card))
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}
