import SwiftUI
import AppKit

// MARK: - Ranglar: neytral grafit + har bir modulning o'z rangi

enum Theme {
    static func c(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }

    // macOS tizim ranglari — modullar belgilari
    static let accent = Color(nsColor: .controlAccentColor)
    static let brand = c(0x0A84FF)
    static let blue = c(0x0A84FF)
    static let teal = c(0x30B0C7)
    static let indigo = c(0x5E5CE6)
    static let green = c(0x30D158)
    static let orange = c(0xFF9F0A)
    static let amber = orange
    static let yellow = c(0xFFD60A)
    static let coral = c(0xFF453A)
    static let rose = c(0xBF5AF2)
    static let pink = c(0xFF2D55)
    static let brown = c(0xA2845E)
    static let sand = c(0x8E8E93)
    static let toggle = c(0x30D158)

    // Tizim ko'rinishiga moslashuvchi yuzalar: sozlamalar oynasi och/to'q rejimda ham tiniq
    static let card = Color.primary.opacity(0.055)
    static let cardHi = Color.primary.opacity(0.11)
    static let stroke = Color.primary.opacity(0.12)
    /// Ikkilamchi matn — xira emas, o'qiladi
    static let muted = Color(nsColor: .secondaryLabelColor)
    static let dim = Color(nsColor: .tertiaryLabelColor)
    static let onAccent = Color.white
    static let ink = Color(nsColor: .labelColor)
    /// Sozlamalar oynasi foni
    static let window = Color(nsColor: .windowBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
}

extension Module {
    var color: Color {
        switch self {
        case .clipboard: return Theme.blue
        case .files: return Theme.teal
        case .launcher: return Theme.indigo
        case .snap: return Theme.orange
        case .altTab: return Theme.sand
        case .dockPreview: return Theme.pink
        case .audio: return Theme.rose
        case .awake: return Theme.yellow
        case .converter: return Theme.brown
        case .tidy: return Theme.green
        case .voice: return Theme.coral
        }
    }

    var icon: String {
        switch self {
        case .clipboard: return "doc.on.clipboard"
        case .files: return "folder.fill"
        case .launcher: return "magnifyingglass"
        case .snap: return "rectangle.split.2x1"
        case .altTab: return "rectangle.stack"
        case .dockPreview: return "dock.rectangle"
        case .audio: return "speaker.wave.2"
        case .awake: return "cup.and.saucer"
        case .converter: return "arrow.triangle.2.circlepath"
        case .tidy: return "tray.full.fill"
        case .voice: return "mic.fill"
        }
    }

    var title: String {
        switch self {
        case .clipboard: return T("Bufer tarixi", "Clipboard history", "История буфера")
        case .files: return "Max Finder"
        case .launcher: return T("Işga tuşirgiç", "Launcher", "Лаунчер")
        case .snap: return T("Oyna joylaş", "Window snapping", "Раскладка окон")
        case .altTab: return "Alt-Tab"
        case .dockPreview: return T("Dock körinişlari", "Dock previews", "Превью в Dock")
        case .audio: return T("Audio va mikrofon", "Audio & mic", "Звук и микрофон")
        case .awake: return T("Uyğoq rejim", "Keep awake", "Не спать")
        case .converter: return T("Konvertor", "Converter", "Конвертер")
        case .tidy: return T("Tartib", "Tidy", "Порядок")
        case .voice: return "Max Ovoz"
        }
    }

    var subtitle: String {
        switch self {
        case .clipboard: return T("Nusxa olingan matn, havola va rasmlarni eslab qoladi",
                                  "Remembers copied text, links and images", "Запоминает скопированный текст, ссылки и картинки")
        case .files: return T("Ikki panelli fayl menejeri, tez qidiriş, Telegramga yuboriş, fleşka yordamçisi",
                              "Dual-pane file manager, instant search, send to Telegram, flash-drive helper",
                              "Двухпанельный файловый менеджер, быстрый поиск, отправка в Telegram, помощь с флешками")
        case .launcher: return T("Ilova, fayl, hisob-kitob va valyuta — bitta qatordan",
                                 "Apps, files, math and currency from one bar", "Приложения, файлы, расчёты и валюта в одной строке")
        case .snap: return T("Oynani yarim, çorak yoki uçdan birga joylaş — tugma yoki çetga sudraş",
                             "Halves, quarters and thirds — by keys or dragging to an edge", "Половины, четверти и трети — клавишами или перетаскиванием")
        case .altTab: return T("Barça oynalar rasm bilan", "Every window, with previews", "Все окна с превью")
        case .dockPreview: return T("Belgiga siçqonça olib borilsa oynalar körinadi",
                                    "Hover an icon to see its windows", "Наведите на значок — увидите окна")
        case .audio: return T("Qurilma, sample rate va mikrofon", "Device, sample rate and mic", "Устройство, частота и микрофон")
        case .awake: return T("Render tugagunça Mac uxlamaydi", "Mac stays awake until your render ends", "Mac не уснёт, пока идёт рендер")
        case .converter: return T("Audio, video va rasmlarni ögiriş", "Convert audio, video and images", "Конвертация аудио, видео и картинок")
        case .tidy: return T("Yuklanmalar va Iş stolidagi tinç yotgan fayllar öz papkasiga",
                             "Idle files in Downloads and on the Desktop go to their folders",
                             "Залежавшиеся файлы в Загрузках и на Рабочем столе — по папкам")
        case .voice: return T("Ovozni matnga — oflayn, istalgan dasturda, öz tugmangiz bilan",
                              "Voice to text — offline, in any app, with your own key", "Голос в текст — офлайн, в любой программе, своей клавишей")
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
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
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

/// Sozlamalar oynasi foni: tizim rangi (och/to'q rejimga moslashadi), xiralik yo'q
struct LiquidGlass: View {
    var body: some View { Theme.window.ignoresSafeArea() }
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
            .foregroundStyle(.primary)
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
            .background(Capsule().fill(configuration.isPressed ? Color.primary.opacity(0.22) : Theme.cardHi))
            .foregroundStyle(.primary)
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
            .foregroundStyle(on ? Color.white : Color.primary)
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
