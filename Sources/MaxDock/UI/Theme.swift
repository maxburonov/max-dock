import SwiftUI
import AppKit

// MARK: - Ranglar: neytral grafit + har bir modulning o'z rangi

enum Theme {
    static func c(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }

    // macOS 26 uslubidagi tekis ranglar
    static let brand = c(0x14B8A6)        // firuza — Max Dock
    static let sky = c(0x0EA5E9)          // Dock ko'rinishlari
    static let amber = c(0xF59E0B)        // Bufer tarixi
    static let blue = c(0x3B82F6)         // Alt-Tab
    static let green = c(0x22C55E)        // Oyna joylash
    static let orange = c(0xF97316)       // OCR
    static let coral = c(0xF43F5E)        // Audio
    static let cyan = c(0x06B6D4)         // Shablonlar, konvertor
    static let yellow = c(0xEAB308)       // Uyg'oq rejim
    static let lime = c(0x84CC16)         // Yuklanmalar
    static let rose = c(0xFB7185)         // Ish rejimlari
    static let sand = c(0xB7894F)         // Ilova tugmalari
    static let lightBlue = c(0x60A5FA)    // Tarjima
    static let toggle = c(0x30D158)       // macOS yashil tugma

    static let panel = c(0x1C1E24)
    static let card = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.12)
    static let muted = Color.white.opacity(0.6)

    /// Rangli fon ustidagi matn
    static let onAccent = Color.white
    /// Oq (asosiy) tugma ustidagi matn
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
        }
    }

    var title: String {
        switch self {
        case .launcher: return T("Ishga tushirgich", "Launcher", "Лаунчер")
        case .appKeys: return T("Ilova tugmalari", "App shortcuts", "Горячие клавиши приложений")
        case .clipboard: return T("Bufer tarixi", "Clipboard history", "История буфера")
        case .snippets: return T("Shablonlar", "Snippets", "Шаблоны")
        case .snap: return T("Oyna joylash", "Window snapping", "Раскладка окон")
        case .altTab: return "Alt-Tab"
        case .dockPreview: return T("Dock ko'rinishlari", "Dock previews", "Превью в Dock")
        case .ocr: return T("Ekrandan matn", "Text from screen", "Текст с экрана")
        case .translate: return T("Tarjima", "Translate", "Перевод")
        case .audio: return T("Audio va mikrofon", "Audio & mic", "Звук и микрофон")
        case .awake: return T("Uyg'oq rejim", "Keep awake", "Не спать")
        case .modes: return T("Ish rejimlari", "Work modes", "Рабочие режимы")
        case .converter: return T("Konvertor", "Converter", "Конвертер")
        case .downloads: return T("Yuklanmalar", "Downloads", "Загрузки")
        }
    }

    var subtitle: String {
        switch self {
        case .launcher: return T("Ilova, fayl, hisob-kitob va valyuta — bitta qatordan",
                                 "Apps, files, math and currency from one bar", "Приложения, файлы, расчёты и валюта в одной строке")
        case .appKeys: return T("Ilovani bitta tugma bilan ochish", "Open an app with one key", "Открывать приложение одной клавишей")
        case .clipboard: return T("Nusxa olingan matn, havola va rasmlarni eslab qoladi",
                                  "Remembers copied text, links and images", "Запоминает скопированный текст, ссылки и картинки")
        case .snippets: return T("Qisqa so'z yozilsa — to'liq matnga aylanadi",
                                 "Type a short word, get the full text", "Короткое слово превращается в полный текст")
        case .snap: return T("Oynani yarim, chorak yoki uchdan birga joylash",
                             "Halves, quarters and thirds", "Половины, четверти и трети")
        case .altTab: return T("Barcha oynalar rasm bilan", "Every window, with previews", "Все окна с превью")
        case .dockPreview: return T("Belgiga sichqoncha olib borilsa oynalar ko'rinadi",
                                    "Hover an icon to see its windows", "Наведите на значок — увидите окна")
        case .ocr: return T("Rasm, video, PDF'dagi matnni nusxalash", "Copy text from images, video, PDFs",
                            "Копировать текст с картинок, видео, PDF")
        case .translate: return T("Belgilangan matn o'sha joyda tarjima bo'ladi", "Translate the selection in place",
                                  "Перевод выделенного на месте")
        case .audio: return T("Qurilma, sample rate va mikrofon", "Device, sample rate and mic", "Устройство, частота и микрофон")
        case .awake: return T("Render tugaguncha Mac uxlamaydi", "Mac stays awake until your render ends",
                              "Mac не уснёт, пока идёт рендер")
        case .modes: return T("Bir bosishda studiya sozlamalari", "Studio setup in one click", "Настройка студии в один клик")
        case .converter: return T("Audio, video va rasmlarni o'girish", "Convert audio, video and images",
                                  "Конвертация аудио, видео и картинок")
        case .downloads: return T("Yangi fayllar o'z papkasiga ko'chadi", "New files go to their folders",
                                  "Новые файлы раскладываются по папкам")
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

/// Shisha qatlam: xira fon + yengil oq yorug'lik + nozik yorug' qirra
struct GlassBackground: View {
    var radius: CGFloat = 28
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            VisualEffect(material: .hudWindow)
            LinearGradient(colors: [Color(white: 0.16).opacity(0.55), Color(white: 0.08).opacity(0.62)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.38), Color.white.opacity(0.10), Color.white.opacity(0.16)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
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

    func card(_ pad: CGFloat = 12, radius: CGFloat = 20) -> some View {
        padding(pad)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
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
            .fill(color)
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
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.12)))
            .foregroundStyle(.white.opacity(0.85))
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
            .background(Capsule().fill(color ?? Color.white).opacity(configuration.isPressed ? 0.75 : 1))
            .foregroundStyle(color == nil ? Theme.ink : Color.white)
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
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.10)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
            .foregroundStyle(.white.opacity(0.92))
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
            .background(Capsule().fill(on ? Color.white.opacity(0.92) : Color.white.opacity(0.10)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.16), lineWidth: 0.5))
            .foregroundStyle(on ? Theme.ink : .white.opacity(0.9))
    }
}

struct Tile<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill((tint ?? Color.white).opacity(tint == nil ? 0.07 : 0.20)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
    }
}
